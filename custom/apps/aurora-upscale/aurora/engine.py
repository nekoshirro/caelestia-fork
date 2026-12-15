"""Real-ESRGAN subprocess engine with 2x/4x/8x pipeline, cancel, tile retry, and cleanup."""

from __future__ import annotations

import errno
import os
import re
import selectors
import shutil
import subprocess
import time
import uuid
from collections import deque
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

from PIL import Image

from aurora import BINARY_PATH, CACHE_DIR, JOBS_DIR, LAST_RUN_LOG, MODELS_DIR
from aurora.imaging import check_output_guard, probe_image

MODELS: dict[str, str] = {
    "anime": "realesrgan-x4plus-anime",
    "photo": "realesrgan-x4plus",
}

_PCT_RE = re.compile(r"^\s*(\d+(?:\.\d+)?)%\s*$")


class EngineError(Exception):
    """Structured engine error with user-friendly message, raw stderr detail, and category code."""

    def __init__(self, message: str, detail: str = "", code: str = "failed") -> None:
        super().__init__(message)
        self.message = message
        self.detail = detail
        self.code = code


@dataclass(frozen=True)
class Job:
    src: Path
    out: Path
    model: str          # "realesrgan-x4plus-anime" | "realesrgan-x4plus"
    scale: int          # 2 | 4 | 8
    gpu: int            # 0 = AMD iGPU, 1 = NVIDIA
    tile: int = 0       # 0 = auto


def check_backend_ready() -> tuple[bool, str]:
    """Verify vendored realesrgan binary and required model files exist."""
    if not BINARY_PATH.is_file() or not os.access(BINARY_PATH, os.X_OK):
        return False, f"Binary not found or not executable: {BINARY_PATH}"
    for model_name in MODELS.values():
        for ext in (".bin", ".param"):
            model_file = MODELS_DIR / f"{model_name}{ext}"
            if not model_file.is_file():
                return False, f"Missing model file: {model_file.name}"
    return True, "Siap"


def _write_last_run_log(lines: deque[str]) -> None:
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        LAST_RUN_LOG.write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")
    except OSError:
        pass


def _is_vram_error(stderr_text: str) -> bool:
    lower = stderr_text.lower()
    return (
        "vkallocatememory" in lower
        or "out of memory" in lower
        or "vkqueuesubmit failed" in lower
        or "failed" in lower
    )


def _is_invalid_gpu_error(stderr_text: str) -> bool:
    lower = stderr_text.lower()
    return "invalid gpu" in lower or "vkgetphysicaldevice" in lower


def _run_single_pass(
    in_path: Path,
    out_path: Path,
    model: str,
    scale: int,
    gpu: int,
    tile: int,
    on_pass_progress: Callable[[float], None],
    should_cancel: Callable[[], bool],
    stderr_tail: deque[str],
) -> int:
    """Run one realesrgan-ncnn-vulkan pass and return exit code."""
    args = [
        str(BINARY_PATH),
        "-i",
        str(in_path),
        "-o",
        str(out_path),
        "-n",
        model,
        "-s",
        str(scale),
        "-g",
        str(gpu),
        "-m",
        str(MODELS_DIR),
        "-f",
        "png",
    ]
    if tile > 0:
        args.extend(["-t", str(tile)])

    proc = subprocess.Popen(
        args,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )
    assert proc.stderr is not None

    sel = selectors.DefaultSelector()
    os.set_blocking(proc.stderr.fileno(), False)
    sel.register(proc.stderr, selectors.EVENT_READ)

    buffer = ""
    try:
        while True:
            if should_cancel():
                proc.terminate()
                try:
                    proc.wait(timeout=2.0)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=2.0)
                raise EngineError("Upscale cancelled.", code="cancelled")

            events = sel.select(timeout=0.05)
            eof = False
            for key, _ in events:
                chunk = key.fileobj.read()
                if chunk == "":
                    eof = True
                elif chunk:
                    buffer += chunk
                    while "\n" in buffer or "\r" in buffer:
                        # Split on either \n or \r because ncnn-vulkan may emit carriage returns.
                        idx_n = buffer.find("\n")
                        idx_r = buffer.find("\r")
                        if idx_n == -1 or (idx_r != -1 and idx_r < idx_n):
                            split_idx = idx_r
                        else:
                            split_idx = idx_n
                        line = buffer[:split_idx].strip()
                        buffer = buffer[split_idx + 1 :]
                        if not line:
                            continue
                        stderr_tail.append(line)
                        match = _PCT_RE.match(line)
                        if match:
                            pct = min(float(match.group(1)) / 100.0, 0.99)
                            on_pass_progress(pct)

            if eof or proc.poll() is not None:
                # Drain any remaining buffered output
                rem = proc.stderr.read()
                if rem:
                    for raw_line in rem.replace("\r", "\n").splitlines():
                        line = raw_line.strip()
                        if line:
                            stderr_tail.append(line)
                            match = _PCT_RE.match(line)
                            if match:
                                on_pass_progress(min(float(match.group(1)) / 100.0, 0.99))
                break
    finally:
        sel.close()
        proc.stderr.close()

    return proc.wait()


def _run_pass_with_retry(
    in_path: Path,
    out_path: Path,
    model: str,
    scale: int,
    gpu: int,
    initial_tile: int,
    on_pass_progress: Callable[[float], None],
    should_cancel: Callable[[], bool],
) -> None:
    """Execute a pass with automatic tile fallback (0 -> 256 -> 128 -> 64) on VRAM errors."""
    tile_candidates: list[int] = [initial_tile]
    for fallback_tile in (256, 128, 64):
        if fallback_tile not in tile_candidates and (initial_tile == 0 or fallback_tile < initial_tile):
            tile_candidates.append(fallback_tile)

    stderr_tail: deque[str] = deque(maxlen=20)
    last_rc = 0

    for idx, tile in enumerate(tile_candidates):
        if should_cancel():
            raise EngineError("Upscale cancelled.", code="cancelled")
        stderr_tail.clear()
        last_rc = _run_single_pass(
            in_path=in_path,
            out_path=out_path,
            model=model,
            scale=scale,
            gpu=gpu,
            tile=tile,
            on_pass_progress=on_pass_progress,
            should_cancel=should_cancel,
            stderr_tail=stderr_tail,
        )
        _write_last_run_log(stderr_tail)

        if last_rc == 0 and out_path.is_file():
            return

        detail = "\n".join(stderr_tail)
        if last_rc in (137, -9):
            raise EngineError(
                "Process killed by the system (likely out of memory).",
                detail=detail,
                code="killed_os",
            )
        if _is_invalid_gpu_error(detail):
            raise EngineError(
                f"GPU index {gpu} is invalid or does not support Vulkan.",
                detail=detail,
                code="invalid_gpu",
            )
        if idx + 1 < len(tile_candidates) and _is_vram_error(detail):
            if out_path.exists():
                out_path.unlink(missing_ok=True)
            continue

        if _is_vram_error(detail):
            raise EngineError(
                "Insufficient VRAM even after lowering tile size. Try a smaller scale.",
                detail=detail,
                code="vram",
            )
        raise EngineError(
            f"Upscale failed (exit code {last_rc}).",
            detail=detail,
            code="failed",
        )


def _atomic_move_output(src_file: Path, dst_file: Path) -> None:
    try:
        dst_file.parent.mkdir(parents=True, exist_ok=True)
        part = dst_file.parent / f".{dst_file.name}.part"
        try:
            shutil.copyfile(src_file, part)
            os.replace(part, dst_file)
        except Exception:
            part.unlink(missing_ok=True)
            raise
    except OSError as exc:
        if exc.errno == errno.ENOSPC:
            raise EngineError(
                "Disk full while saving output. Choose another output folder or free up space.",
                detail=str(exc),
                code="disk_full",
            ) from exc
        raise EngineError(
            f"Failed to save output file: {exc}",
            detail=str(exc),
            code="disk_full",
        ) from exc


def run_job(
    job: Job,
    on_progress: Callable[[float, str], None],
    should_cancel: Callable[[], bool],
) -> None:
    """Execute an upscale Job (2x, 4x, or 8x via 4x -> Lanczos 1/2 -> 4x)."""
    ready, reason = check_backend_ready()
    if not ready:
        raise EngineError("Real-ESRGAN components are not ready.", detail=reason, code="missing_binary")

    if job.scale not in (2, 4, 8):
        raise EngineError(f"Unsupported scale: {job.scale}x", code="failed")

    if job.out.resolve() == job.src.resolve():
        raise EngineError("Output file must not overwrite the input file.", code="failed")

    try:
        info = probe_image(job.src)
    except ValueError as exc:
        raise EngineError(str(exc), code="failed") from exc

    allowed, out_pixels, est_mb = check_output_guard(info.width, info.height, job.scale)
    if not allowed:
        mp = out_pixels / 1_000_000.0
        raise EngineError(
            f"Output size is too large ({mp:.1f} MPix, est. {est_mb} MB RAM, limit 150 MPix). Lower the scale.",
            detail=f"input={info.width}x{info.height}, scale={job.scale}x, out_pixels={out_pixels}",
            code="guard",
        )

    work_dir = JOBS_DIR / uuid.uuid4().hex
    max_progress = 0.0

    def emit(progress: float, label: str) -> None:
        nonlocal max_progress
        clamped = max(max_progress, min(0.99, progress))
        max_progress = clamped
        on_progress(clamped, label)

    try:
        work_dir.mkdir(parents=True, exist_ok=True)
        final_tmp = work_dir / "out.png"

        if job.scale in (2, 4):
            _run_pass_with_retry(
                in_path=job.src,
                out_path=final_tmp,
                model=job.model,
                scale=job.scale,
                gpu=job.gpu,
                initial_tile=job.tile,
                on_pass_progress=lambda p: emit(p, f"{int(round(p * 100))}%"),
                should_cancel=should_cancel,
            )
        else:
            # 8x pipeline: 4x -> Lanczos 1/2 (to 2x) -> 4x (to 8x); weights 1:4
            pass1_out = work_dir / "pass1.png"
            pass1_half = work_dir / "pass1_half.png"

            _run_pass_with_retry(
                in_path=job.src,
                out_path=pass1_out,
                model=job.model,
                scale=4,
                gpu=job.gpu,
                initial_tile=job.tile,
                on_pass_progress=lambda p: emit(p * 0.20, f"Pass 1/2 · {int(round(p * 100))}%"),
                should_cancel=should_cancel,
            )
            if should_cancel():
                raise EngineError("Upscale cancelled.", code="cancelled")

            emit(0.20, "Pass 2/2 · 0%")
            prev_limit = Image.MAX_IMAGE_PIXELS
            Image.MAX_IMAGE_PIXELS = None
            try:
                with Image.open(pass1_out) as img1:
                    half = img1.resize((info.width * 2, info.height * 2), Image.Resampling.LANCZOS)
                    half.save(pass1_half, format="PNG")
            finally:
                Image.MAX_IMAGE_PIXELS = prev_limit

            pass1_out.unlink(missing_ok=True)
            if should_cancel():
                raise EngineError("Upscale cancelled.", code="cancelled")

            _run_pass_with_retry(
                in_path=pass1_half,
                out_path=final_tmp,
                model=job.model,
                scale=4,
                gpu=job.gpu,
                initial_tile=job.tile,
                on_pass_progress=lambda p: emit(0.20 + p * 0.79, f"Pass 2/2 · {int(round(p * 100))}%"),
                should_cancel=should_cancel,
            )

        # Verify output dimensions match exact target scale.
        expected_size = (info.width * job.scale, info.height * job.scale)
        prev_limit = Image.MAX_IMAGE_PIXELS
        Image.MAX_IMAGE_PIXELS = None
        try:
            with Image.open(final_tmp) as out_img:
                if out_img.size != expected_size:
                    raise EngineError(
                        f"Output dimensions mismatch ({out_img.size[0]}x{out_img.size[1]}, expected {expected_size[0]}x{expected_size[1]}).",
                        code="failed",
                    )
        finally:
            Image.MAX_IMAGE_PIXELS = prev_limit

        _atomic_move_output(final_tmp, job.out)
        on_progress(1.0, "Done")
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)

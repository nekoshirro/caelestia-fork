"""Video AI upscaling (Real-ESRGAN) and frame interpolation (RIFE) pipeline."""

from __future__ import annotations

import errno
import json
import os
import shutil
import subprocess
import time
import uuid
from collections import deque
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

from PIL import Image

from aurora import BINARY_PATH, CACHE_DIR, JOBS_DIR
from aurora.engine import EngineError, check_backend_ready

SUPPORTED_VIDEO_EXTS = {".mp4", ".mkv", ".webm", ".mov", ".avi", ".m4v"}
VIDEO_RESOLUTIONS = (0, 720, 1080, 1440, 2160)
VIDEO_FPS_OPTIONS = (0, 60, 120, 165)

RIFE_MODELS_DIR = Path("/usr/share/rife-ncnn-vulkan")
DEFAULT_RIFE_MODEL_PREFS = (
    "rife-v4.26",
    "rife-v4.25",
    "rife-v4.22",
    "rife-v4",
    "rife-v2.3",
)
_TILE_LADDER = (0, 256, 128, 64)


@dataclass(frozen=True)
class VideoInfo:
    """Probed metadata for a source video file."""

    path: Path
    width: int
    height: int
    fps: float
    duration: float
    frame_count: int
    has_audio: bool
    file_size: int
    codec: str


@dataclass(frozen=True)
class VideoJob:
    """Immutable specification of a single video upscale/interpolation job."""

    src: Path
    out: Path
    model: str
    target_height: int  # 0 = keep original, or 720 / 1080 / 1440 / 2160
    target_fps: int     # 0 = keep original, or 60 / 120 / 165
    gpu: int = 1        # 0 = AMD iGPU, 1 = NVIDIA RTX 3050
    tile: int = 0


def is_supported_video(path: Path) -> bool:
    return path.suffix.lower() in SUPPORTED_VIDEO_EXTS


def find_rife_binary() -> Path | None:
    found = shutil.which("rife-ncnn-vulkan")
    if found:
        return Path(found)
    fallback = Path("/usr/bin/rife-ncnn-vulkan")
    return fallback if fallback.is_file() and os.access(fallback, os.X_OK) else None


def find_rife_model() -> Path | None:
    if not RIFE_MODELS_DIR.is_dir():
        return None
    for name in DEFAULT_RIFE_MODEL_PREFS:
        cand = RIFE_MODELS_DIR / name
        if cand.is_dir() and any(cand.glob("*.bin")) and any(cand.glob("*.param")):
            return cand
    for cand in sorted(RIFE_MODELS_DIR.iterdir()):
        if cand.is_dir() and any(cand.glob("*.bin")) and any(cand.glob("*.param")):
            return cand
    return None


def check_video_backend_ready(need_upscale: bool = True, need_rife: bool = True) -> tuple[bool, str]:
    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        return False, "ffmpeg or ffprobe is not installed."
    if need_upscale:
        ok, reason = check_backend_ready()
        if not ok:
            return False, reason
    if need_rife:
        if find_rife_binary() is None:
            return False, "rife-ncnn-vulkan binary was not found (install rife-ncnn-vulkan-bin)."
        if find_rife_model() is None:
            return False, f"No RIFE models found in {RIFE_MODELS_DIR}."
    return True, "OK"


def _parse_fps(rate_str: str) -> float:
    if "/" in rate_str:
        num, den = rate_str.split("/", 1)
        try:
            n, d = float(num), float(den)
            if d > 0 and n > 0:
                return n / d
        except ValueError:
            pass
    try:
        val = float(rate_str)
        return val if val > 0 else 0.0
    except ValueError:
        return 0.0


def probe_video(path: Path) -> VideoInfo:
    """Validate and inspect video metadata using ffprobe."""
    if not is_supported_video(path):
        raise ValueError(f"Unsupported video format: {path.suffix or '(no extension)'}")
    if not path.is_file():
        raise ValueError(f"File not found: {path}")
    if not shutil.which("ffprobe"):
        raise ValueError("ffprobe is not installed.")

    cmd = [
        "ffprobe",
        "-v", "error",
        "-show_entries", "format=duration,size:stream=codec_type,codec_name,width,height,r_frame_rate,avg_frame_rate,nb_frames",
        "-of", "json",
        str(path),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise ValueError(f"Failed to probe video: {proc.stderr.strip() or path.name}")

    try:
        data = json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise ValueError(f"Invalid ffprobe metadata for {path.name}") from exc

    vstream = None
    has_audio = False
    for s in data.get("streams", []):
        if s.get("codec_type") == "video" and vstream is None:
            vstream = s
        elif s.get("codec_type") == "audio":
            has_audio = True

    if vstream is None:
        raise ValueError(f"No video stream found in {path.name}")

    width = int(vstream.get("width") or 0)
    height = int(vstream.get("height") or 0)
    if width <= 0 or height <= 0:
        raise ValueError("Invalid video dimensions.")

    fps = _parse_fps(str(vstream.get("avg_frame_rate") or "")) or _parse_fps(
        str(vstream.get("r_frame_rate") or "30/1")
    )
    if fps <= 0:
        fps = 30.0

    fmt = data.get("format", {})
    try:
        duration = float(fmt.get("duration") or 0.0)
    except ValueError:
        duration = 0.0

    try:
        nb_frames = int(vstream.get("nb_frames") or 0)
    except ValueError:
        nb_frames = 0
    if nb_frames <= 0 and duration > 0:
        nb_frames = max(1, int(round(duration * fps)))

    return VideoInfo(
        path=path,
        width=width,
        height=height,
        fps=fps,
        duration=duration,
        frame_count=nb_frames,
        has_audio=has_audio,
        file_size=path.stat().st_size,
        codec=str(vstream.get("codec_name") or "unknown"),
    )


def extract_video_poster(
    path: Path, timestamp_sec: float | None = None, max_dim: int = 2048
) -> Image.Image:
    """Extract a single preview frame from a video as a bounded Pillow image."""
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    tmp_png = CACHE_DIR / f".poster_{uuid.uuid4().hex}.png"
    try:
        cmd = ["ffmpeg", "-y", "-v", "error"]
        if timestamp_sec is not None and timestamp_sec > 0.0:
            cmd.extend(["-ss", f"{timestamp_sec:.3f}"])
        cmd.extend(["-i", str(path), "-frames:v", "1", str(tmp_png)])
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if proc.returncode != 0 or not tmp_png.is_file():
            # Fallback to frame 0 if seek failed
            proc = subprocess.run(
                ["ffmpeg", "-y", "-v", "error", "-i", str(path), "-frames:v", "1", str(tmp_png)],
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode != 0 or not tmp_png.is_file():
                raise ValueError(proc.stderr.strip() or f"Could not extract frame from {path.name}")

        with Image.open(tmp_png) as img:
            loaded = img.convert("RGBA")
            w, h = loaded.size
            if max(w, h) > max_dim:
                loaded.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
            return loaded.copy()
    finally:
        tmp_png.unlink(missing_ok=True)


def resolve_video_output_path(
    src: Path, out_dir: Path, target_height: int, target_fps: int
) -> Path:
    """Return a non-colliding output MP4 path inside out_dir, never overwriting src."""
    out_dir.mkdir(parents=True, exist_ok=True)
    tags: list[str] = []
    if target_height > 0:
        tags.append(f"{target_height}p")
    if target_fps > 0:
        tags.append(f"{target_fps}fps")
    suffix_tag = "_".join(tags) if tags else "enhanced"
    base_stem = f"{src.stem}_{suffix_tag}"
    candidate = out_dir / f"{base_stem}.mp4"
    src_resolved = src.resolve()
    counter = 2
    while candidate.exists() or candidate.resolve() == src_resolved:
        candidate = out_dir / f"{base_stem} ({counter}).mp4"
        counter += 1
    return candidate


def _compute_target_dims(src_w: int, src_h: int, target_height: int) -> tuple[int, int]:
    if target_height <= 0 or target_height == src_h:
        w = max(2, (src_w // 2) * 2)
        h = max(2, (src_h // 2) * 2)
        return w, h
    out_h = max(2, (target_height // 2) * 2)
    out_w = max(2, (int(round(src_w * (out_h / src_h))) // 2) * 2)
    return out_w, out_h


def _is_vram_error(text: str) -> bool:
    low = text.lower()
    return any(
        k in low
        for k in ("vkqueue", "vkallocate", "out of memory", "vram", "device lost", "allocate memory")
    )


def _is_gpu_invalid_error(text: str) -> bool:
    low = text.lower()
    return "invalid gpu" in low or "vkcreatedevice" in low or "no physical device" in low


def _run_cancelable(
    cmd: list[str],
    should_cancel: Callable[[], bool],
    on_poll: Callable[[], None] | None = None,
) -> tuple[int, str]:
    stderr_tail: deque[str] = deque(maxlen=20)
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        errors="replace",
    )
    cancelled = False
    while proc.poll() is None:
        if should_cancel():
            cancelled = True
            proc.terminate()
            try:
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
            break
        if on_poll is not None:
            on_poll()
        time.sleep(0.2)

    if proc.stderr is not None:
        for line in proc.stderr:
            stripped = line.strip()
            if stripped:
                stderr_tail.append(stripped)
        proc.stderr.close()

    rc = proc.returncode if proc.returncode is not None else -1
    if cancelled or should_cancel():
        raise EngineError("Video processing cancelled.", code="cancelled")
    return rc, "\n".join(stderr_tail)


def _atomic_move_video(src_file: Path, dst_file: Path) -> None:
    try:
        dst_file.parent.mkdir(parents=True, exist_ok=True)
        part = dst_file.parent / f".{dst_file.name}.part.mp4"
        try:
            shutil.copyfile(src_file, part)
            os.replace(part, dst_file)
        except Exception:
            part.unlink(missing_ok=True)
            raise
    except OSError as exc:
        if exc.errno == errno.ENOSPC:
            raise EngineError(
                "Disk full while saving video output. Choose another output folder or free up space.",
                detail=str(exc),
                code="disk_full",
            ) from exc
        raise EngineError(
            f"Failed to save video file: {exc}",
            detail=str(exc),
            code="disk_full",
        ) from exc


def _encode_from_frames(
    frames_dir: Path,
    src_video: Path,
    out_mp4: Path,
    fps: float,
    out_w: int,
    out_h: int,
    has_audio: bool,
    gpu: int,
    should_cancel: Callable[[], bool],
) -> None:
    base_inputs = [
        "ffmpeg", "-y", "-v", "error",
        "-framerate", f"{fps:.6f}",
        "-i", str(frames_dir / "%08d.jpg"),
    ]
    if has_audio:
        base_inputs.extend(["-i", str(src_video), "-map", "0:v:0", "-map", "1:a?"])
    else:
        base_inputs.extend(["-map", "0:v:0", "-an"])

    vf_args = ["-vf", f"scale={out_w}:{out_h}:flags=lanczos"]
    audio_args = ["-c:a", "copy", "-shortest"] if has_audio else []
    tail_args = ["-pix_fmt", "yuv420p", "-movflags", "+faststart", str(out_mp4)]

    if gpu == 1:
        nvenc_cmd = base_inputs + vf_args + ["-c:v", "h264_nvenc", "-preset", "p4", "-cq", "19"] + audio_args + tail_args
        rc, detail = _run_cancelable(nvenc_cmd, should_cancel)
        if rc == 0 and out_mp4.is_file():
            return

    cpu_cmd = base_inputs + vf_args + ["-c:v", "libx264", "-preset", "fast", "-crf", "18"] + audio_args + tail_args
    rc, detail = _run_cancelable(cpu_cmd, should_cancel)
    if rc != 0 or not out_mp4.is_file():
        raise EngineError(f"FFmpeg video encoding failed (exit code {rc}).", detail=detail, code="failed")


def run_video_job(
    job: VideoJob,
    on_progress: Callable[[float, str], None],
    should_cancel: Callable[[], bool],
) -> None:
    """Execute a video AI upscale (Real-ESRGAN) and/or interpolation (RIFE) job."""
    if job.out.resolve() == job.src.resolve():
        raise EngineError("Output file must not overwrite the input file.", code="failed")

    try:
        info = probe_video(job.src)
    except ValueError as exc:
        raise EngineError(str(exc), code="failed") from exc

    out_w, out_h = _compute_target_dims(info.width, info.height, job.target_height)
    need_upscale = out_h > info.height
    need_rife = job.target_fps > 0 and job.target_fps > (info.fps + 0.5)

    ready, reason = check_video_backend_ready(need_upscale=need_upscale, need_rife=need_rife)
    if not ready:
        raise EngineError("Video AI components are not ready.", detail=reason, code="missing_binary")

    work_dir = JOBS_DIR / f"vid_{uuid.uuid4().hex}"
    max_progress = 0.0

    def emit(progress: float, label: str) -> None:
        nonlocal max_progress
        clamped = max(max_progress, min(0.99, progress))
        max_progress = clamped
        on_progress(clamped, label)

    try:
        work_dir.mkdir(parents=True, exist_ok=True)
        tmp_out = work_dir / "out.mp4"
        out_fps = float(job.target_fps) if job.target_fps > 0 else info.fps

        # Fast path: no AI upscaling and no AI frame interpolation needed
        if not need_upscale and not need_rife:
            emit(0.10, "Encoding video…")
            vf_parts = [f"scale={out_w}:{out_h}:flags=lanczos"]
            if job.target_fps > 0:
                vf_parts.append(f"fps={job.target_fps}")
            base = ["ffmpeg", "-y", "-v", "error", "-i", str(job.src), "-vf", ",".join(vf_parts)]
            audio = ["-c:a", "copy"] if info.has_audio else ["-an"]
            tail = ["-pix_fmt", "yuv420p", "-movflags", "+faststart", str(tmp_out)]
            rc = 1
            detail = ""
            if job.gpu == 1:
                rc, detail = _run_cancelable(base + ["-c:v", "h264_nvenc", "-preset", "p4", "-cq", "19"] + audio + tail, should_cancel)
            if rc != 0:
                rc, detail = _run_cancelable(base + ["-c:v", "libx264", "-preset", "fast", "-crf", "18"] + audio + tail, should_cancel)
            if rc != 0 or not tmp_out.is_file():
                raise EngineError(f"FFmpeg video encoding failed (exit code {rc}).", detail=detail, code="failed")
            emit(0.96, "Saving video…")
            _atomic_move_video(tmp_out, job.out)
            on_progress(1.0, "Done")
            return

        # AI Pipeline: Extract -> (Real-ESRGAN) -> (RIFE) -> Encode
        frames_in = work_dir / "frames_in"
        frames_in.mkdir()
        emit(0.02, "Extracting frames…")
        rc, detail = _run_cancelable(
            ["ffmpeg", "-y", "-v", "error", "-i", str(job.src), "-qscale:v", "2", str(frames_in / "%08d.jpg")],
            should_cancel,
        )
        if rc != 0:
            raise EngineError(f"Failed to extract video frames (exit code {rc}).", detail=detail, code="failed")

        in_frames = sorted(frames_in.glob("*.jpg"))
        n_in = len(in_frames)
        if n_in == 0:
            raise EngineError("No frames were extracted from the video.", code="failed")

        current_frames_dir = frames_in
        current_h = info.height

        # Step 1: Real-ESRGAN frame upscaling
        if need_upscale:
            esrgan_scale = 2 if out_h <= info.height * 2 else 4
            frames_up = work_dir / "frames_up"
            frames_up.mkdir()

            def _poll_esrgan() -> None:
                done_cnt = len(list(frames_up.glob("*.jpg")))
                frac = 0.10 + 0.45 * min(1.0, done_cnt / max(1, n_in))
                emit(frac, f"Upscaling frames ({done_cnt}/{n_in})…")

            tiles = _TILE_LADDER if job.tile == 0 else tuple(dict.fromkeys([job.tile, 256, 128, 64]))
            last_rc = -1
            last_detail = ""
            for tile_sz in tiles:
                for old in frames_up.glob("*.jpg"):
                    old.unlink(missing_ok=True)
                cmd = [
                    str(BINARY_PATH),
                    "-i", str(current_frames_dir),
                    "-o", str(frames_up),
                    "-n", job.model,
                    "-s", str(esrgan_scale),
                    "-g", str(job.gpu),
                    "-f", "jpg",
                ]
                if tile_sz > 0:
                    cmd.extend(["-t", str(tile_sz)])
                last_rc, last_detail = _run_cancelable(cmd, should_cancel, _poll_esrgan)
                if last_rc == 0:
                    break
                if _is_gpu_invalid_error(last_detail):
                    raise EngineError(
                        f"GPU index {job.gpu} is invalid or does not support Vulkan.",
                        detail=last_detail,
                        code="invalid_gpu",
                    )
                if not _is_vram_error(last_detail):
                    break

            if last_rc != 0:
                if last_rc in (-9, 137):
                    raise EngineError("Process killed by system (out of memory).", detail=last_detail, code="killed_os")
                if _is_vram_error(last_detail):
                    raise EngineError("Insufficient VRAM for video frame upscaling. Try a lower resolution.", detail=last_detail, code="vram")
                raise EngineError(f"Real-ESRGAN failed on video frames (exit code {last_rc}).", detail=last_detail, code="failed")

            shutil.rmtree(current_frames_dir, ignore_errors=True)
            current_frames_dir = frames_up
            current_h = info.height * esrgan_scale

            # Resize to exact target dimensions before RIFE if needed
            if need_rife and current_h != out_h:
                frames_scaled = work_dir / "frames_scaled"
                frames_scaled.mkdir()
                emit(0.56, f"Resizing frames to {out_w}×{out_h}…")
                rc, detail = _run_cancelable(
                    [
                        "ffmpeg", "-y", "-v", "error",
                        "-i", str(current_frames_dir / "%08d.jpg"),
                        "-vf", f"scale={out_w}:{out_h}:flags=lanczos",
                        "-qscale:v", "2",
                        str(frames_scaled / "%08d.jpg"),
                    ],
                    should_cancel,
                )
                if rc != 0:
                    raise EngineError(f"Failed to resize frames (exit code {rc}).", detail=detail, code="failed")
                shutil.rmtree(current_frames_dir, ignore_errors=True)
                current_frames_dir = frames_scaled

        # Step 2: RIFE AI frame interpolation
        if need_rife:
            rife_bin = find_rife_binary()
            rife_model = find_rife_model()
            assert rife_bin is not None and rife_model is not None

            target_frames = max(n_in * 2, int(round(n_in * (job.target_fps / info.fps))))
            frames_rife = work_dir / "frames_rife"
            frames_rife.mkdir()

            rife_start = 0.58 if need_upscale else 0.12
            rife_span = 0.30 if need_upscale else 0.74

            def _poll_rife() -> None:
                done_cnt = len(list(frames_rife.glob("*.jpg")))
                frac = rife_start + rife_span * min(1.0, done_cnt / max(1, target_frames))
                emit(frac, f"RIFE {job.target_fps} fps ({done_cnt}/{target_frames})…")

            cmd = [
                str(rife_bin),
                "-i", str(current_frames_dir),
                "-o", str(frames_rife),
                "-n", str(target_frames),
                "-m", str(rife_model),
                "-g", str(job.gpu),
                "-f", "%08d.jpg",
            ]
            if out_h >= 1440:
                cmd.append("-u")

            rc, detail = _run_cancelable(cmd, should_cancel, _poll_rife)
            if rc != 0:
                if _is_gpu_invalid_error(detail):
                    raise EngineError(
                        f"GPU index {job.gpu} is invalid or does not support Vulkan.",
                        detail=detail,
                        code="invalid_gpu",
                    )
                if rc in (-9, 137):
                    raise EngineError("Process killed by system (out of memory).", detail=detail, code="killed_os")
                if _is_vram_error(detail):
                    raise EngineError("Insufficient VRAM during RIFE interpolation.", detail=detail, code="vram")
                raise EngineError(f"RIFE interpolation failed (exit code {rc}).", detail=detail, code="failed")

            shutil.rmtree(current_frames_dir, ignore_errors=True)
            current_frames_dir = frames_rife

        # Step 3: Encode final MP4
        emit(0.90, "Encoding MP4…")
        _encode_from_frames(
            frames_dir=current_frames_dir,
            src_video=job.src,
            out_mp4=tmp_out,
            fps=out_fps,
            out_w=out_w,
            out_h=out_h,
            has_audio=info.has_audio,
            gpu=job.gpu,
            should_cancel=should_cancel,
        )

        emit(0.97, "Saving video…")
        _atomic_move_video(tmp_out, job.out)
        on_progress(1.0, "Done")
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)

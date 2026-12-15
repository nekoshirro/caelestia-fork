#!/usr/bin/env python3
"""Headless verification suite for Aurora Upscale engine, GPU detection, and imaging guards."""

from __future__ import annotations

import shutil
import sys
import tempfile
import threading
import time
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from aurora import BINARY_PATH, JOBS_DIR, MODELS_DIR
from aurora.engine import EngineError, Job, MODELS, check_backend_ready, run_job
from aurora.gpu import detect_gpus
from aurora.imaging import check_output_guard, resolve_output_path


def _make_rgba_sample(path: Path, size: int = 64) -> None:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rectangle([8, 8, size - 8, size - 8], fill=(70, 140, 235, 255))
    draw.ellipse([16, 16, size - 16, size - 16], fill=(240, 180, 50, 180))
    img.save(path, format="PNG")


def _make_rgb_sample(path: Path, size: int = 64) -> None:
    img = Image.new("RGB", (size, size), (30, 50, 90))
    draw = ImageDraw.Draw(img)
    draw.rectangle([10, 10, size - 10, size - 10], fill=(210, 110, 40))
    img.save(path, format="PNG")


def main() -> int:
    tmp_dir = Path(tempfile.mkdtemp(prefix="aurora_smoke_"))
    try:
        # 1. Binary & models exist and executable
        ready, msg = check_backend_ready()
        assert ready, f"Backend not ready: {msg}"
        assert BINARY_PATH.is_file() and MODELS_DIR.is_dir()
        print("[1/8] Binary & models OK")

        # 2. 64x64 RGBA -> 4x -> 256x256 RGBA, alpha preserved
        rgba_in = tmp_dir / "rgba64.png"
        rgba_out = tmp_dir / "rgba256.png"
        _make_rgba_sample(rgba_in, 64)
        run_job(
            Job(src=rgba_in, out=rgba_out, model=MODELS["anime"], scale=4, gpu=1),
            lambda p, s: None,
            lambda: False,
        )
        with Image.open(rgba_out) as out_img:
            assert out_img.size == (256, 256), f"Unexpected 4x size: {out_img.size}"
            assert out_img.mode == "RGBA", f"Expected RGBA, got {out_img.mode}"
            a_min, a_max = out_img.getchannel("A").getextrema()
            assert a_min < 50 and a_max > 200, f"Alpha lost: {(a_min, a_max)}"
        print("[2/8] 64x64 RGBA -> 4x 256x256 alpha intact OK")

        # 3. 64x64 RGB -> 2x -> 128x128; -> 8x -> 512x512
        rgb_in = tmp_dir / "rgb64.png"
        rgb_2x = tmp_dir / "rgb128.png"
        rgb_8x = tmp_dir / "rgb512.png"
        _make_rgb_sample(rgb_in, 64)
        run_job(
            Job(src=rgb_in, out=rgb_2x, model=MODELS["anime"], scale=2, gpu=1),
            lambda p, s: None,
            lambda: False,
        )
        with Image.open(rgb_2x) as img2:
            assert img2.size == (128, 128), f"Unexpected 2x size: {img2.size}"

        run_job(
            Job(src=rgb_in, out=rgb_8x, model=MODELS["anime"], scale=8, gpu=1),
            lambda p, s: None,
            lambda: False,
        )
        with Image.open(rgb_8x) as img8:
            assert img8.size == (512, 512), f"Unexpected 8x size: {img8.size}"
        print("[3/8] 2x (128x128) & 8x (512x512) OK")

        # 4. Cancel 512x512 4x after 0.3 s -> returns <= 3 s, no temp files left
        big_in = tmp_dir / "big512.png"
        big_out = tmp_dir / "big2048.png"
        _make_rgb_sample(big_in, 512)
        cancel_flag = threading.Event()
        timer = threading.Timer(0.3, cancel_flag.set)
        timer.start()
        t_start = time.monotonic()
        cancelled = False
        try:
            run_job(
                Job(src=big_in, out=big_out, model=MODELS["anime"], scale=4, gpu=1),
                lambda p, s: None,
                cancel_flag.is_set,
            )
        except EngineError as exc:
            assert exc.code == "cancelled", f"Expected cancelled, got {exc.code}: {exc.message}"
            cancelled = True
        finally:
            timer.cancel()
        elapsed_cancel = time.monotonic() - t_start
        assert cancelled, "Cancel job did not raise EngineError(code='cancelled')"
        assert elapsed_cancel <= 3.0, f"Cancel took too long: {elapsed_cancel:.2f}s"
        leftover = list(JOBS_DIR.iterdir()) if JOBS_DIR.exists() else []
        assert not leftover, f"Temp jobs left behind: {leftover}"
        print(f"[4/8] Cancel <= 3s ({elapsed_cancel:.2f}s) & temp clean OK")

        # 5. Guard rejects 20000x20000 8x before subprocess
        ok, out_px, est_mb = check_output_guard(20000, 20000, 8)
        assert not ok and out_px > 150_000_000 and est_mb > 0
        huge_in = tmp_dir / "huge20k.png"
        huge_out = tmp_dir / "huge_out.png"
        prev_limit = Image.MAX_IMAGE_PIXELS
        Image.MAX_IMAGE_PIXELS = None
        try:
            Image.new("1", (20000, 20000), 0).save(huge_in, format="PNG")
        finally:
            Image.MAX_IMAGE_PIXELS = prev_limit
        guard_hit = False
        try:
            run_job(
                Job(src=huge_in, out=huge_out, model=MODELS["anime"], scale=8, gpu=1),
                lambda p, s: None,
                lambda: False,
            )
        except EngineError as exc:
            assert exc.code == "guard", f"Expected guard error, got {exc.code}"
            guard_hit = True
        assert guard_hit, "Guard did not reject 20000x20000 8x job"
        print("[5/8] 150 MPix guard OK")

        # 6. detect_gpus returns >= 2 devices with NVIDIA and AMD/Radeon
        gpus = detect_gpus(force=True)
        assert len(gpus) >= 2, f"Expected >= 2 GPUs, got {gpus}"
        names = " | ".join(g.name for g in gpus)
        assert "NVIDIA" in names.upper() and ("AMD" in names.upper() or "RADEON" in names.upper()), names
        print(f"[6/8] detect_gpus OK ({len(gpus)} GPUs)")

        # 7. Monotonic progress 0->1 (tol 0.02), >= 3 callbacks
        prog_in = tmp_dir / "prog256.png"
        prog_out = tmp_dir / "prog1024.png"
        _make_rgb_sample(prog_in, 256)
        progress_values: list[float] = []
        run_job(
            Job(src=prog_in, out=prog_out, model=MODELS["anime"], scale=4, gpu=1),
            lambda p, s: progress_values.append(p),
            lambda: False,
        )
        assert len(progress_values) >= 3, f"Too few progress callbacks: {progress_values}"
        for prev_p, cur_p in zip(progress_values, progress_values[1:]):
            assert cur_p + 0.02 >= prev_p, f"Non-monotonic progress: {prev_p} -> {cur_p}"
        assert progress_values[-1] == 1.0, f"Final progress not 1.0: {progress_values[-1]}"
        print(f"[7/8] Monotonic progress OK ({len(progress_values)} callbacks)")

        # 8. Output naming never overwrites input & collision appends (2)
        out_dir = tmp_dir / "out"
        out_dir.mkdir(parents=True, exist_ok=True)
        src_sample = out_dir / "photo.png"
        src_sample.write_bytes(b"src")
        first_out = resolve_output_path(src_sample, out_dir, 4)
        assert first_out.name == "photo_4x.png" and first_out.resolve() != src_sample.resolve()
        first_out.write_bytes(b"existing")
        second_out = resolve_output_path(src_sample, out_dir, 4)
        assert second_out.name == "photo_4x (2).png"
        print("[8/8] Output naming & collision OK")

        print("ALL_SMOKE_CHECKS_PASSED")
        return 0
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())

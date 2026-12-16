"""End-to-end smoke test for Aurora Upscale video AI pipeline (Real-ESRGAN + RIFE)."""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from aurora.engine import EngineError, MODELS  # noqa: E402
from aurora.video import (  # noqa: E402
    VideoJob,
    check_video_backend_ready,
    extract_video_poster,
    probe_video,
    resolve_video_output_path,
    run_video_job,
)


def main() -> int:
    ready, reason = check_video_backend_ready(need_upscale=True, need_rife=True)
    assert ready, f"Video backend not ready: {reason}"
    print("[1/5] Video backend (ffmpeg + Real-ESRGAN + RIFE) OK")

    tmp = Path(tempfile.mkdtemp(prefix="aurora_vid_smoke_"))
    try:
        src = tmp / "input.mp4"
        out_dir = tmp / "out"
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error",
                "-f", "lavfi", "-i", "testsrc=duration=0.4:size=320x180:rate=30",
                "-pix_fmt", "yuv420p", str(src),
            ],
            check=True,
        )
        vinfo = probe_video(src)
        assert vinfo.width == 320 and vinfo.height == 180
        poster = extract_video_poster(src)
        assert poster.size == (320, 180)
        print(f"[2/5] probe_video & poster OK ({vinfo.width}x{vinfo.height} @ {vinfo.fps:.0f}fps)")

        out_path = resolve_video_output_path(src, out_dir, target_height=720, target_fps=60)
        assert out_path.name == "input_720p_60fps.mp4"

        progresses: list[float] = []
        job = VideoJob(
            src=src,
            out=out_path,
            model=MODELS["anime"],
            target_height=720,
            target_fps=60,
            gpu=1,
        )
        run_video_job(job, lambda p, _lbl: progresses.append(p), lambda: False)
        assert out_path.is_file()
        assert progresses and progresses[-1] == 1.0
        assert all(b >= a for a, b in zip(progresses, progresses[1:])), "Progress went backwards!"
        out_info = probe_video(out_path)
        assert out_info.height == 720, f"Expected 720p, got {out_info.height}"
        assert abs(out_info.fps - 60.0) < 1.5, f"Expected ~60fps, got {out_info.fps}"
        print(f"[3/5] 180p30 -> 720p60 (Real-ESRGAN + RIFE) OK ({out_info.width}x{out_info.height} @ {out_info.fps:.1f}fps)")

        # Cancel check
        cancel_out = resolve_video_output_path(src, out_dir, target_height=720, target_fps=60)
        assert cancel_out.name == "input_720p_60fps (2).mp4"
        try:
            run_video_job(
                VideoJob(src=src, out=cancel_out, model=MODELS["anime"], target_height=720, target_fps=60, gpu=1),
                lambda _p, _l: None,
                lambda: True,
            )
            raise AssertionError("Expected cancel")
        except EngineError as exc:
            assert exc.code == "cancelled", f"Unexpected error code: {exc.code}"
        print("[4/5] Video cancel & output collision naming OK")

        # Cleanup check
        from aurora import JOBS_DIR
        leftover = list(JOBS_DIR.glob("vid_*"))
        assert not leftover, f"Leftover temp video dirs: {leftover}"
        print("[5/5] Temp cleanup OK")
        print("ALL_VIDEO_SMOKE_CHECKS_PASSED")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())

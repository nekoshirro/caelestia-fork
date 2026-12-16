# Aurora Upscale

Arch Linux desktop app (GTK4 + libadwaita + Python 3) for local AI image & video upscaling (`realesrgan-ncnn-vulkan`) and AI frame interpolation (`rife-ncnn-vulkan`), styled with dynamic Material You & Material 3 Expressive theming.

## Key Features

- **Image AI upscaling**: `2×`, `4×`, and `8×` (`4× → Lanczos ½ → 4×`) using `realesrgan-x4plus-anime` or `realesrgan-x4plus`.
- **Video AI upscaling & interpolation**:
  - Target resolution: `Original`, `720p`, `1080p`, `1440p`, `2160p`.
  - Target frame rate via **RIFE AI**: `Original`, `60`, `120`, `165` fps.
  - Hardware-accelerated NVENC (`h264_nvenc` on RTX 3050) with `libx264` fallback and audio stream preservation.
- **GPU selection**: Defaults to NVIDIA RTX 3050 (`-g 1`) while keeping AMD Radeon iGPU (`-g 0`) selectable, with a 1-second utilization ring.
- **Dynamic OKLCH theme**: Material You palette extracted from the input image or video poster frame (light & dark, WCAG AA verified).
- **Compare View**: Full-viewport Before/After split slider with 1:1 pixel zoom, alpha checkerboard, and keyboard shortcuts (`←/→`, `Home/End`, `Space`).

## Setup & Run

```bash
cd /home/hafidz/aurora-upscale
./scripts/fetch-realesrgan.sh    # Download & verify Real-ESRGAN binary + models (once)
./scripts/install-desktop.sh     # Install icon & desktop entry to app menu
./run.sh                         # Launch directly from terminal
```

Or launch **Aurora Upscale** from your application menu / `gtk-launch io.github.hafidz.AuroraUpscale`.

## Output

- Images are saved atomically to `~/Pictures/Upscale/<name>_<scale>x.png`.
- Videos are saved atomically to `~/Videos/Upscale/<name>_<res>p_<fps>fps.mp4`.
- Input files are never overwritten. UI previews are capped at 2048 px.

## License & Attribution

- Aurora Upscale code: MIT
- Real-ESRGAN: BSD-3-Clause
- realesrgan-ncnn-vulkan & rife-ncnn-vulkan: MIT
- ncnn Vulkan Engine: BSD-3-Clause

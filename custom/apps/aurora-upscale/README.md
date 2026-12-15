# Aurora Upscale

Arch Linux desktop app (GTK4 + libadwaita + Python 3) for local 2×, 4×, and 8× AI image upscaling using `realesrgan-ncnn-vulkan`, styled with dynamic Material You & Material 3 Expressive theming.

## Key Features

- **Local AI models**: `realesrgan-x4plus-anime` (illustrations/anime) and `realesrgan-x4plus` (photos).
- **2×, 4×, 8× scales**: 8× runs in two passes (`4× → Lanczos ½ → 4×`) with weighted 1:4 progress tracking.
- **GPU telemetry**: Supports Vulkan GPU selection (NVIDIA RTX 3050 default / AMD Radeon iGPU) with a 1-second utilization ring.
- **Dynamic OKLCH theme**: Material You palette extracted from the input image (light & dark, WCAG AA verified).
- **Compare View**: Full-viewport Before/After split slider with 1:1 pixel zoom, alpha checkerboard, and keyboard shortcuts (`←/→`, `Home/End`, `Space`).

## Setup & Run

```bash
cd /home/hafidz/aurora-upscale
./scripts/fetch-realesrgan.sh    # Download & verify binary + models (once)
./scripts/install-desktop.sh     # Install icon & desktop entry to app menu
./run.sh                         # Launch directly from terminal
```

Or launch **Aurora Upscale** from your application menu / `gtk-launch io.github.hafidz.AuroraUpscale`.

## Output

- Results are saved atomically to `~/Pictures/Upscale/<name>_<scale>x.png` (never overwrites input files).
- UI previews are capped at 2048 px to keep memory usage low.

## License & Attribution

- Aurora Upscale code: MIT
- Real-ESRGAN: BSD-3-Clause
- realesrgan-ncnn-vulkan & ncnn: MIT / BSD-3-Clause

## Limitations

- Processes one image at a time (no batch or video upscaling yet).
- No arbitrary freehand zoom beyond Fit and 1:1 modes.
- Memory guard blocks upscales exceeding 150 MPix before execution.

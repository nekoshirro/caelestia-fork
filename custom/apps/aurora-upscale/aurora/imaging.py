"""Image probing, memory guards, preview scaling, and atomic output helpers."""

from __future__ import annotations

import os
import shutil
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, UnidentifiedImageError

SUPPORTED_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp"}
MAX_OUTPUT_PIXELS = 150_000_000
PREVIEW_MAX_SIDE = 2048


@dataclass(frozen=True)
class ImageInfo:
    path: Path
    width: int
    height: int
    mode: str
    has_alpha: bool
    format: str
    file_size: int


def probe_image(path: Path) -> ImageInfo:
    """Validate and inspect image metadata without decoding full oversized pixels."""
    if path.suffix.lower() not in SUPPORTED_EXTS:
        raise ValueError(f"Unsupported format: {path.suffix or '(no extension)'}")
    if not path.is_file():
        raise ValueError(f"File not found: {path}")

    file_size = path.stat().st_size
    prev_limit = Image.MAX_IMAGE_PIXELS
    Image.MAX_IMAGE_PIXELS = None
    try:
        try:
            with Image.open(path) as img:
                width, height = img.size
                mode = img.mode
                fmt = img.format or path.suffix.lstrip(".").upper()
                has_alpha = mode in ("RGBA", "LA", "PA") or (
                    mode == "P" and "transparency" in img.info
                )
                # Only verify pixel stream when total pixels are reasonable for RAM.
                if width * height <= MAX_OUTPUT_PIXELS:
                    img.verify()
        except UnidentifiedImageError as exc:
            raise ValueError(f"Unrecognized or corrupted image format: {path.name}") from exc
        except Exception as exc:
            raise ValueError(f"Image file is corrupted or unreadable: {exc}") from exc
    finally:
        Image.MAX_IMAGE_PIXELS = prev_limit

    if width <= 0 or height <= 0:
        raise ValueError("Invalid image dimensions.")

    return ImageInfo(
        path=path,
        width=width,
        height=height,
        mode=mode,
        has_alpha=has_alpha,
        format=fmt,
        file_size=file_size,
    )


def estimate_peak_mb(width: int, height: int, scale: int) -> int:
    """Conservative peak RAM/buffer estimate (MB) for output + intermediate pass."""
    out_pixels = width * scale * height * scale
    return max(1, int(round((out_pixels * 4 * 2.5) / (1024 * 1024))))


def check_output_guard(width: int, height: int, scale: int) -> tuple[bool, int, int]:
    """Return (allowed, output_pixels, estimated_peak_mb)."""
    out_pixels = width * scale * height * scale
    est_mb = estimate_peak_mb(width, height, scale)
    return (out_pixels <= MAX_OUTPUT_PIXELS, out_pixels, est_mb)


def make_preview(path: Path, max_side: int = PREVIEW_MAX_SIDE) -> Image.Image:
    """Load an RGBA preview resized so longest side <= max_side."""
    prev_limit = Image.MAX_IMAGE_PIXELS
    Image.MAX_IMAGE_PIXELS = None
    try:
        with Image.open(path) as img:
            rgba = img.convert("RGBA")
            w, h = rgba.size
            longest = max(w, h)
            if longest > max_side:
                ratio = max_side / float(longest)
                new_size = (max(1, int(round(w * ratio))), max(1, int(round(h * ratio))))
                return rgba.resize(new_size, Image.Resampling.LANCZOS)
            return rgba.copy()
    finally:
        Image.MAX_IMAGE_PIXELS = prev_limit


def split_alpha(img: Image.Image) -> tuple[Image.Image, Image.Image | None]:
    """Split RGBA image into RGB + alpha channel, or (RGB, None) if opaque."""
    if img.mode in ("RGBA", "LA", "PA") or (img.mode == "P" and "transparency" in img.info):
        rgba = img.convert("RGBA")
        alpha = rgba.getchannel("A")
        return rgba.convert("RGB"), alpha
    return img.convert("RGB"), None


def merge_alpha(rgb: Image.Image, alpha: Image.Image | None) -> Image.Image:
    """Merge optional alpha channel back into RGB image."""
    base = rgb.convert("RGB")
    if alpha is None:
        return base
    if alpha.size != base.size:
        alpha = alpha.resize(base.size, Image.Resampling.LANCZOS)
    rgba = base.convert("RGBA")
    rgba.putalpha(alpha)
    return rgba


def resolve_output_path(src: Path, output_dir: Path, scale: int) -> Path:
    """Compute collision-safe output path that never overwrites src."""
    src_resolved = src.resolve()
    stem = src.stem
    candidate = output_dir / f"{stem}_{scale}x.png"
    counter = 2
    while candidate.exists() or candidate.resolve() == src_resolved:
        candidate = output_dir / f"{stem}_{scale}x ({counter}).png"
        counter += 1
    return candidate


def save_copy_atomic(src: Path, dst: Path) -> Path:
    """Atomically copy src to dst using a .part file in the destination directory."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    part = dst.parent / f".{dst.name}.part"
    try:
        shutil.copyfile(src, part)
        os.replace(part, dst)
    except Exception:
        part.unlink(missing_ok=True)
        raise
    return dst

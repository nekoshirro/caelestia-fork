#!/usr/bin/env python3
"""WCAG AA contrast and Material You token verification for Aurora Upscale."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from aurora.theme import (
    build_palette,
    emit_css,
    extract_seed_from_image,
    hex_to_srgb,
    oklab_to_oklch,
    srgb_to_oklab,
    wcag_contrast,
)

SEEDS = ["#4285F4", "#E91E63", "#00BFA5", "#3E2723"]

REQUIRED_AA_PAIRS = [
    ("on-surface", "surface"),
    ("on-surface-variant", "surface"),
    ("on-primary", "primary"),
    ("on-primary-container", "primary-container"),
    ("on-secondary", "secondary"),
    ("on-secondary-container", "secondary-container"),
    ("on-tertiary", "tertiary"),
    ("on-tertiary-container", "tertiary-container"),
    ("on-error", "error"),
    ("on-error-container", "error-container"),
    ("on-surface", "surface-container-lowest"),
    ("on-surface", "surface-container-low"),
    ("on-surface", "surface-container"),
    ("on-surface", "surface-container-high"),
    ("on-surface", "surface-container-highest"),
    ("primary", "surface"),
]


def main() -> int:
    for seed in SEEDS:
        for dark in (False, True):
            palette = build_palette(seed, dark)
            mode_label = "dark" if dark else "light"
            for fg, bg in REQUIRED_AA_PAIRS:
                ratio = wcag_contrast(palette[fg], palette[bg])
                assert ratio >= 4.5, (
                    f"{seed} {mode_label}: {fg} ({palette[fg]}) / {bg} ({palette[bg]}) "
                    f"contrast {ratio:.2f} < 4.5"
                )
            outline_ratio = wcag_contrast(palette["outline"], palette["surface"])
            assert outline_ratio >= 3.0, (
                f"{seed} {mode_label}: outline ({palette['outline']}) / surface ({palette['surface']}) "
                f"contrast {outline_ratio:.2f} < 3.0"
            )
            css = emit_css(palette)
            assert "@" not in css, f"Unresolved token in CSS for {seed} {mode_label}"

    # Verify image seed extraction produces expected hue regions
    blue_img = Image.new("RGB", (64, 64), (35, 115, 240))
    blue_seed = extract_seed_from_image(blue_img)
    _, _, bh = oklab_to_oklch(*srgb_to_oklab(*hex_to_srgb(blue_seed)))
    assert 200 <= bh <= 290, f"Blue image hue out of range: {bh:.1f}"

    sunset_img = Image.new("RGB", (64, 64), (240, 120, 40))
    sunset_seed = extract_seed_from_image(sunset_img)
    _, _, sh = oklab_to_oklch(*srgb_to_oklab(*hex_to_srgb(sunset_seed)))
    assert 15 <= sh <= 85, f"Sunset image hue out of range: {sh:.1f}"

    print("CONTRAST_AND_THEME_OK (4 seeds x light/dark + image seed hues)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Material You dynamic OKLCH color system, image seed extraction, and CSS emission."""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image

DEFAULT_SEED_HEX = "#4285F4"
_STYLE_PATH = Path(__file__).resolve().parent / "style.css"


def _clamp01(x: float) -> float:
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def _srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _linear_to_srgb(c: float) -> float:
    c = _clamp01(c)
    return 12.92 * c if c <= 0.0031308 else 1.055 * (c ** (1.0 / 2.4)) - 0.055


def hex_to_srgb(hex_color: str) -> tuple[float, float, float]:
    h = hex_color.lstrip("#")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0)


def srgb_to_hex(r: float, g: float, b: float) -> str:
    ri = int(round(_clamp01(r) * 255.0))
    gi = int(round(_clamp01(g) * 255.0))
    bi = int(round(_clamp01(b) * 255.0))
    return f"#{ri:02x}{gi:02x}{bi:02x}"


def hex_to_rgba(hex_color: str, alpha: float = 1.0) -> tuple[float, float, float, float]:
    r, g, b = hex_to_srgb(hex_color)
    return (r, g, b, alpha)


def srgb_to_oklab(r: float, g: float, b: float) -> tuple[float, float, float]:
    lr, lg, lb = _srgb_to_linear(r), _srgb_to_linear(g), _srgb_to_linear(b)
    l_ = math.cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
    m_ = math.cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
    s_ = math.cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
    L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
    a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    b_val = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return (L, a, b_val)


def oklab_to_linear_srgb(L: float, a: float, b: float) -> tuple[float, float, float]:
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l = l_ * l_ * l_
    m = m_ * m_ * m_
    s = s_ * s_ * s_
    r = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    b_val = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return (r, g, b_val)


def oklab_to_oklch(L: float, a: float, b: float) -> tuple[float, float, float]:
    C = math.hypot(a, b)
    h = math.degrees(math.atan2(b, a)) % 360.0
    return (L, C, h)


def oklch_to_hex(L: float, C: float, h_deg: float) -> str:
    """Convert OKLCH to sRGB hex with <=24-step binary-search chroma gamut clipping."""
    L = _clamp01(L)
    if L <= 0.0:
        return srgb_to_hex(0.0, 0.0, 0.0)
    if L >= 1.0:
        return srgb_to_hex(1.0, 1.0, 1.0)

    h_rad = math.radians(h_deg)
    cos_h = math.cos(h_rad)
    sin_h = math.sin(h_rad)

    def in_gamut(chroma: float) -> tuple[bool, tuple[float, float, float]]:
        lr, lg, lb = oklab_to_linear_srgb(L, chroma * cos_h, chroma * sin_h)
        ok = (-1e-6 <= lr <= 1.0 + 1e-6) and (-1e-6 <= lg <= 1.0 + 1e-6) and (-1e-6 <= lb <= 1.0 + 1e-6)
        return ok, (lr, lg, lb)

    ok, rgb_lin = in_gamut(C)
    if not ok:
        lo, hi = 0.0, C
        for _ in range(24):
            mid = 0.5 * (lo + hi)
            mid_ok, _ = in_gamut(mid)
            if mid_ok:
                lo = mid
            else:
                hi = mid
        _, rgb_lin = in_gamut(lo)

    return srgb_to_hex(
        _linear_to_srgb(rgb_lin[0]),
        _linear_to_srgb(rgb_lin[1]),
        _linear_to_srgb(rgb_lin[2]),
    )


def _relative_luminance(hex_color: str) -> float:
    r, g, b = hex_to_srgb(hex_color)
    return 0.2126 * _srgb_to_linear(r) + 0.7152 * _srgb_to_linear(g) + 0.0722 * _srgb_to_linear(b)


def wcag_contrast(hex_a: str, hex_b: str) -> float:
    """Compute WCAG 2.1 contrast ratio between two hex colors."""
    la = _relative_luminance(hex_a)
    lb = _relative_luminance(hex_b)
    lighter, darker = (la, lb) if la >= lb else (lb, la)
    return (lighter + 0.05) / (darker + 0.05)


def blend_hex(base_hex: str, overlay_hex: str, alpha: float) -> str:
    """Alpha-composite overlay_hex onto base_hex in sRGB."""
    br, bg, bb = hex_to_srgb(base_hex)
    ovr, ovg, ovb = hex_to_srgb(overlay_hex)
    return srgb_to_hex(
        br * (1.0 - alpha) + ovr * alpha,
        bg * (1.0 - alpha) + ovg * alpha,
        bb * (1.0 - alpha) + ovb * alpha,
    )


def _tone_hex(tone: float, base_c: float, factor: float, h_deg: float) -> str:
    t_norm = _clamp01(tone / 100.0)
    c_eff = base_c * factor * (1.0 - 0.6 * abs(2.0 * t_norm - 1.0))
    return oklch_to_hex(t_norm, max(0.0, c_eff), h_deg)


def _ensure_contrast(
    tone: float,
    base_c: float,
    factor: float,
    h_deg: float,
    against_hex: str,
    min_ratio: float,
    darker_if_needed: bool,
) -> str:
    candidate = _tone_hex(tone, base_c, factor, h_deg)
    if wcag_contrast(candidate, against_hex) >= min_ratio:
        return candidate
    step = -1.5 if darker_if_needed else 1.5
    cur_t = tone
    for _ in range(45):
        cur_t = max(0.0, min(100.0, cur_t + step))
        candidate = _tone_hex(cur_t, base_c, factor, h_deg)
        if wcag_contrast(candidate, against_hex) >= min_ratio:
            return candidate
        if cur_t in (0.0, 100.0):
            break
    return candidate


def extract_seed_from_image(img: Image.Image) -> str:
    """Extract dominant vibrant seed hex from an image via 16-color quantization."""
    small = img.convert("RGB").resize((256, 256), Image.Resampling.BILINEAR)
    quantized = small.quantize(colors=16, method=Image.Quantize.MEDIANCUT)
    palette_data = quantized.getpalette() or []
    counts = quantized.getcolors(maxcolors=16) or []

    best_score = -1.0
    best_lch: tuple[float, float, float] | None = None

    for count, idx in counts:
        base = idx * 3
        if base + 2 >= len(palette_data):
            continue
        r = palette_data[base] / 255.0
        g = palette_data[base + 1] / 255.0
        b = palette_data[base + 2] / 255.0
        L, a, b_val = srgb_to_oklab(r, g, b)
        L_lch, C, h = oklab_to_oklch(L, a, b_val)
        if L_lch > 0.92 or L_lch < 0.08:
            continue
        score = float(count) * (0.15 + C)
        if score > best_score:
            best_score = score
            best_lch = (L_lch, C, h)

    if best_lch is None:
        return DEFAULT_SEED_HEX

    L_lch, C, h = best_lch
    clamped_c = max(0.05, min(0.16, C))
    return oklch_to_hex(max(0.35, min(0.70, L_lch)), clamped_c, h)


def build_palette(seed_hex: str, dark: bool) -> dict[str, str]:
    """Generate complete Material You token dictionary for light or dark mode."""
    try:
        r, g, b = hex_to_srgb(seed_hex)
    except Exception:
        r, g, b = hex_to_srgb(DEFAULT_SEED_HEX)

    L, a, b_val = srgb_to_oklab(r, g, b)
    _, seed_c, seed_h = oklab_to_oklch(L, a, b_val)
    seed_c = max(0.04, min(0.20, seed_c))

    # Neutral & surface ladder
    t_bg = 6.0 if dark else 98.0
    surface = _tone_hex(t_bg, 0.008, 1.0, seed_h)
    surface_dim = _tone_hex(6.0 if dark else 87.0, 0.008, 1.0, seed_h)
    surface_bright = _tone_hex(24.0 if dark else 98.0, 0.008, 1.0, seed_h)
    surface_container_lowest = _tone_hex(4.0 if dark else 100.0, 0.008, 1.0, seed_h)
    surface_container_low = _tone_hex(10.0 if dark else 96.0, 0.008, 1.0, seed_h)
    surface_container = _tone_hex(12.0 if dark else 94.0, 0.008, 1.0, seed_h)
    surface_container_high = _tone_hex(17.0 if dark else 92.0, 0.008, 1.0, seed_h)
    surface_container_highest = _tone_hex(22.0 if dark else 90.0, 0.008, 1.0, seed_h)

    on_surface = _ensure_contrast(
        90.0 if dark else 10.0, 0.008, 1.0, seed_h, surface_container_highest if dark else surface_dim, 4.5, not dark
    )
    surface_variant = _tone_hex(30.0 if dark else 90.0, seed_c, 0.15, seed_h)
    on_surface_variant = _ensure_contrast(
        80.0 if dark else 30.0, seed_c, 0.15, seed_h, surface, 4.5, not dark
    )
    outline = _ensure_contrast(
        60.0 if dark else 50.0, seed_c, 0.15, seed_h, surface, 3.0, not dark
    )
    outline_variant = _tone_hex(30.0 if dark else 80.0, seed_c, 0.15, seed_h)

    def role_tokens(factor: float, h_deg: float, base_c: float = seed_c) -> tuple[str, str, str, str]:
        main = _ensure_contrast(80.0 if dark else 40.0, base_c, factor, h_deg, surface, 4.5, not dark)
        on_main = _ensure_contrast(20.0 if dark else 100.0, base_c, factor, h_deg, main, 4.5, dark)
        container = _tone_hex(30.0 if dark else 90.0, base_c, factor, h_deg)
        on_container = _ensure_contrast(90.0 if dark else 10.0, base_c, factor, h_deg, container, 4.5, not dark)
        return main, on_main, container, on_container

    primary, on_primary, primary_container, on_primary_container = role_tokens(1.00, seed_h)
    secondary, on_secondary, secondary_container, on_secondary_container = role_tokens(0.55, seed_h)
    tertiary, on_tertiary, tertiary_container, on_tertiary_container = role_tokens(0.80, (seed_h + 60.0) % 360.0)
    error, on_error, error_container, on_error_container = role_tokens(1.00, 25.0, base_c=0.19)

    inverse_surface = _tone_hex(90.0 if dark else 20.0, 0.008, 1.0, seed_h)
    inverse_on_surface = _ensure_contrast(20.0 if dark else 95.0, 0.008, 1.0, seed_h, inverse_surface, 4.5, dark)
    inverse_primary = _tone_hex(40.0 if dark else 80.0, seed_c, 1.00, seed_h)

    # Precomputed state layers & semi-transparent chip surface
    surface_hover = blend_hex(surface_container_low, on_surface, 0.08)
    surface_pressed = blend_hex(surface_container_low, on_surface, 0.12)
    primary_hover = blend_hex(primary, on_primary, 0.08)
    primary_pressed = blend_hex(primary, on_primary, 0.12)
    primary_disabled_bg = blend_hex(surface_container_low, on_surface, 0.12)
    on_surface_disabled = blend_hex(surface_container_low, on_surface, 0.38)
    sr, sg, sb = hex_to_srgb(surface)
    surface_chip_rgba = f"rgba({int(sr * 255)}, {int(sg * 255)}, {int(sb * 255)}, 0.82)"

    return {
        "primary": primary,
        "on-primary": on_primary,
        "primary-container": primary_container,
        "on-primary-container": on_primary_container,
        "secondary": secondary,
        "on-secondary": on_secondary,
        "secondary-container": secondary_container,
        "on-secondary-container": on_secondary_container,
        "tertiary": tertiary,
        "on-tertiary": on_tertiary,
        "tertiary-container": tertiary_container,
        "on-tertiary-container": on_tertiary_container,
        "error": error,
        "on-error": on_error,
        "error-container": error_container,
        "on-error-container": on_error_container,
        "background": surface,
        "surface": surface,
        "on-surface": on_surface,
        "surface-variant": surface_variant,
        "on-surface-variant": on_surface_variant,
        "surface-dim": surface_dim,
        "surface-bright": surface_bright,
        "surface-container-lowest": surface_container_lowest,
        "surface-container-low": surface_container_low,
        "surface-container": surface_container,
        "surface-container-high": surface_container_high,
        "surface-container-highest": surface_container_highest,
        "outline": outline,
        "outline-variant": outline_variant,
        "inverse-surface": inverse_surface,
        "inverse-on-surface": inverse_on_surface,
        "inverse-primary": inverse_primary,
        "scrim": srgb_to_hex(0.0, 0.0, 0.0),
        "surface-hover": surface_hover,
        "surface-pressed": surface_pressed,
        "primary-hover": primary_hover,
        "primary-pressed": primary_pressed,
        "primary-disabled-bg": primary_disabled_bg,
        "on-surface-disabled": on_surface_disabled,
        "surface-chip-rgba": surface_chip_rgba,
    }


def emit_css(palette: dict[str, str]) -> str:
    """Substitute all @token@ placeholders in aurora/style.css and return GTK CSS."""
    css = _STYLE_PATH.read_text(encoding="utf-8")
    for key in sorted(palette.keys(), key=len, reverse=True):
        css = css.replace(f"@{key}@", palette[key])
    if "@" in css:
        raise ValueError("Unresolved @token@ placeholder found in generated CSS")
    return css

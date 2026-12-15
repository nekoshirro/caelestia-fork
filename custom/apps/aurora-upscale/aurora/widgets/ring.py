"""270-degree GPU utilization ring widget with Material You tokens and reduced-motion support."""

from __future__ import annotations

import math

import cairo
import gi

gi.require_version("Adw", "1")
gi.require_version("Gtk", "4.0")
from gi.repository import Adw, Gtk

from aurora.gpu import GpuStats
from aurora.theme import build_palette, DEFAULT_SEED_HEX, hex_to_rgba


class GpuRing(Gtk.Box):
    """132x132 270-degree GPU telemetry arc with animated percentage and VRAM/temp readout."""

    def __init__(self) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.set_halign(Gtk.Align.CENTER)

        self._palette: dict[str, str] = build_palette(DEFAULT_SEED_HEX, False)
        self._is_nvidia = True
        self._display_pct = 0.0
        self._target_pct = 0.0
        self._has_value = False
        self._anim: Adw.TimedAnimation | None = None

        self._area = Gtk.DrawingArea()
        self._area.set_content_width(116)
        self._area.set_content_height(116)
        self._area.set_halign(Gtk.Align.CENTER)
        self._area.set_draw_func(self._on_draw)
        self._area.update_property(
            [Gtk.AccessibleProperty.LABEL],
            ["GPU utilization"],
        )
        self.append(self._area)

        self._name_label = Gtk.Label(label="RTX 3050")
        self._name_label.add_css_class("section-label")
        self._name_label.set_halign(Gtk.Align.CENTER)
        self.append(self._name_label)

        self._detail_label = Gtk.Label(label="Monitoring GPU…")
        self._detail_label.add_css_class("aurora-caption")
        self._detail_label.add_css_class("aurora-num")
        self._detail_label.set_halign(Gtk.Align.CENTER)
        self.append(self._detail_label)

    def set_palette(self, palette: dict[str, str]) -> None:
        self._palette = palette
        self._area.queue_draw()

    def update_stats(self, stats: GpuStats) -> None:
        self._is_nvidia = stats.is_nvidia
        self._name_label.set_text(stats.short_name)

        if stats.utilization is None:
            self._has_value = False
            self._set_pct(0.0)
            self._detail_label.set_text("GPU data unavailable")
            self._area.set_tooltip_text(stats.error or "Failed to read GPU status")
            return

        self._has_value = True
        self._set_pct(float(stats.utilization))
        self._area.set_tooltip_text(stats.name)

        parts: list[str] = []
        if stats.is_nvidia and stats.vram_used_mb is not None and stats.vram_total_mb is not None:
            used_gb = stats.vram_used_mb / 1024.0
            total_gb = stats.vram_total_mb / 1024.0
            parts.append(f"VRAM {used_gb:.1f}/{total_gb:.1f} GB")
        elif not stats.is_nvidia:
            parts.append("Shared memory")
        if stats.temp_c is not None:
            parts.append(f"{stats.temp_c} °C")
        self._detail_label.set_text(" · ".join(parts) if parts else stats.name)

    def _set_pct(self, pct: float) -> None:
        clamped = max(0.0, min(100.0, pct))
        self._target_pct = clamped

        settings = Gtk.Settings.get_default()
        animations_on = bool(settings.props.gtk_enable_animations) if settings is not None else True
        if not animations_on or abs(clamped - self._display_pct) < 0.5:
            if self._anim is not None:
                self._anim.pause()
            self._display_pct = clamped
            self._area.queue_draw()
            return

        if self._anim is not None:
            self._anim.pause()

        target = Adw.CallbackAnimationTarget.new(self._on_anim_value)
        anim = Adw.TimedAnimation.new(self._area, self._display_pct, clamped, 200, target)
        anim.set_easing(Adw.Easing.EASE_OUT_CUBIC)
        self._anim = anim
        anim.play()

    def _on_anim_value(self, value: float) -> None:
        self._display_pct = value
        self._area.queue_draw()

    def _on_draw(self, _area: Gtk.DrawingArea, cr: cairo.Context, width: int, height: int) -> None:
        cx = width / 2.0
        cy = height / 2.0
        radius = min(width, height) / 2.0 - 11.0
        start_rad = math.radians(-225.0)
        end_rad = math.radians(45.0)

        cr.set_line_width(11.0)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)

        # Track arc
        tr, tg, tb, ta = hex_to_rgba(self._palette["surface-container-highest"])
        cr.set_source_rgba(tr, tg, tb, ta)
        cr.arc(cx, cy, radius, start_rad, end_rad)
        cr.stroke()

        # Value arc
        if self._has_value and self._display_pct > 0.0:
            fill_key = "primary" if self._is_nvidia else "tertiary"
            fr, fg, fb, fa = hex_to_rgba(self._palette[fill_key])
            cr.set_source_rgba(fr, fg, fb, fa)
            sweep = math.radians(270.0 * (self._display_pct / 100.0))
            cr.arc(cx, cy, radius, start_rad, start_rad + sweep)
            cr.stroke()

        # Center percentage text
        text = f"{int(round(self._display_pct))}%" if self._has_value else "—"
        tx, ty, tz, tw = hex_to_rgba(self._palette["on-surface"])
        cr.set_source_rgba(tx, ty, tz, tw)
        cr.select_font_face("Google Sans Flex", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(24.0)
        ext = cr.text_extents(text)
        cr.move_to(cx - (ext.width / 2.0 + ext.x_bearing), cy - (ext.height / 2.0 + ext.y_bearing))
        cr.show_text(text)

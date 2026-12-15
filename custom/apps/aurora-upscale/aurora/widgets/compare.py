"""Before/After split compare widget with 1:1 pan, checkerboard alpha, and keyboard control."""

from __future__ import annotations

import cairo
import gi
from PIL import Image

gi.require_version("Gdk", "4.0")
gi.require_version("Graphene", "1.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, GLib, Graphene, Gtk

from aurora.theme import DEFAULT_SEED_HEX, build_palette, hex_to_rgba


def _rect(x: float, y: float, w: float, h: float) -> Graphene.Rect:
    r = Graphene.Rect.alloc()
    r.init(float(x), float(y), float(w), float(h))
    return r


def _pil_to_texture(img: Image.Image) -> Gdk.Texture:
    rgba = img.convert("RGBA")
    w, h = rgba.size
    data = GLib.Bytes.new(rgba.tobytes())
    return Gdk.MemoryTexture.new(w, h, Gdk.MemoryFormat.R8G8B8A8, data, w * 4)


class _SplitCanvas(Gtk.Widget):
    """Custom snapshot canvas rendering before/after textures with clip divider and 1:1 pan."""

    def __init__(self) -> None:
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_focusable(True)
        self.set_overflow(Gtk.Overflow.HIDDEN)
        self.add_css_class("compare-focus")
        self.update_property(
            [Gtk.AccessibleProperty.LABEL],
            ["Before and after image comparison canvas"],
        )

        self._palette: dict[str, str] = build_palette(DEFAULT_SEED_HEX, False)
        self._before_tex: Gdk.Texture | None = None
        self._after_tex: Gdk.Texture | None = None
        self._split: float = 0.5
        self._one_to_one: bool = False
        self._pan_x: float = 0.0
        self._pan_y: float = 0.0
        self._drag_mode: str = "split"
        self._drag_start_pan: tuple[float, float] = (0.0, 0.0)
        self._drag_start_split: float = 0.5

        drag = Gtk.GestureDrag.new()
        drag.connect("drag-begin", self._on_drag_begin)
        drag.connect("drag-update", self._on_drag_update)
        self.add_controller(drag)

        click = Gtk.GestureClick.new()
        click.connect("pressed", self._on_click)
        self.add_controller(click)

        key = Gtk.EventControllerKey.new()
        key.connect("key-pressed", self._on_key_pressed)
        self.add_controller(key)

    def set_palette(self, palette: dict[str, str]) -> None:
        self._palette = palette
        self.queue_draw()

    def set_textures(self, before_tex: Gdk.Texture | None, after_tex: Gdk.Texture | None) -> None:
        self._before_tex = before_tex
        self._after_tex = after_tex
        self._split = 0.5
        self._pan_x = 0.0
        self._pan_y = 0.0
        self.queue_draw()

    def set_one_to_one(self, enabled: bool) -> None:
        self._one_to_one = enabled
        self._pan_x = 0.0
        self._pan_y = 0.0
        self.queue_draw()

    def _draw_rect_for_widget(self, width: int, height: int) -> tuple[float, float, float, float]:
        ref = self._after_tex or self._before_tex
        if ref is None or width <= 0 or height <= 0:
            return (0.0, 0.0, float(width), float(height))
        tw = float(ref.get_width())
        th = float(ref.get_height())
        if self._one_to_one:
            dx = (width - tw) / 2.0 + self._pan_x
            dy = (height - th) / 2.0 + self._pan_y
            return (dx, dy, tw, th)
        scale = min(width / tw, height / th)
        dw = tw * scale
        dh = th * scale
        return ((width - dw) / 2.0, (height - dh) / 2.0, dw, dh)

    def _on_drag_begin(self, _gesture: Gtk.GestureDrag, start_x: float, _start_y: float) -> None:
        self.grab_focus()
        width = max(1, self.get_width())
        split_px = self._split * width
        if self._one_to_one and abs(start_x - split_px) > 26.0:
            self._drag_mode = "pan"
            self._drag_start_pan = (self._pan_x, self._pan_y)
        else:
            self._drag_mode = "split"
            self._drag_start_split = self._split
            if not self._one_to_one:
                self._split = max(0.0, min(1.0, start_x / width))
                self.queue_draw()

    def _on_drag_update(self, _gesture: Gtk.GestureDrag, offset_x: float, offset_y: float) -> None:
        width = max(1, self.get_width())
        if self._drag_mode == "pan":
            self._pan_x = self._drag_start_pan[0] + offset_x
            self._pan_y = self._drag_start_pan[1] + offset_y
        else:
            base_px = self._drag_start_split * width if self._one_to_one else self._split * width
            if self._one_to_one:
                self._split = max(0.0, min(1.0, (base_px + offset_x) / width))
            else:
                ok, sx, _sy = _gesture.get_start_point()
                cur_x = (sx + offset_x) if ok else (self._drag_start_split * width + offset_x)
                self._split = max(0.0, min(1.0, cur_x / width))
        self.queue_draw()

    def _on_click(self, _gesture: Gtk.GestureClick, _n_press: int, x: float, _y: float) -> None:
        self.grab_focus()
        if not self._one_to_one and self._after_tex is not None:
            width = max(1, self.get_width())
            self._split = max(0.0, min(1.0, x / width))
            self.queue_draw()

    def _on_key_pressed(self, _ctrl: Gtk.EventControllerKey, keyval: int, _keycode: int, _state: Gdk.ModifierType) -> bool:
        if self._after_tex is None:
            return False
        if keyval == Gdk.KEY_Left:
            self._split = max(0.0, self._split - 0.02)
        elif keyval == Gdk.KEY_Right:
            self._split = min(1.0, self._split + 0.02)
        elif keyval == Gdk.KEY_Home:
            self._split = 0.0
        elif keyval == Gdk.KEY_End:
            self._split = 1.0
        elif keyval == Gdk.KEY_space:
            self._split = 0.0 if abs(self._split - 0.5) < 0.05 else 0.5
        else:
            return False
        self.queue_draw()
        return True

    def do_snapshot(self, snapshot: Gtk.Snapshot) -> None:
        width = self.get_width()
        height = self.get_height()
        if width <= 0 or height <= 0:
            return

        # 16 px checkerboard background for alpha transparency
        cr = snapshot.append_cairo(_rect(0, 0, width, height))
        r1, g1, b1, a1 = hex_to_rgba(self._palette["surface-container"])
        r2, g2, b2, a2 = hex_to_rgba(self._palette["surface-container-highest"])
        cr.set_source_rgba(r1, g1, b1, a1)
        cr.rectangle(0, 0, width, height)
        cr.fill()
        cr.set_source_rgba(r2, g2, b2, a2)
        tile = 16
        for y in range(0, height, tile):
            row_odd = (y // tile) % 2
            for x in range(row_odd * tile, width, tile * 2):
                cr.rectangle(x, y, tile, tile)
        cr.fill()

        dx, dy, dw, dh = self._draw_rect_for_widget(width, height)
        img_rect = _rect(dx, dy, dw, dh)

        if self._before_tex is not None and self._after_tex is None:
            snapshot.append_texture(self._before_tex, img_rect)
            return

        if self._before_tex is not None and self._after_tex is not None:
            split_x = max(0.0, min(float(width), self._split * width))

            # Left = Before
            snapshot.push_clip(_rect(0.0, 0.0, split_x, float(height)))
            snapshot.append_texture(self._before_tex, img_rect)
            snapshot.pop()

            # Right = After
            snapshot.push_clip(_rect(split_x, 0.0, float(width) - split_x, float(height)))
            snapshot.append_texture(self._after_tex, img_rect)
            snapshot.pop()

            # Divider line + 44px pill handle
            ov = snapshot.append_cairo(_rect(0, 0, width, height))
            pr, pg, pb, pa = hex_to_rgba(self._palette["primary"])
            opr, opg, opb, opa = hex_to_rgba(self._palette["on-primary"])

            ov.set_line_width(2.0)
            ov.set_source_rgba(opr, opg, opb, opa)
            ov.move_to(split_x, 0)
            ov.line_to(split_x, height)
            ov.stroke()

            cy = height / 2.0
            radius = 20.0
            ov.arc(split_x, cy, radius, 0, 6.2831853)
            ov.set_source_rgba(pr, pg, pb, pa)
            ov.fill_preserve()
            ov.set_line_width(2.0)
            ov.set_source_rgba(opr, opg, opb, opa)
            ov.stroke()

            # Crisp chevrons inside handle (< >)
            ov.set_line_width(2.0)
            ov.set_line_cap(cairo.LINE_CAP_ROUND)
            ov.set_line_join(cairo.LINE_JOIN_ROUND)
            ov.move_to(split_x - 4, cy - 5)
            ov.line_to(split_x - 9, cy)
            ov.line_to(split_x - 4, cy + 5)
            ov.move_to(split_x + 4, cy - 5)
            ov.line_to(split_x + 9, cy)
            ov.line_to(split_x + 4, cy + 5)
            ov.stroke()


class CompareView(Gtk.Overlay):
    """Compare view container with Before/After dimension overlay chips."""

    def __init__(self) -> None:
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_size_request(-1, 240)

        self._canvas = _SplitCanvas()
        self.set_child(self._canvas)

        self._before_chip = Gtk.Label(label="Before")
        self._before_chip.add_css_class("aurora-chip")
        self._before_chip.set_halign(Gtk.Align.START)
        self._before_chip.set_valign(Gtk.Align.START)
        self._before_chip.set_margin_start(12)
        self._before_chip.set_margin_top(12)
        self._before_chip.set_visible(False)
        self.add_overlay(self._before_chip)

        self._after_chip = Gtk.Label(label="After")
        self._after_chip.add_css_class("aurora-chip")
        self._after_chip.set_halign(Gtk.Align.END)
        self._after_chip.set_valign(Gtk.Align.START)
        self._after_chip.set_margin_end(12)
        self._after_chip.set_margin_top(12)
        self._after_chip.set_visible(False)
        self.add_overlay(self._after_chip)

    def set_palette(self, palette: dict[str, str]) -> None:
        self._canvas.set_palette(palette)

    def set_one_to_one(self, enabled: bool) -> None:
        self._canvas.set_one_to_one(enabled)

    def set_images(
        self,
        before_img: Image.Image | None,
        after_img: Image.Image | None,
        before_dims: tuple[int, int] | None = None,
        after_dims: tuple[int, int] | None = None,
    ) -> None:
        b_tex = _pil_to_texture(before_img) if before_img is not None else None
        a_tex = _pil_to_texture(after_img) if after_img is not None else None
        self._canvas.set_textures(b_tex, a_tex)

        if before_dims is not None and b_tex is not None:
            self._before_chip.set_text(f"Before {before_dims[0]}×{before_dims[1]}")
            self._before_chip.set_visible(True)
        else:
            self._before_chip.set_visible(False)

        if after_dims is not None and a_tex is not None:
            self._after_chip.set_text(f"After {after_dims[0]}×{after_dims[1]}")
            self._after_chip.set_visible(True)
        else:
            self._after_chip.set_visible(False)

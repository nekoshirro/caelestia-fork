"""Adw.Application managing dynamic Material You CSS, StyleManager, and CLI file open."""

from __future__ import annotations

import sys
from pathlib import Path
from typing import TYPE_CHECKING

import gi

gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("Gio", "2.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Adw, Gdk, Gio, Gtk

from aurora import APP_ID
from aurora.config import load_config, save_config
from aurora.theme import DEFAULT_SEED_HEX, build_palette, emit_css

if TYPE_CHECKING:
    from aurora.window import AuroraWindow


class AuroraApp(Adw.Application):
    """Main GTK4/libadwaita application for Aurora Upscale."""

    def __init__(self) -> None:
        super().__init__(
            application_id=APP_ID,
            flags=Gio.ApplicationFlags.HANDLES_OPEN,
        )
        self.config: dict = load_config()
        self._seed_hex: str = self.config.get("seed_hex", DEFAULT_SEED_HEX)
        self._provider = Gtk.CssProvider()
        self._window: AuroraWindow | None = None
        self._pending_file: Path | None = None

    def do_startup(self) -> None:
        Adw.Application.do_startup(self)
        display = Gdk.Display.get_default()
        if display is not None:
            Gtk.StyleContext.add_provider_for_display(
                display,
                self._provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
            )

        style_mgr = self.get_style_manager()
        style_mgr.connect("notify::dark", self._on_dark_changed)
        self.set_theme_mode(self.config.get("theme", "system"), persist=False)

        self._register_actions()

    def _register_actions(self) -> None:
        actions = [
            ("open", "<Control>o", lambda *_: self._window and self._window.open_file_dialog()),
            ("run", "<Control>r", lambda *_: self._window and self._window.trigger_primary_action()),
            ("save-as", "<Control>s", lambda *_: self._window and self._window.save_as_dialog()),
            ("cancel", "Escape", lambda *_: self._window and self._window.cancel_or_close()),
            ("shortcuts", "F1", lambda *_: self._window and self._window.show_shortcuts_dialog()),
            ("quit", "<Control>q", lambda *_: self.quit()),
        ]
        for name, accel, handler in actions:
            act = Gio.SimpleAction.new(name, None)
            act.connect("activate", handler)
            self.add_action(act)
            self.set_accels_for_action(f"app.{name}", [accel])

    def set_theme_mode(self, mode: str, persist: bool = True) -> None:
        if mode not in ("system", "light", "dark"):
            mode = "system"
        self.config["theme"] = mode
        if persist:
            try:
                save_config(self.config)
            except OSError:
                pass
        style_mgr = self.get_style_manager()
        if mode == "light":
            style_mgr.set_color_scheme(Adw.ColorScheme.FORCE_LIGHT)
        elif mode == "dark":
            style_mgr.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        else:
            style_mgr.set_color_scheme(Adw.ColorScheme.DEFAULT)
        self.apply_theme()

    def set_seed_hex(self, seed_hex: str) -> None:
        self._seed_hex = seed_hex
        self.apply_theme()

    def _on_dark_changed(self, *_args: object) -> None:
        self.apply_theme()

    def apply_theme(self) -> None:
        is_dark = self.get_style_manager().get_dark()
        palette = build_palette(self._seed_hex, is_dark)
        css = emit_css(palette)
        self._provider.load_from_string(css)
        if self._window is not None:
            self._window.apply_palette(palette)

    def _ensure_window(self) -> AuroraWindow:
        if self._window is None:
            from aurora.window import AuroraWindow

            self._window = AuroraWindow(self)
            self.apply_theme()
        return self._window

    def do_activate(self) -> None:
        win = self._ensure_window()
        win.present()
        if self._pending_file is not None:
            path = self._pending_file
            self._pending_file = None
            win.load_image_path(path)

    def do_open(self, files: list[Gio.File], _n_files: int, _hint: str) -> None:
        if files:
            p = files[0].get_path()
            if p:
                self._pending_file = Path(p)
        self.do_activate()


def main() -> int:
    app = AuroraApp()
    return app.run(sys.argv)

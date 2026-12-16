"""Main Aurora Upscale window, state machine, worker orchestration, and error dialogs."""

from __future__ import annotations

import threading
import time
from enum import Enum
from pathlib import Path
from typing import TYPE_CHECKING

import gi
import PIL
from PIL import Image

gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("Gio", "2.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk

from aurora import APP_NAME, APP_VERSION, BINARY_PATH
from aurora.config import save_config
from aurora.engine import MODELS, EngineError, Job, check_backend_ready, run_job
from aurora.gpu import GpuInfo, GpuMonitor, detect_gpus
from aurora.imaging import (
    SUPPORTED_EXTS,
    ImageInfo,
    check_output_guard,
    make_preview,
    probe_image,
    resolve_output_path,
    save_copy_atomic,
)
from aurora.theme import DEFAULT_SEED_HEX, extract_seed_from_image
from aurora.video import (
    SUPPORTED_VIDEO_EXTS,
    VIDEO_FPS_OPTIONS,
    VIDEO_RESOLUTIONS,
    VideoInfo,
    VideoJob,
    check_video_backend_ready,
    extract_video_poster,
    find_rife_binary,
    find_rife_model,
    is_supported_video,
    probe_video,
    resolve_video_output_path,
    run_video_job,
)
from aurora.widgets.compare import CompareView
from aurora.widgets.ring import GpuRing

if TYPE_CHECKING:
    from aurora.app import AuroraApp


class _State(Enum):
    EMPTY = "empty"
    READY = "ready"
    RUNNING = "running"
    DONE = "done"


def _fmt_bytes(size: int) -> str:
    if size < 1024 * 1024:
        return f"{size / 1024.0:.1f} KB"
    return f"{size / (1024.0 * 1024.0):.1f} MB"


def _pil_to_texture(img: Image.Image) -> Gdk.Texture:
    rgba = img.convert("RGBA")
    w, h = rgba.size
    return Gdk.MemoryTexture.new(w, h, Gdk.MemoryFormat.R8G8B8A8, GLib.Bytes.new(rgba.tobytes()), w * 4)


class AuroraWindow(Adw.ApplicationWindow):
    """Single-screen Material You + M3 Expressive window for Aurora Upscale."""

    def __init__(self, app: AuroraApp) -> None:
        super().__init__(application=app, title=APP_NAME)
        self._app = app
        self.add_css_class("aurora")
        self.set_default_size(1100, 760)
        self.set_size_request(640, 600)

        self._state = _State.EMPTY
        self._gpus: list[GpuInfo] = detect_gpus(force=False)
        self._image_info: ImageInfo | None = None
        self._video_info: VideoInfo | None = None
        self._before_preview: Image.Image | None = None
        self._after_preview: Image.Image | None = None
        self._last_output_path: Path | None = None
        self._has_result = False
        self._result_is_video = False

        self._cancel_event = threading.Event()
        self._run_start_time = 0.0
        self._last_progress_ui = 0.0
        self._seed_timer_id: int = 0

        self._setup_actions()
        self._build_ui()
        self._setup_dnd()
        self._restore_options_from_config()

        selected_gpu = self._selected_gpu()
        self._gpu_monitor = GpuMonitor(selected_gpu, self._ring.update_stats, use_idle_add=True)
        self._gpu_monitor.start()

        self.connect("close-request", self._on_close_request)
        self._pick_btn.grab_focus()
        GLib.idle_add(self._check_backend_on_startup)

    def _setup_actions(self) -> None:
        theme_act = Gio.SimpleAction.new_stateful(
            "theme",
            GLib.VariantType.new("s"),
            GLib.Variant.new_string(self._app.config.get("theme", "system")),
        )
        theme_act.connect("activate", self._on_theme_action)
        self.add_action(theme_act)
        self._theme_action = theme_act

        seed_act = Gio.SimpleAction.new_stateful(
            "seed-from-image",
            None,
            GLib.Variant.new_boolean(bool(self._app.config.get("seed_from_image", True))),
        )
        seed_act.connect("change-state", self._on_seed_toggle_action)
        self.add_action(seed_act)

        for name, cb in [
            ("choose-output", lambda *_: self._choose_output_dir()),
            ("redetect-gpu", lambda *_: self._redetect_gpus()),
            ("copy-setup", lambda *_: self._copy_setup_command()),
            ("about", lambda *_: self._show_about_dialog()),
        ]:
            act = Gio.SimpleAction.new(name, None)
            act.connect("activate", cb)
            self.add_action(act)

    def _build_ui(self) -> None:
        self._toast_overlay = Adw.ToastOverlay()
        self.set_content(self._toast_overlay)

        toolbar_view = Adw.ToolbarView()
        self._toast_overlay.set_child(toolbar_view)

        # HeaderBar
        header = Adw.HeaderBar()
        toolbar_view.add_top_bar(header)

        menu_btn = Gtk.MenuButton()
        menu_btn.set_icon_name("open-menu-symbolic")
        menu_btn.set_tooltip_text("Main menu")
        menu_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Main menu"])
        menu_btn.set_menu_model(self._build_menu_model())
        header.pack_start(menu_btn)

        self._window_title = Adw.WindowTitle(title=APP_NAME, subtitle="")
        header.set_title_widget(self._window_title)

        self._theme_quick_btn = Gtk.Button.new_from_icon_name("weather-clear-night-symbolic")
        self._theme_quick_btn.set_tooltip_text("Toggle light/dark mode")
        self._theme_quick_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Toggle light or dark mode"])
        self._theme_quick_btn.connect("clicked", self._on_quick_theme_toggle)
        header.pack_end(self._theme_quick_btn)

        # Full-viewport body (no outer scroll)
        self._main_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
        self._main_row.set_margin_top(16)
        self._main_row.set_margin_bottom(16)
        self._main_row.set_margin_start(16)
        self._main_row.set_margin_end(16)
        self._main_row.set_hexpand(True)
        self._main_row.set_vexpand(True)
        toolbar_view.set_content(self._main_row)

        self._left_stack = Gtk.Stack()
        self._left_stack.set_hexpand(True)
        self._left_stack.set_vexpand(True)
        self._left_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._main_row.append(self._left_stack)

        self._left_stack.add_named(self._build_empty_page(), "empty")
        self._left_stack.add_named(self._build_preview_page(), "preview")
        self._left_stack.add_named(self._build_result_page(), "result")
        self._left_stack.set_visible_child_name("empty")

        self._options_card = self._build_options_card()
        options_scroll = Gtk.ScrolledWindow()
        options_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        options_scroll.set_propagate_natural_height(True)
        options_scroll.set_propagate_natural_width(True)
        options_scroll.set_vexpand(True)
        options_scroll.set_child(self._options_card)
        self._options_scroll = options_scroll
        self._main_row.append(options_scroll)

        # Responsive breakpoint < 900 px
        bp = Adw.Breakpoint.new(Adw.BreakpointCondition.parse("max-width: 900sp"))
        bp.connect("apply", lambda *_: self._apply_narrow_layout(True))
        bp.connect("unapply", lambda *_: self._apply_narrow_layout(False))
        self.add_breakpoint(bp)

    def _build_menu_model(self) -> Gio.Menu:
        menu = Gio.Menu()

        theme_sub = Gio.Menu()
        theme_sub.append("Follow system", "win.theme::system")
        theme_sub.append("Light mode", "win.theme::light")
        theme_sub.append("Dark mode", "win.theme::dark")
        menu.append_submenu("Theme", theme_sub)

        prefs = Gio.Menu()
        prefs.append("Colors from image", "win.seed-from-image")
        prefs.append("Choose output folder…", "win.choose-output")
        prefs.append("Re-detect GPUs", "win.redetect-gpu")
        prefs.append("Copy setup command", "win.copy-setup")
        menu.append_section(None, prefs)

        about_sec = Gio.Menu()
        about_sec.append("Keyboard shortcuts", "app.shortcuts")
        about_sec.append("About Aurora Upscale", "win.about")
        menu.append_section(None, about_sec)
        return menu

    def _build_empty_page(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        box.add_css_class("aurora-dropzone")
        box.set_valign(Gtk.Align.FILL)
        box.set_vexpand(True)
        self._dropzone_box = box

        inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        inner.set_valign(Gtk.Align.CENTER)
        inner.set_halign(Gtk.Align.CENTER)
        inner.set_vexpand(True)
        box.append(inner)

        icon = Gtk.Image.new_from_icon_name("image-x-generic-symbolic")
        icon.set_pixel_size(96)
        icon.add_css_class("aurora-secondary")
        inner.append(icon)

        title = Gtk.Label(label="Upscale images & videos with AI")
        title.add_css_class("hero-title")
        title.set_wrap(True)
        title.set_justify(Gtk.Justification.CENTER)
        inner.append(title)

        sub = Gtk.Label(label="Drag and drop an image or video (PNG, JPG, WebP, MP4, MKV, WebM, MOV) here.")
        sub.add_css_class("aurora-secondary")
        sub.set_wrap(True)
        sub.set_justify(Gtk.Justification.CENTER)
        inner.append(sub)

        btn = Gtk.Button(label="Choose file")
        btn.add_css_class("aurora-tonal")
        btn.set_halign(Gtk.Align.CENTER)
        btn.set_margin_top(8)
        btn.set_tooltip_text("Open file chooser dialog (Ctrl+O)")
        btn.update_property([Gtk.AccessibleProperty.LABEL], ["Choose an image or video to upscale"])
        btn.connect("clicked", lambda *_: self.open_file_dialog())
        inner.append(btn)
        self._pick_btn = btn
        return box

    def _build_preview_page(self) -> Gtk.Widget:
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        card.add_css_class("aurora-card")
        card.set_vexpand(True)

        self._preview_pic = Gtk.Picture()
        self._preview_pic.set_content_fit(Gtk.ContentFit.CONTAIN)
        self._preview_pic.set_hexpand(True)
        self._preview_pic.set_vexpand(True)
        self._preview_pic.set_size_request(-1, 260)
        self._preview_pic.update_property([Gtk.AccessibleProperty.LABEL], ["Input image preview"])
        card.append(self._preview_pic)

        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        card.append(footer)

        self._input_meta_label = Gtk.Label(label="")
        self._input_meta_label.add_css_class("aurora-secondary")
        self._input_meta_label.add_css_class("aurora-num")
        self._input_meta_label.set_halign(Gtk.Align.START)
        self._input_meta_label.set_hexpand(True)
        self._input_meta_label.set_ellipsize(3)  # PANGO_ELLIPSIZE_END
        footer.append(self._input_meta_label)

        change_btn = Gtk.Button(label="Change image")
        change_btn.add_css_class("aurora-outlined")
        change_btn.set_tooltip_text("Choose another image (Ctrl+O)")
        change_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Change input image"])
        change_btn.connect("clicked", lambda *_: self.open_file_dialog())
        footer.append(change_btn)
        self._change_btn = change_btn

        clear_btn = Gtk.Button.new_from_icon_name("user-trash-symbolic")
        clear_btn.add_css_class("aurora-outlined")
        clear_btn.set_tooltip_text("Remove image from preview")
        clear_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Remove image from canvas"])
        clear_btn.connect("clicked", lambda *_: self._clear_image())
        footer.append(clear_btn)
        self._clear_btn = clear_btn
        return card

    def _build_options_card(self) -> Gtk.Widget:
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        card.add_css_class("aurora-card")
        card.set_size_request(336, -1)
        card.set_valign(Gtk.Align.FILL)
        card.set_vexpand(True)

        title = Gtk.Label(label="Options")
        title.add_css_class("card-title")
        title.set_halign(Gtk.Align.START)
        card.append(title)

        # Media Mode ToggleGroup (Image / Video)
        self._mode_group = Adw.ToggleGroup()
        self._mode_group.add_css_class("aurora-segmented")
        self._mode_group.update_property([Gtk.AccessibleProperty.LABEL], ["Select media mode"])
        for name, label, tip in [
            ("image", "Image", "Upscale static images 2×/4×/8×"),
            ("video", "Video", "Upscale resolution (720p–2160p) & interpolate FPS (RIFE AI)"),
        ]:
            t = Adw.Toggle()
            t.set_name(name)
            t.set_label(label)
            t.set_tooltip(tip)
            self._mode_group.add(t)
        self._mode_group.connect("notify::active-name", self._on_media_mode_changed)
        card.append(self._mode_group)

        # Model ToggleGroup
        card.append(self._section_lbl("Model"))
        self._model_group = Adw.ToggleGroup()
        self._model_group.add_css_class("aurora-segmented")
        self._model_group.update_property([Gtk.AccessibleProperty.LABEL], ["Select AI model"])
        for name, label, tip in [
            ("anime", "Anime", "Optimized for illustrations, anime, and clean line art"),
            ("photo", "Photo", "Optimized for real photographs and natural textures"),
        ]:
            t = Adw.Toggle()
            t.set_name(name)
            t.set_label(label)
            t.set_tooltip(tip)
            self._model_group.add(t)
        self._model_group.connect("notify::active-name", self._on_option_changed)
        card.append(self._model_group)

        # Image-only: Scale ToggleGroup
        self._image_opts_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self._image_opts_box.append(self._section_lbl("Scale"))
        self._scale_group = Adw.ToggleGroup()
        self._scale_group.add_css_class("aurora-segmented")
        self._scale_group.update_property([Gtk.AccessibleProperty.LABEL], ["Select upscale factor"])
        for name, label, tip in [
            ("2", "2×", "Upscale 2×"),
            ("4", "4×", "Upscale 4× (recommended)"),
            ("8", "8×", "Upscale 8× (two-pass)"),
        ]:
            t = Adw.Toggle()
            t.set_name(name)
            t.set_label(label)
            t.set_tooltip(tip)
            self._scale_group.add(t)
        self._scale_group.connect("notify::active-name", self._on_option_changed)
        self._image_opts_box.append(self._scale_group)
        card.append(self._image_opts_box)

        # Video-only: Resolution (720p-2160p) + Frame Rate (RIFE 60/120/165)
        self._video_opts_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self._video_opts_box.set_visible(False)

        self._video_opts_box.append(self._section_lbl("Target Resolution"))
        res_labels = Gtk.StringList.new(
            ["Original", "720p (HD)", "1080p (Full HD)", "1440p (2K QHD)", "2160p (4K UHD)"]
        )
        self._res_dropdown = Gtk.DropDown(model=res_labels)
        self._res_dropdown.add_css_class("aurora-dropdown")
        self._res_dropdown.set_tooltip_text("Select output video resolution (720p to 2160p)")
        self._res_dropdown.update_property([Gtk.AccessibleProperty.LABEL], ["Select target video resolution"])
        self._res_dropdown.connect("notify::selected", self._on_option_changed)
        self._video_opts_box.append(self._res_dropdown)

        self._video_opts_box.append(self._section_lbl("Frame Rate (RIFE AI)"))
        self._fps_group = Adw.ToggleGroup()
        self._fps_group.add_css_class("aurora-segmented")
        self._fps_group.update_property([Gtk.AccessibleProperty.LABEL], ["Select target video frame rate"])
        for name, label, tip in [
            ("0", "Orig", "Keep original frame rate"),
            ("60", "60", "Interpolate to 60 fps with RIFE AI"),
            ("120", "120", "Interpolate to 120 fps with RIFE AI"),
            ("165", "165", "Interpolate to 165 fps with RIFE AI"),
        ]:
            t = Adw.Toggle()
            t.set_name(name)
            t.set_label(label)
            t.set_tooltip(tip)
            self._fps_group.add(t)
        self._fps_group.connect("notify::active-name", self._on_option_changed)
        self._video_opts_box.append(self._fps_group)
        card.append(self._video_opts_box)

        # GPU ToggleGroup
        card.append(self._section_lbl("GPU"))
        self._gpu_group = Adw.ToggleGroup()
        self._gpu_group.add_css_class("aurora-segmented")
        self._gpu_group.update_property([Gtk.AccessibleProperty.LABEL], ["Select GPU device"])
        self._populate_gpu_toggles()
        self._gpu_group.connect("notify::active-name", self._on_gpu_changed)
        card.append(self._gpu_group)

        # iGPU warning badge
        self._igpu_badge = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        self._igpu_badge.add_css_class("badge-warn")
        self._igpu_badge.set_halign(Gtk.Align.START)
        warn_icon = Gtk.Image.new_from_icon_name("dialog-warning-symbolic")
        warn_lbl = Gtk.Label(label="iGPU is ~18× slower than NVIDIA")
        self._igpu_badge.append(warn_icon)
        self._igpu_badge.append(warn_lbl)
        self._igpu_badge.set_visible(False)
        card.append(self._igpu_badge)

        sep1 = Gtk.Separator()
        sep1.add_css_class("aurora-sep")
        card.append(sep1)

        self._ring = GpuRing()
        card.append(self._ring)

        spacer = Gtk.Box()
        spacer.set_vexpand(True)
        card.append(spacer)

        sep2 = Gtk.Separator()
        sep2.add_css_class("aurora-sep")
        card.append(sep2)

        self._primary_btn = Gtk.Button(label="Upscale 4×")
        self._primary_btn.add_css_class("aurora-primary")
        self._primary_btn.set_tooltip_text("Start upscaling (Ctrl+R)")
        self._primary_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Start upscaling"])
        self._primary_btn.set_sensitive(False)
        self._primary_btn.connect("clicked", lambda *_: self.trigger_primary_action())
        card.append(self._primary_btn)

        # Progress container
        self._progress_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self._progress_box.set_visible(False)
        card.append(self._progress_box)

        bar_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self._progress_box.append(bar_row)

        self._spinner = Gtk.Spinner()
        self._spinner.set_visible(False)
        bar_row.append(self._spinner)

        self._progress_bar = Gtk.ProgressBar()
        self._progress_bar.add_css_class("aurora-progress")
        self._progress_bar.set_hexpand(True)
        self._progress_bar.set_valign(Gtk.Align.CENTER)
        bar_row.append(self._progress_bar)

        self._status_label = Gtk.Label(label="")
        self._status_label.add_css_class("aurora-caption")
        self._status_label.add_css_class("aurora-num")
        self._status_label.set_halign(Gtk.Align.START)
        self._status_label.update_property([Gtk.AccessibleProperty.LABEL], ["Upscale progress status"])
        self._progress_box.append(self._status_label)

        return card

    def _build_result_page(self) -> Gtk.Widget:
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        card.add_css_class("aurora-card")
        card.set_hexpand(True)
        card.set_vexpand(True)

        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        card.append(top)

        lbl = Gtk.Label(label="Result")
        lbl.add_css_class("headline-title")
        lbl.set_halign(Gtk.Align.START)
        top.append(lbl)

        self._prev_badge = Gtk.Label(label="Previous result")
        self._prev_badge.add_css_class("aurora-chip-prev")
        self._prev_badge.set_visible(False)
        top.append(self._prev_badge)

        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        top.append(spacer)

        self._one_to_one_btn = Gtk.ToggleButton(label="1:1")
        self._one_to_one_btn.add_css_class("aurora-outlined")
        self._one_to_one_btn.set_tooltip_text("View at 1:1 pixel zoom (drag to pan)")
        self._one_to_one_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Toggle 1:1 pixel zoom"])
        self._one_to_one_btn.connect(
            "toggled", lambda btn: self._compare.set_one_to_one(btn.get_active())
        )
        top.append(self._one_to_one_btn)

        res_change_btn = Gtk.Button(label="Change image")
        res_change_btn.add_css_class("aurora-outlined")
        res_change_btn.set_tooltip_text("Choose another image (Ctrl+O)")
        res_change_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Change input image"])
        res_change_btn.connect("clicked", lambda *_: self.open_file_dialog())
        top.append(res_change_btn)
        self._res_change_btn = res_change_btn

        res_clear_btn = Gtk.Button.new_from_icon_name("user-trash-symbolic")
        res_clear_btn.add_css_class("aurora-outlined")
        res_clear_btn.set_tooltip_text("Remove image from canvas")
        res_clear_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Remove image from canvas"])
        res_clear_btn.connect("clicked", lambda *_: self._clear_image())
        top.append(res_clear_btn)
        self._res_clear_btn = res_clear_btn

        self._compare = CompareView()
        card.append(self._compare)

        bottom = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        card.append(bottom)

        self._result_meta_label = Gtk.Label(label="")
        self._result_meta_label.add_css_class("aurora-secondary")
        self._result_meta_label.add_css_class("aurora-num")
        self._result_meta_label.set_halign(Gtk.Align.START)
        self._result_meta_label.set_hexpand(True)
        self._result_meta_label.set_ellipsize(3)
        bottom.append(self._result_meta_label)

        save_as_btn = Gtk.Button(label="Save As…")
        save_as_btn.add_css_class("aurora-outlined")
        save_as_btn.set_tooltip_text("Save a copy to another location (Ctrl+S)")
        save_as_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Save result as a new file"])
        save_as_btn.connect("clicked", lambda *_: self.save_as_dialog())
        bottom.append(save_as_btn)
        self._save_as_btn = save_as_btn

        play_btn = Gtk.Button(label="Play video")
        play_btn.add_css_class("aurora-outlined")
        play_btn.set_tooltip_text("Open output video in default player")
        play_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Play output video"])
        play_btn.connect("clicked", lambda *_: self._play_output_video())
        play_btn.set_visible(False)
        bottom.append(play_btn)
        self._play_video_btn = play_btn

        open_dir_btn = Gtk.Button(label="Open folder")
        open_dir_btn.add_css_class("aurora-tonal")
        open_dir_btn.set_tooltip_text("Open output folder")
        open_dir_btn.update_property([Gtk.AccessibleProperty.LABEL], ["Open output folder"])
        open_dir_btn.connect("clicked", lambda *_: self._open_output_folder())
        bottom.append(open_dir_btn)

        return card

    def _section_lbl(self, text: str) -> Gtk.Label:
        lbl = Gtk.Label(label=text)
        lbl.add_css_class("section-label")
        lbl.set_halign(Gtk.Align.START)
        return lbl

    def _populate_gpu_toggles(self) -> None:
        self._gpu_group.remove_all()
        for gpu in self._gpus:
            t = Adw.Toggle()
            t.set_name(str(gpu.index))
            t.set_label(gpu.short_name)
            t.set_tooltip(gpu.name)
            self._gpu_group.add(t)

    def _setup_dnd(self) -> None:
        drop = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        drop.connect("enter", lambda *_: self._set_drop_highlight(True))
        drop.connect("leave", lambda *_: self._set_drop_highlight(False))
        drop.connect("drop", self._on_drop)
        self.add_controller(drop)

    def _set_drop_highlight(self, active: bool) -> Gdk.DragAction:
        if active and self._state != _State.RUNNING:
            self._dropzone_box.add_css_class("drop-active")
            return Gdk.DragAction.COPY
        self._dropzone_box.remove_css_class("drop-active")
        return Gdk.DragAction.COPY

    def _on_drop(self, _target: Gtk.DropTarget, value: object, _x: float, _y: float) -> bool:
        self._set_drop_highlight(False)
        if self._state == _State.RUNNING:
            self._show_toast("Wait for the current upscale to finish before changing the image.")
            return False
        if isinstance(value, Gdk.FileList):
            files = value.get_files()
            if files:
                path_str = files[0].get_path()
                if path_str:
                    self.load_image_path(Path(path_str))
                    return True
        return False

    def _apply_narrow_layout(self, narrow: bool) -> None:
        if narrow:
            self._main_row.set_orientation(Gtk.Orientation.VERTICAL)
            self._options_card.set_size_request(-1, -1)
            self._options_scroll.set_vexpand(False)
            self._compare.set_size_request(-1, 240)
        else:
            self._main_row.set_orientation(Gtk.Orientation.HORIZONTAL)
            self._options_card.set_size_request(336, -1)
            self._options_scroll.set_vexpand(True)
            self._compare.set_size_request(-1, 240)

    def apply_palette(self, palette: dict[str, str]) -> None:
        self._ring.set_palette(palette)
        self._compare.set_palette(palette)

    def _restore_options_from_config(self) -> None:
        cfg = self._app.config
        self._mode_group.set_active_name(cfg.get("media_mode", "image"))
        self._model_group.set_active_name(cfg.get("model", "anime"))
        self._scale_group.set_active_name(str(cfg.get("scale", 4)))
        res_val = int(cfg.get("video_resolution", 1080))
        res_idx = VIDEO_RESOLUTIONS.index(res_val) if res_val in VIDEO_RESOLUTIONS else 2
        self._res_dropdown.set_selected(res_idx)
        self._fps_group.set_active_name(str(cfg.get("video_fps", 60)))
        gpu_str = str(cfg.get("gpu", 1))
        valid_ids = {str(g.index) for g in self._gpus}
        self._gpu_group.set_active_name(gpu_str if gpu_str in valid_ids else str(self._gpus[-1].index))
        self._sync_media_mode_visibility()
        self._update_primary_button_label()
        self._update_igpu_badge()

    def _selected_media_mode(self) -> str:
        name = self._mode_group.get_active_name()
        return name if name in ("image", "video") else "image"

    def _selected_video_resolution(self) -> int:
        idx = int(self._res_dropdown.get_selected())
        if 0 <= idx < len(VIDEO_RESOLUTIONS):
            return VIDEO_RESOLUTIONS[idx]
        return 1080

    def _selected_video_fps(self) -> int:
        name = self._fps_group.get_active_name()
        try:
            val = int(name) if name is not None else 60
        except ValueError:
            val = 60
        return val if val in VIDEO_FPS_OPTIONS else 60

    def _sync_media_mode_visibility(self) -> None:
        is_video = self._selected_media_mode() == "video"
        self._image_opts_box.set_visible(not is_video)
        self._video_opts_box.set_visible(is_video)

    def _on_media_mode_changed(self, *_args: object) -> None:
        self._sync_media_mode_visibility()
        self._on_option_changed()

    def _selected_gpu(self) -> GpuInfo:
        active_name = self._gpu_group.get_active_name()
        try:
            idx = int(active_name) if active_name is not None else 1
        except ValueError:
            idx = 1
        for g in self._gpus:
            if g.index == idx:
                return g
        return self._gpus[-1]

    def _selected_scale(self) -> int:
        name = self._scale_group.get_active_name()
        return int(name) if name in ("2", "4", "8") else 4

    def _selected_model_key(self) -> str:
        name = self._model_group.get_active_name()
        return name if name in MODELS else "anime"

    def _persist_options(self) -> None:
        self._app.config["media_mode"] = self._selected_media_mode()
        self._app.config["model"] = self._selected_model_key()
        self._app.config["scale"] = self._selected_scale()
        self._app.config["video_resolution"] = self._selected_video_resolution()
        self._app.config["video_fps"] = self._selected_video_fps()
        self._app.config["gpu"] = self._selected_gpu().index
        try:
            save_config(self._app.config)
        except OSError:
            pass

    def _on_option_changed(self, *_args: object) -> None:
        self._persist_options()
        self._update_primary_button_label()
        if self._state == _State.DONE:
            self._state = _State.READY
            self._prev_badge.set_visible(True)

    def _on_gpu_changed(self, *_args: object) -> None:
        self._persist_options()
        self._update_igpu_badge()
        if hasattr(self, "_gpu_monitor"):
            self._gpu_monitor.set_gpu(self._selected_gpu())
        if self._state == _State.DONE:
            self._state = _State.READY
            self._prev_badge.set_visible(True)

    def _update_igpu_badge(self) -> None:
        self._igpu_badge.set_visible(self._selected_gpu().is_igpu)

    def _update_primary_button_label(self) -> None:
        if self._state == _State.RUNNING:
            self._primary_btn.set_label("Cancel")
            self._primary_btn.remove_css_class("aurora-primary")
            self._primary_btn.add_css_class("aurora-destructive")
            self._primary_btn.set_sensitive(True)
        else:
            if self._selected_media_mode() == "video":
                res = self._selected_video_resolution()
                fps = self._selected_video_fps()
                parts = [f"{res}p" if res > 0 else "Orig", f"{fps}fps" if fps > 0 else "Orig"]
                self._primary_btn.set_label(f"Process Video ({' · '.join(parts)})")
                has_media = self._video_info is not None
            else:
                self._primary_btn.set_label(f"Upscale {self._selected_scale()}×")
                has_media = self._image_info is not None
            self._primary_btn.remove_css_class("aurora-destructive")
            self._primary_btn.add_css_class("aurora-primary")
            self._primary_btn.set_sensitive(self._state in (_State.READY, _State.DONE) and has_media)

    def _set_controls_enabled(self, enabled: bool) -> None:
        for w in (
            self._mode_group,
            self._model_group,
            self._scale_group,
            self._res_dropdown,
            self._fps_group,
            self._gpu_group,
            self._change_btn,
            self._clear_btn,
            self._res_change_btn,
            self._res_clear_btn,
        ):
            w.set_sensitive(enabled)

    def _show_toast(self, message: str) -> None:
        self._toast_overlay.add_toast(Adw.Toast.new(message))

    def open_file_dialog(self) -> None:
        if self._state == _State.RUNNING:
            return
        dialog = Gtk.FileDialog()
        dialog.set_title("Choose image or video")

        flt_all = Gtk.FileFilter()
        flt_all.set_name("Images & Videos")
        for ext in sorted(SUPPORTED_EXTS | SUPPORTED_VIDEO_EXTS):
            flt_all.add_suffix(ext.lstrip("."))

        flt_img = Gtk.FileFilter()
        flt_img.set_name("Images (PNG, JPG, WebP, BMP)")
        for ext in sorted(SUPPORTED_EXTS):
            flt_img.add_suffix(ext.lstrip("."))

        flt_vid = Gtk.FileFilter()
        flt_vid.set_name("Videos (MP4, MKV, WebM, MOV, AVI)")
        for ext in sorted(SUPPORTED_VIDEO_EXTS):
            flt_vid.add_suffix(ext.lstrip("."))

        filters = Gio.ListStore.new(Gtk.FileFilter)
        filters.append(flt_all)
        filters.append(flt_img)
        filters.append(flt_vid)
        dialog.set_filters(filters)

        last_dir = Path(self._app.config.get("last_dir", "~/Pictures")).expanduser()
        if last_dir.is_dir():
            dialog.set_initial_folder(Gio.File.new_for_path(str(last_dir)))

        dialog.open(self, None, self._on_file_dialog_done)

    def _on_file_dialog_done(self, dialog: Gtk.FileDialog, res: Gio.AsyncResult) -> None:
        try:
            gfile = dialog.open_finish(res)
        except GLib.Error:
            return
        if gfile is not None and gfile.get_path():
            self.load_media_path(Path(gfile.get_path()))

    def load_image_path(self, path: Path) -> None:
        self.load_media_path(path)

    def load_media_path(self, path: Path) -> None:
        if self._state == _State.RUNNING:
            return
        if is_supported_video(path):
            try:
                vinfo = probe_video(path)
                poster = extract_video_poster(path)
            except ValueError as exc:
                self._show_toast(str(exc))
                return
            except Exception as exc:
                self._show_toast(f"Failed to open video: {exc}")
                return

            self._video_info = vinfo
            self._image_info = None
            self._before_preview = poster
            self._preview_pic.set_paintable(_pil_to_texture(poster))
            self._input_meta_label.set_text(
                f"{vinfo.path.name} · {vinfo.width}×{vinfo.height} · {vinfo.fps:.0f} fps · {vinfo.duration:.1f}s · {_fmt_bytes(vinfo.file_size)}"
            )
            self._window_title.set_subtitle(vinfo.path.name)
            self._mode_group.set_active_name("video")
            self._left_stack.set_visible_child_name("preview")

            self._app.config["last_dir"] = str(vinfo.path.parent)
            try:
                save_config(self._app.config)
            except OSError:
                pass

            self._state = _State.READY
            if self._has_result:
                self._prev_badge.set_visible(True)
            self._update_primary_button_label()
            self._schedule_seed_extraction()
            return

        try:
            info = probe_image(path)
            preview = make_preview(path)
        except ValueError as exc:
            self._show_toast(str(exc))
            return
        except Exception as exc:
            self._show_toast(f"Failed to open image: {exc}")
            return

        self._image_info = info
        self._video_info = None
        self._before_preview = preview
        self._preview_pic.set_paintable(_pil_to_texture(preview))
        self._input_meta_label.set_text(
            f"{info.path.name} · {info.width}×{info.height} · {_fmt_bytes(info.file_size)}"
        )
        self._window_title.set_subtitle(info.path.name)
        self._mode_group.set_active_name("image")
        self._left_stack.set_visible_child_name("preview")

        self._app.config["last_dir"] = str(info.path.parent)
        try:
            save_config(self._app.config)
        except OSError:
            pass

        self._state = _State.READY
        if self._has_result:
            self._prev_badge.set_visible(True)
        self._update_primary_button_label()
        self._schedule_seed_extraction()

    def _clear_image(self) -> None:
        if self._state == _State.RUNNING:
            return
        self._image_info = None
        self._video_info = None
        self._before_preview = None
        self._preview_pic.set_paintable(None)
        self._window_title.set_subtitle("")
        self._left_stack.set_visible_child_name("empty")
        self._state = _State.EMPTY
        self._update_primary_button_label()

    def _schedule_seed_extraction(self) -> None:
        if self._seed_timer_id:
            GLib.source_remove(self._seed_timer_id)
            self._seed_timer_id = 0
        if not self._app.config.get("seed_from_image", True):
            self._app.set_seed_hex(self._app.config.get("seed_hex", DEFAULT_SEED_HEX))
            return
        if self._before_preview is None or self._state == _State.RUNNING:
            return
        self._seed_timer_id = GLib.timeout_add(150, self._apply_image_seed)

    def _apply_image_seed(self) -> bool:
        self._seed_timer_id = 0
        if self._state == _State.RUNNING or self._before_preview is None:
            return False
        if self._app.config.get("seed_from_image", True):
            seed = extract_seed_from_image(self._before_preview)
            self._app.set_seed_hex(seed)
        return False

    def trigger_primary_action(self) -> None:
        if self._state == _State.RUNNING:
            self._cancel_event.set()
            self._status_label.set_text("Cancelling…")
            return
        if self._state in (_State.READY, _State.DONE):
            self._start_upscale()

    def cancel_or_close(self) -> None:
        if self._state == _State.RUNNING:
            self._cancel_event.set()
            self._status_label.set_text("Cancelling…")

    def _start_upscale(self) -> None:
        if self._selected_media_mode() == "video":
            self._start_video_upscale()
            return
        if self._image_info is None:
            return
        ready, detail = check_backend_ready()
        if not ready:
            self._show_missing_binary_dialog(detail)
            return

        scale = self._selected_scale()
        allowed, out_pixels, est_mb = check_output_guard(
            self._image_info.width, self._image_info.height, scale
        )
        if not allowed:
            self._show_guard_dialog(out_pixels, est_mb, scale)
            return

        out_dir = Path(self._app.config.get("output_dir", "~/Pictures/Upscale")).expanduser()
        out_path = resolve_output_path(self._image_info.path, out_dir, scale)
        model_id = MODELS[self._selected_model_key()]
        gpu = self._selected_gpu()
        tile = int(self._app.config.get("tile", 0))

        job = Job(
            src=self._image_info.path,
            out=out_path,
            model=model_id,
            scale=scale,
            gpu=gpu.index,
            tile=tile,
        )

        self._cancel_event.clear()
        self._state = _State.RUNNING
        self._run_start_time = time.monotonic()
        self._last_progress_ui = 0.0
        self._set_controls_enabled(False)
        self._update_primary_button_label()

        self._progress_box.set_visible(True)
        self._spinner.set_visible(True)
        self._spinner.start()
        self._progress_bar.set_fraction(0.0)
        self._status_label.set_text("Starting…")

        worker = threading.Thread(
            target=self._worker_run,
            args=(job, gpu.short_name, self._image_info),
            name="aurora-upscale-worker",
            daemon=True,
        )
        worker.start()

    def _start_video_upscale(self) -> None:
        if self._video_info is None:
            return
        target_height = self._selected_video_resolution()
        target_fps = self._selected_video_fps()
        need_upscale = target_height > self._video_info.height
        need_rife = target_fps > 0 and target_fps > (self._video_info.fps + 0.5)
        ready, detail = check_video_backend_ready(need_upscale=need_upscale, need_rife=need_rife)
        if not ready:
            self._show_missing_binary_dialog(detail)
            return

        out_dir = Path(self._app.config.get("video_output_dir", "~/Videos/Upscale")).expanduser()
        out_path = resolve_video_output_path(self._video_info.path, out_dir, target_height, target_fps)
        model_id = MODELS[self._selected_model_key()]
        gpu = self._selected_gpu()
        tile = int(self._app.config.get("tile", 0))

        vjob = VideoJob(
            src=self._video_info.path,
            out=out_path,
            model=model_id,
            target_height=target_height,
            target_fps=target_fps,
            gpu=gpu.index,
            tile=tile,
        )

        self._cancel_event.clear()
        self._state = _State.RUNNING
        self._run_start_time = time.monotonic()
        self._last_progress_ui = 0.0
        self._set_controls_enabled(False)
        self._update_primary_button_label()

        self._progress_box.set_visible(True)
        self._spinner.set_visible(True)
        self._spinner.start()
        self._progress_bar.set_fraction(0.0)
        self._status_label.set_text("Starting video AI…")

        worker = threading.Thread(
            target=self._video_worker_run,
            args=(vjob, gpu.short_name, self._video_info),
            name="aurora-video-worker",
            daemon=True,
        )
        worker.start()

    def _video_worker_run(self, job: VideoJob, gpu_short: str, src_info: VideoInfo) -> None:
        try:
            def on_prog(frac: float, label: str) -> None:
                GLib.idle_add(self._on_worker_progress, frac, label)

            run_video_job(job, on_prog, self._cancel_event.is_set)
            out_info = probe_video(job.out)
            after_preview = extract_video_poster(job.out)
            elapsed = time.monotonic() - self._run_start_time
            GLib.idle_add(
                self._on_video_worker_done,
                job,
                after_preview,
                (src_info.width, src_info.height),
                out_info,
                elapsed,
                gpu_short,
            )
        except EngineError as exc:
            GLib.idle_add(self._on_worker_error, exc)
        except Exception as exc:
            GLib.idle_add(self._on_worker_error, EngineError(str(exc), code="failed"))

    def _on_video_worker_done(
        self,
        job: VideoJob,
        after_preview: Image.Image,
        before_dims: tuple[int, int],
        out_info: VideoInfo,
        elapsed: float,
        gpu_short: str,
    ) -> bool:
        self._state = _State.DONE
        self._finish_running_ui()

        self._after_preview = after_preview
        self._last_output_path = job.out
        self._has_result = True
        self._result_is_video = True
        self._prev_badge.set_visible(False)
        self._one_to_one_btn.set_active(False)
        self._play_video_btn.set_visible(True)

        after_dims = (out_info.width, out_info.height)
        self._compare.set_images(self._before_preview, after_preview, before_dims, after_dims)
        self._result_meta_label.set_text(
            f"{out_info.width}×{out_info.height} · {out_info.fps:.0f} fps · {_fmt_bytes(out_info.file_size)} · {elapsed:.1f} s · {gpu_short}"
        )
        self._left_stack.set_visible_child_name("result")
        self._show_toast(f"Saved video to {job.out.parent}")
        return False

    def _worker_run(self, job: Job, gpu_short: str, src_info: ImageInfo) -> None:
        try:
            def on_prog(frac: float, label: str) -> None:
                GLib.idle_add(self._on_worker_progress, frac, label)

            run_job(job, on_prog, self._cancel_event.is_set)
            after_preview = make_preview(job.out)
            out_size = job.out.stat().st_size
            elapsed = time.monotonic() - self._run_start_time
            GLib.idle_add(
                self._on_worker_done,
                job,
                after_preview,
                (src_info.width * job.scale, src_info.height * job.scale),
                out_size,
                elapsed,
                gpu_short,
            )
        except EngineError as exc:
            GLib.idle_add(self._on_worker_error, exc)
        except Exception as exc:
            GLib.idle_add(self._on_worker_error, EngineError(str(exc), code="failed"))

    def _on_worker_progress(self, frac: float, label: str) -> bool:
        if self._state != _State.RUNNING:
            return False
        now = time.monotonic()
        if frac < 1.0 and (now - self._last_progress_ui) < 0.25 and frac > 0.0:
            return False
        self._last_progress_ui = now

        if frac > 0.0:
            self._spinner.stop()
            self._spinner.set_visible(False)
        self._progress_bar.set_fraction(frac)

        elapsed = now - self._run_start_time
        if frac >= 0.03 and frac < 0.99:
            eta = elapsed / frac * (1.0 - frac)
            self._status_label.set_text(f"{label} · {elapsed:.1f} s · ~{eta:.0f} s left")
        else:
            self._status_label.set_text(f"{label} · {elapsed:.1f} s")
        return False

    def _finish_running_ui(self) -> None:
        self._spinner.stop()
        self._spinner.set_visible(False)
        self._progress_box.set_visible(False)
        self._set_controls_enabled(True)
        self._update_primary_button_label()

    def _on_worker_done(
        self,
        job: Job,
        after_preview: Image.Image,
        after_dims: tuple[int, int],
        out_size: int,
        elapsed: float,
        gpu_short: str,
    ) -> bool:
        self._state = _State.DONE
        self._finish_running_ui()

        self._after_preview = after_preview
        self._last_output_path = job.out
        self._has_result = True
        self._result_is_video = False
        self._prev_badge.set_visible(False)
        self._one_to_one_btn.set_active(False)
        self._play_video_btn.set_visible(False)

        before_dims = (
            (self._image_info.width, self._image_info.height)
            if self._image_info is not None
            else None
        )
        self._compare.set_images(self._before_preview, after_preview, before_dims, after_dims)
        self._result_meta_label.set_text(
            f"{after_dims[0]}×{after_dims[1]} · {_fmt_bytes(out_size)} · {elapsed:.1f} s · {gpu_short}"
        )
        self._left_stack.set_visible_child_name("result")
        self._show_toast(f"Saved to {job.out.parent}")
        return False

    def _on_worker_error(self, err: EngineError) -> bool:
        self._state = _State.READY if (self._image_info is not None or self._video_info is not None) else _State.EMPTY
        self._finish_running_ui()

        if err.code == "cancelled":
            self._show_toast("Upscale cancelled.")
            return False
        if err.code == "killed_os":
            self._show_toast("Process killed by system. Close other apps and try again.")
            return False
        if err.code == "missing_binary":
            self._show_missing_binary_dialog(err.detail)
            return False

        dialog = Adw.AlertDialog(heading="Upscale Failed", body=err.message)
        if err.code == "invalid_gpu":
            dialog.add_response("redetect", "Re-detect GPUs")
            dialog.set_response_appearance("redetect", Adw.ResponseAppearance.SUGGESTED)
        elif err.code == "disk_full":
            dialog.add_response("folder", "Change output folder")
            dialog.set_response_appearance("folder", Adw.ResponseAppearance.SUGGESTED)
        elif err.detail:
            dialog.add_response("copy", "Copy log")

        dialog.add_response("close", "Close")
        dialog.set_default_response("close")
        dialog.set_close_response("close")

        if err.detail:
            exp = Adw.ExpanderRow(title="Log details (last 20 lines)")
            tv = Gtk.TextView(editable=False, monospace=True, wrap_mode=Gtk.WrapMode.WORD_CHAR)
            tv.get_buffer().set_text(err.detail)
            sc = Gtk.ScrolledWindow(min_content_height=140, child=tv)
            exp.add_row(sc)
            lb = Gtk.ListBox()
            lb.add_css_class("boxed-list")
            lb.append(exp)
            dialog.set_extra_child(lb)

        dialog.connect("response", self._on_error_dialog_response, err.detail)
        dialog.present(self)
        return False

    def _on_error_dialog_response(self, _d: Adw.AlertDialog, resp: str, detail: str) -> None:
        if resp == "redetect":
            self._redetect_gpus()
        elif resp == "folder":
            self._choose_output_dir()
        elif resp == "copy" and detail:
            self._copy_to_clipboard(detail)
            self._show_toast("Error log copied to clipboard.")

    def _check_backend_on_startup(self) -> bool:
        ready, detail = check_backend_ready()
        if not ready:
            self._show_missing_binary_dialog(detail)
        return False

    def _show_missing_binary_dialog(self, detail: str) -> None:
        dialog = Adw.AlertDialog(
            heading="Components Not Ready",
            body=f"Real-ESRGAN binary or models are missing.\n{detail}",
        )
        dialog.add_response("copy", "Copy setup command")
        dialog.add_response("close", "Close")
        dialog.set_response_appearance("copy", Adw.ResponseAppearance.SUGGESTED)
        dialog.set_close_response("close")
        dialog.connect(
            "response",
            lambda _d, r: self._copy_setup_command() if r == "copy" else None,
        )
        dialog.present(self)

    def _show_guard_dialog(self, out_pixels: int, est_mb: int, scale: int) -> None:
        mp = out_pixels / 1_000_000.0
        dialog = Adw.AlertDialog(
            heading="Output Image Too Large",
            body=(
                f"A {scale}× scale would produce {mp:.1f} MPix (est. {est_mb} MB peak RAM, "
                f"safe limit 150 MPix). Use a lower scale to prevent running out of memory."
            ),
        )
        if scale > 2:
            lower = 4 if scale == 8 else 2
            dialog.add_response("lower", f"Use {lower}× scale")
            dialog.set_response_appearance("lower", Adw.ResponseAppearance.SUGGESTED)
            dialog.connect(
                "response",
                lambda _d, r: self._scale_group.set_active_name(str(lower)) if r == "lower" else None,
            )
        dialog.add_response("close", "Cancel")
        dialog.set_close_response("close")
        dialog.present(self)

    def save_as_dialog(self) -> None:
        if self._last_output_path is None or not self._last_output_path.is_file():
            return
        dialog = Gtk.FileDialog()
        dialog.set_title("Save result as")
        dialog.set_initial_name(self._last_output_path.name)
        dialog.set_initial_folder(Gio.File.new_for_path(str(self._last_output_path.parent)))
        dialog.save(self, None, self._on_save_as_done)

    def _on_save_as_done(self, dialog: Gtk.FileDialog, res: Gio.AsyncResult) -> None:
        try:
            gfile = dialog.save_finish(res)
        except GLib.Error:
            return
        if gfile is None or not gfile.get_path() or self._last_output_path is None:
            return
        dst = Path(gfile.get_path())
        if self._image_info and dst.resolve() == self._image_info.path.resolve():
            self._show_toast("Cannot overwrite the original input file.")
            return
        try:
            save_copy_atomic(self._last_output_path, dst)
            self._show_toast(f"Copied to {dst.name}")
        except OSError as exc:
            self._show_toast(f"Failed to save: {exc}")

    def _play_output_video(self) -> None:
        if self._last_output_path is not None and self._last_output_path.exists():
            launcher = Gtk.FileLauncher.new(Gio.File.new_for_path(str(self._last_output_path)))
            launcher.launch(self, None, None)

    def _open_output_folder(self) -> None:
        if self._last_output_path is not None and self._last_output_path.exists():
            launcher = Gtk.FileLauncher.new(Gio.File.new_for_path(str(self._last_output_path)))
            launcher.open_containing_folder(self, None, None)
            return
        out_dir = Path(self._app.config.get("output_dir", "~/Pictures/Upscale")).expanduser()
        out_dir.mkdir(parents=True, exist_ok=True)
        Gio.AppInfo.launch_default_for_uri(out_dir.as_uri(), None)

    def _choose_output_dir(self) -> None:
        dialog = Gtk.FileDialog()
        dialog.set_title("Choose output folder")
        cur = Path(self._app.config.get("output_dir", "~/Pictures/Upscale")).expanduser()
        if cur.is_dir():
            dialog.set_initial_folder(Gio.File.new_for_path(str(cur)))
        dialog.select_folder(self, None, self._on_choose_output_done)

    def _on_choose_output_done(self, dialog: Gtk.FileDialog, res: Gio.AsyncResult) -> None:
        try:
            gfile = dialog.select_folder_finish(res)
        except GLib.Error:
            return
        if gfile is not None and gfile.get_path():
            self._app.config["output_dir"] = gfile.get_path()
            try:
                save_config(self._app.config)
            except OSError:
                pass
            self._show_toast(f"Output folder: {gfile.get_path()}")

    def _redetect_gpus(self) -> None:
        self._gpus = detect_gpus(force=True)
        self._populate_gpu_toggles()
        self._restore_options_from_config()
        self._gpu_monitor.set_gpu(self._selected_gpu())
        self._show_toast(f"Detected {len(self._gpus)} GPU device(s).")

    def _on_theme_action(self, action: Gio.SimpleAction, param: GLib.Variant) -> None:
        mode = param.get_string()
        action.set_state(param)
        self._app.set_theme_mode(mode, persist=True)

    def _on_quick_theme_toggle(self, *_args: object) -> None:
        is_dark = self._app.get_style_manager().get_dark()
        next_mode = "light" if is_dark else "dark"
        self._theme_action.set_state(GLib.Variant.new_string(next_mode))
        self._app.set_theme_mode(next_mode, persist=True)

    def _on_seed_toggle_action(self, action: Gio.SimpleAction, state: GLib.Variant) -> None:
        enabled = state.get_boolean()
        action.set_state(state)
        self._app.config["seed_from_image"] = enabled
        try:
            save_config(self._app.config)
        except OSError:
            pass
        if enabled and self._before_preview is not None and self._state != _State.RUNNING:
            self._schedule_seed_extraction()
        elif not enabled:
            self._app.set_seed_hex(self._app.config.get("seed_hex", DEFAULT_SEED_HEX))

    def _copy_to_clipboard(self, text: str) -> None:
        display = Gdk.Display.get_default()
        if display is not None:
            display.get_clipboard().set(text)

    def _copy_setup_command(self) -> None:
        cmd = f"cd {BINARY_PATH.parent.parent.parent} && ./scripts/fetch-realesrgan.sh"
        self._copy_to_clipboard(cmd)
        self._show_toast("Setup command copied to clipboard.")

    def show_shortcuts_dialog(self) -> None:
        dlg = Adw.ShortcutsDialog()
        sec = Adw.ShortcutsSection()
        sec.set_title("General")
        for title, accel in [
            ("Choose image", "<Control>o"),
            ("Start upscale", "<Control>r"),
            ("Save As", "<Control>s"),
            ("Cancel process", "Escape"),
            ("Keyboard shortcuts", "F1"),
            ("Quit", "<Control>q"),
        ]:
            item = Adw.ShortcutsItem.new(title, accel)
            sec.add(item)
        dlg.add(sec)

        sec_cmp = Adw.ShortcutsSection()
        sec_cmp.set_title("Compare View")
        for title, accel in [
            ("Move slider ±2%", "Left Right"),
            ("Jump slider to start / end", "Home End"),
            ("Toggle 0% / 50%", "space"),
        ]:
            item = Adw.ShortcutsItem.new(title, accel)
            sec_cmp.add(item)
        dlg.add(sec_cmp)
        dlg.present(self)

    def _show_about_dialog(self) -> None:
        gtk_ver = f"{Gtk.get_major_version()}.{Gtk.get_minor_version()}.{Gtk.get_micro_version()}"
        adw_ver = f"{Adw.get_major_version()}.{Adw.get_minor_version()}.{Adw.get_micro_version()}"
        rife_bin = find_rife_binary()
        rife_model = find_rife_model()
        dbg = (
            f"GTK: {gtk_ver}\n"
            f"libadwaita: {adw_ver}\n"
            f"Pillow: {PIL.__version__}\n"
            f"Real-ESRGAN: {BINARY_PATH}\n"
            f"Models: realesrgan-x4plus-anime, realesrgan-x4plus\n"
            f"RIFE: {rife_bin or 'not found'} ({rife_model.name if rife_model else 'no model'})"
        )
        about = Adw.AboutDialog(
            application_name=APP_NAME,
            application_icon="io.github.hafidz.AuroraUpscale",
            version=APP_VERSION,
            developer_name="Hafidz Muzakky",
            comments="Upscale images and videos on local GPU with Real-ESRGAN and RIFE.",
            license_type=Gtk.License.MIT_X11,
            debug_info=dbg,
            website="https://github.com/xinntao/Real-ESRGAN",
        )
        about.add_credit_section(
            "Third-Party Components",
            [
                "Real-ESRGAN (BSD-3-Clause)",
                "realesrgan-ncnn-vulkan (MIT)",
                "rife-ncnn-vulkan (MIT)",
                "ncnn Vulkan Engine (BSD-3-Clause)",
            ],
        )
        about.present(self)

    def _on_close_request(self, *_args: object) -> bool:
        self._cancel_event.set()
        self._gpu_monitor.stop()
        return False

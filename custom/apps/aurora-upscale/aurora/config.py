"""Persistent JSON configuration with tolerant loading and atomic writes."""

from __future__ import annotations

import json
import os
import shutil
from pathlib import Path
from typing import Any

from aurora.theme import DEFAULT_SEED_HEX

CONFIG_DIR = Path.home() / ".config" / "aurora-upscale"
CONFIG_PATH = CONFIG_DIR / "config.json"


def default_config() -> dict[str, Any]:
    """Return a fresh copy of default application settings."""
    return {
        "version": 1,
        "media_mode": "image",
        "model": "anime",
        "scale": 4,
        "video_resolution": 1080,
        "video_fps": 60,
        "gpu": 1,
        "seed_from_image": True,
        "seed_hex": DEFAULT_SEED_HEX,
        "theme": "system",
        "output_dir": "~/Pictures/Upscale",
        "video_output_dir": "~/Videos/Upscale",
        "last_dir": "~/Pictures",
        "gpu_map": {
            "0": "AMD Radeon Graphics",
            "1": "NVIDIA GeForce RTX 3050 Laptop GPU",
        },
        "tile": 0,
    }


def _sanitize_config(raw: dict[str, Any]) -> dict[str, Any]:
    cfg = default_config()
    if raw.get("media_mode") in ("image", "video"):
        cfg["media_mode"] = raw["media_mode"]
    if raw.get("model") in ("anime", "photo"):
        cfg["model"] = raw["model"]
    if raw.get("scale") in (2, 4, 8):
        cfg["scale"] = int(raw["scale"])
    if raw.get("video_resolution") in (0, 720, 1080, 1440, 2160):
        cfg["video_resolution"] = int(raw["video_resolution"])
    if raw.get("video_fps") in (0, 60, 120, 165):
        cfg["video_fps"] = int(raw["video_fps"])
    if isinstance(raw.get("gpu"), int) and raw["gpu"] >= 0:
        cfg["gpu"] = raw["gpu"]
    if isinstance(raw.get("seed_from_image"), bool):
        cfg["seed_from_image"] = raw["seed_from_image"]
    if isinstance(raw.get("seed_hex"), str) and len(raw["seed_hex"]) == 7 and raw["seed_hex"].startswith("#"):
        cfg["seed_hex"] = raw["seed_hex"]
    if raw.get("theme") in ("system", "light", "dark"):
        cfg["theme"] = raw["theme"]
    if isinstance(raw.get("output_dir"), str) and raw["output_dir"].strip():
        cfg["output_dir"] = raw["output_dir"]
    if isinstance(raw.get("video_output_dir"), str) and raw["video_output_dir"].strip():
        cfg["video_output_dir"] = raw["video_output_dir"]
    if isinstance(raw.get("last_dir"), str) and raw["last_dir"].strip():
        cfg["last_dir"] = raw["last_dir"]
    if isinstance(raw.get("gpu_map"), dict) and raw["gpu_map"]:
        cfg["gpu_map"] = {str(k): str(v) for k, v in raw["gpu_map"].items()}
    if isinstance(raw.get("tile"), int) and raw["tile"] >= 0:
        cfg["tile"] = raw["tile"]
    return cfg


def load_config() -> dict[str, Any]:
    """Load config.json tolerantly; back up corrupt files and fall back to defaults."""
    if not CONFIG_PATH.is_file():
        return default_config()
    try:
        data = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("Config root is not a JSON object")
        return _sanitize_config(data)
    except Exception:
        bak_path = CONFIG_PATH.with_suffix(".json.bak")
        try:
            shutil.copyfile(CONFIG_PATH, bak_path)
        except OSError:
            pass
        return default_config()


def save_config(cfg: dict[str, Any]) -> None:
    """Atomically write configuration to ~/.config/aurora-upscale/config.json."""
    CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    sanitized = _sanitize_config(cfg)
    part = CONFIG_PATH.parent / f".{CONFIG_PATH.name}.part"
    try:
        part.write_text(json.dumps(sanitized, indent=2) + "\n", encoding="utf-8")
        os.replace(part, CONFIG_PATH)
    except Exception:
        part.unlink(missing_ok=True)
        raise

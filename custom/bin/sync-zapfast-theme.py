#!/usr/bin/env python3
import json
import os
import subprocess
from pathlib import Path

def hex_to_rgba(h):
    h = h.lstrip('#')
    return [int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255]

def get_current_data():
    # If called from caelestia theme postHook, environment variables are already passed:
    env_mode = os.environ.get("SCHEME_MODE")
    env_colours = os.environ.get("SCHEME_COLOURS")
    if env_mode and env_colours:
        try:
            return env_mode, json.loads(env_colours)
        except Exception:
            pass

    # Fallback to caelestia python module
    try:
        from caelestia.utils.scheme import get_scheme
        s = get_scheme()
        return s.mode, s.colours
    except Exception:
        return None, None

def sync_theme():
    mode, colours = get_current_data()
    if not mode or not colours:
        return

    is_dark = (mode == "dark")
    themes_dir = Path.home() / ".config/zapfast/themes"
    themes_dir.mkdir(parents=True, exist_ok=True)

    theme_data = {
        "base": mode,
        "colors": {
            "window": f"#{colours.get('background', 'fff4f6')}",
            "panel": f"#{colours.get('surfaceContainer', 'ffe0eb')}",
            "surface": f"#{colours.get('surfaceContainerLow', 'ffecf2')}",
            "surface_hover": f"#{colours.get('surfaceContainerHigh', 'ffd8e7')}",
            "surface_active": f"#{colours.get('surfaceContainerHighest', 'ffd0e3')}",
            "outline": f"#{colours.get('outlineVariant', 'd79db6')}",
            "text": f"#{colours.get('onSurface', '4a2135')}",
            "secondary": f"#{colours.get('onSurfaceVariant', '7d4d63')}",
            "dim": f"#{colours.get('outline', '9b687f')}",
            "accent": f"#{colours.get('primary', 'ae1e50')}",
            "accent_hover": f"#{colours.get('primaryDim', '9e0b45')}",
            "on_accent": f"#{colours.get('onPrimary', 'ffeff0')}",
            "danger": f"#{colours.get('error', 'b31b25')}",
            "warning": f"#{colours.get('errorContainer', 'c95b5e')}",
            "chat": f"#{colours.get('background', 'fff4f6')}",
            "bubble_in": f"#{colours.get('surfaceContainerHigh', 'ffd8e7')}",
            "bubble_out": f"#{colours.get('primaryFixed', 'ff7195')}",
            "link": f"#{colours.get('primary', 'ae1e50')}",
            "read": f"#{colours.get('primary', 'ae1e50')}"
        }
    }

    target_name = "Caelestia Dark.json" if is_dark else "Caelestia Light.json"
    with open(themes_dir / target_name, "w") as f:
        json.dump(theme_data, f, indent=2)

    with open(themes_dir / "Caelestia.json", "w") as f:
        json.dump(theme_data, f, indent=2)

    settings_file = Path.home() / ".config/zapfast/settings.json"
    if settings_file.exists():
        try:
            with open(settings_file, "r") as f:
                s = json.load(f)

            palette_cache = {
                "dark": is_dark,
                "window": hex_to_rgba(theme_data["colors"]["window"]),
                "panel": hex_to_rgba(theme_data["colors"]["panel"]),
                "surface": hex_to_rgba(theme_data["colors"]["surface"]),
                "surface_hover": hex_to_rgba(theme_data["colors"]["surface_hover"]),
                "surface_active": hex_to_rgba(theme_data["colors"]["surface_active"]),
                "outline": hex_to_rgba(theme_data["colors"]["outline"]),
                "text": hex_to_rgba(theme_data["colors"]["text"]),
                "secondary": hex_to_rgba(theme_data["colors"]["secondary"]),
                "dim": hex_to_rgba(theme_data["colors"]["dim"]),
                "accent": hex_to_rgba(theme_data["colors"]["accent"]),
                "accent_hover": hex_to_rgba(theme_data["colors"]["accent_hover"]),
                "on_accent": hex_to_rgba(theme_data["colors"]["on_accent"]),
                "danger": hex_to_rgba(theme_data["colors"]["danger"]),
                "warning": hex_to_rgba(theme_data["colors"]["warning"]),
                "overlay": hex_to_rgba(theme_data["colors"]["panel"]),
                "shadow": [0, 0, 0, 50],
                "chat": hex_to_rgba(theme_data["colors"]["chat"]),
                "bubble_in": hex_to_rgba(theme_data["colors"]["bubble_in"]),
                "bubble_out": hex_to_rgba(theme_data["colors"]["bubble_out"]),
                "link": hex_to_rgba(theme_data["colors"]["link"]),
                "read": hex_to_rgba(theme_data["colors"]["read"])
            }

            s["theme"] = mode
            s["custom_theme"] = target_name
            s["custom_theme_cache"] = {
                "filename": target_name,
                "palette": palette_cache
            }

            with open(settings_file, "w") as f:
                json.dump(s, f, indent=2)
        except Exception:
            pass

    # Reload zapfast palette if running
    try:
        subprocess.run(["/usr/bin/zapfast", "reload-themes"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass

if __name__ == "__main__":
    sync_theme()

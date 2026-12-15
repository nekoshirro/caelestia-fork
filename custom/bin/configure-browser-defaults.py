#!/usr/bin/env python3
"""
configure-browser-defaults.py
Configures Brave, Google Chrome, and Chromium to:
1. Disable background apps when closed (prevent zombie daemon processes).
2. Auto clear browsing history, cache, download history, and form data on exit (preserving cookies).
"""

import os
import sys
import json
import glob
import pwd

def deep_merge(target, src):
    for k, v in src.items():
        if isinstance(v, dict) and k in target and isinstance(target[k], dict):
            deep_merge(target[k], v)
        else:
            target[k] = v

def update_json_file(filepath, updates):
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    data = {}
    if os.path.exists(filepath):
        try:
            with open(filepath, "r", encoding="utf-8") as f:
                data = json.load(f)
        except Exception:
            data = {}
    deep_merge(data, updates)
    with open(filepath, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)

def configure_browser_profile(browser_dir):
    # 1. Local State (Global browser background mode)
    local_state = os.path.join(browser_dir, "Local State")
    update_json_file(local_state, {
        "background_mode": {"enabled": False}
    })

    # 2. Preferences for Default profile and any Profile *
    profile_dirs = glob.glob(os.path.join(browser_dir, "Profile *"))
    default_dir = os.path.join(browser_dir, "Default")
    if default_dir not in profile_dirs:
        profile_dirs.append(default_dir)

    for pdir in profile_dirs:
        pref_file = os.path.join(pdir, "Preferences")
        update_json_file(pref_file, {
            "extensions": {
                "theme": {
                    "id": "",
                    "system_theme": 0
                }
            },
            "browser": {
                "background_mode_enabled": False,
                "theme": {
                    "color_scheme2": 0
                },
                "clear_data": {
                    "browsing_history_on_exit": True,
                    "cache_on_exit": True,
                    "download_history_on_exit": True,
                    "form_data_on_exit": True,
                    "hosted_apps_data_on_exit": True,
                    "site_settings_on_exit": True,
                    "brave_leo_on_exit": True,
                    "cookies": False,
                    "time_period": 4
                }
            }
        })

def configure_user(home_dir, username=None):
    config_dir = os.path.join(home_dir, ".config")
    targets = [
        os.path.join(config_dir, "BraveSoftware", "Brave-Browser"),
        os.path.join(config_dir, "google-chrome"),
        os.path.join(config_dir, "chromium"),
    ]

    for target in targets:
        configure_browser_profile(target)
        if username and os.geteuid() == 0:
            try:
                pwent = pwd.getpwnam(username)
                for root, dirs, files in os.walk(target):
                    os.chown(root, pwent.pw_uid, pwent.pw_gid)
                    for f in files:
                        os.chown(os.path.join(root, f), pwent.pw_uid, pwent.pw_gid)
            except Exception:
                pass

def main():
    if "--all-users" in sys.argv and os.geteuid() == 0:
        for entry in os.scandir("/home"):
            if entry.is_dir() and not entry.name.startswith("."):
                configure_user(entry.path, entry.name)
    else:
        user_home = os.environ.get("HOME") or os.path.expanduser("~")
        sudo_user = os.environ.get("SUDO_USER")
        if sudo_user and os.geteuid() == 0:
            try:
                pwent = pwd.getpwnam(sudo_user)
                configure_user(pwent.pw_dir, sudo_user)
                return
            except Exception:
                pass
        configure_user(user_home)

if __name__ == "__main__":
    main()

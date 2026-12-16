#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_SRC=""
for cand in "${SCRIPT_DIR%/*/*}" "${SCRIPT_DIR:-}" "$(pwd)" "/home/${SUDO_USER:-hafidz}/Projects/caelestia-fork" "/home/hafidz/Projects/caelestia-fork"; do
    if [ -f "$cand/modules/bar/components/StatusIcons.qml" ]; then
        REPO_SRC="$cand"
        break
    fi
done

# 1. Performance.qml - Clean CPU & GPU strings
PERF_FILE="/etc/xdg/quickshell/caelestia/modules/dashboard/Performance.qml"
if [ -f "$PERF_FILE" ]; then
    # Clean CPU string if not already patched
    if grep -q "subLabel: Cpu.name$" "$PERF_FILE"; then
        sed -i 's/subLabel: Cpu.name$/subLabel: Cpu.name ? Cpu.name.replace(\/\\s*with Radeon Graphics\/i, "").trim() : ""/' "$PERF_FILE"
    fi

    # Clean GPU string if not already patched
    if grep -q 'subLabel: Gpu.name || (Gpu.detecting' "$PERF_FILE"; then
        sed -i 's/subLabel: Gpu.name || (Gpu.detecting ? Tr.tr("Detecting GPU...") : Tr.trCtx("None", "GPU name"))/subLabel: Gpu.name ? Gpu.name.replace(\/\\s*Laptop GPU\/i, "").trim() : (Gpu.detecting ? Tr.tr("Detecting GPU...") : Tr.trCtx("None", "GPU name"))/' "$PERF_FILE"
    fi
fi

# 2. ServicesPage.qml - Clean GPU string in settings
SERVICES_FILE="/etc/xdg/quickshell/caelestia/modules/nexus/pages/ServicesPage.qml"
if [ -f "$SERVICES_FILE" ]; then
    if grep -q 'arg(Gpu.name)' "$SERVICES_FILE"; then
        sed -i 's/arg(Gpu.name)/arg(Gpu.name.replace(\/\\s*Laptop GPU\/i, "").trim())/' "$SERVICES_FILE"
    fi
fi

# 3. IdleInhibitor.qml - Default Keep Awake to true
IDLE_FILE="/etc/xdg/quickshell/caelestia/services/IdleInhibitor.qml"
if [ -f "$IDLE_FILE" ]; then
    if grep -q "property bool enabled$" "$IDLE_FILE"; then
        sed -i 's/property bool enabled$/property bool enabled: true/' "$IDLE_FILE"
        sed -i 's/property date enabledSince$/property date enabledSince: new Date()/' "$IDLE_FILE"
    fi
fi

# 4. pam.d/passwd - Ensure nodelay on lockscreen
PAM_PASSWD="/etc/xdg/quickshell/caelestia/assets/pam.d/passwd"
if [ -f "$PAM_PASSWD" ]; then
    if grep -q "pam_unix.so         nullok$" "$PAM_PASSWD"; then
        sed -i 's/pam_unix.so         nullok$/pam_unix.so         nullok nodelay/' "$PAM_PASSWD"
    fi
fi

# 5. faillock.conf - Ensure deny = 0
FAILLOCK_CONF="/etc/security/faillock.conf"
if [ -f "$FAILLOCK_CONF" ]; then
    if grep -q "^# deny = 3" "$FAILLOCK_CONF"; then
        sed -i 's/^# deny = 3/deny = 0/' "$FAILLOCK_CONF"
    elif ! grep -q "^deny = 0" "$FAILLOCK_CONF"; then
        echo "deny = 0" >> "$FAILLOCK_CONF"
    fi
fi

# 6. Caelestia theme.py - Sync GTK light/dark theme + prevent zombie browser daemons
THEME_PY="/usr/lib/python3.14/site-packages/caelestia/utils/theme.py"
if [ -f "$THEME_PY" ]; then
    python3 -c '
from pathlib import Path
p = Path("/usr/lib/python3.14/site-packages/caelestia/utils/theme.py")
text = p.read_text()

# 6a. Ensure apply_gtk toggles adw-gtk3 / adw-gtk3-dark and updates gtk-{3,4}.0/settings.ini
old_gtk = """    subprocess.run(["dconf", "write", "/org/gnome/desktop/interface/gtk-theme", "\x27adw-gtk3-dark\x27"])
    subprocess.run(["dconf", "write", "/org/gnome/desktop/interface/color-scheme", f"\x27prefer-{mode}\x27"])"""
new_gtk = """    gtk_theme_name = "adw-gtk3-dark" if mode == "dark" else "adw-gtk3"
    prefer_dark = "1" if mode == "dark" else "0"
    subprocess.run(["dconf", "write", "/org/gnome/desktop/interface/gtk-theme", f"\x27{gtk_theme_name}\x27"])
    subprocess.run(["dconf", "write", "/org/gnome/desktop/interface/color-scheme", f"\x27prefer-{mode}\x27"])
    for gtk_version in ["gtk-3.0", "gtk-4.0"]:
        ini_path = config_dir / gtk_version / "settings.ini"
        lines = ini_path.read_text().splitlines() if ini_path.exists() else ["[Settings]"]
        if not any(l.strip() == "[Settings]" for l in lines):
            lines.insert(0, "[Settings]")
        updated = []
        seen_dark = False
        seen_theme = False
        for line in lines:
            if line.startswith("gtk-application-prefer-dark-theme="):
                updated.append(f"gtk-application-prefer-dark-theme={prefer_dark}")
                seen_dark = True
            elif line.startswith("gtk-theme-name="):
                updated.append(f"gtk-theme-name={gtk_theme_name}")
                seen_theme = True
            else:
                updated.append(line)
        if not seen_dark:
            updated.append(f"gtk-application-prefer-dark-theme={prefer_dark}")
        if not seen_theme:
            updated.append(f"gtk-theme-name={gtk_theme_name}")
        atomic_write(ini_path, "\\n".join(updated) + "\\n")"""
if old_gtk in text:
    text = text.replace(old_gtk, new_gtk, 1)

# 6b. Remove invalid BrowserColorScheme policy key from apply_chromium
text = text.replace(
    "input=json.dumps({\"BrowserThemeColor\": theme_color, \"BrowserColorScheme\": \"device\"})",
    "input=json.dumps({\"BrowserThemeColor\": theme_color})",
)

# 6c. Guard --refresh-platform-policy behind pgrep + short timeout so closed or temp browsers never hang theme switching
old_refresh = """        subprocess.run(
            [cmd, "--refresh-platform-policy", "--no-startup-window"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )"""
old_refresh_v2 = """        # Only refresh policy if the browser is already running,
        # to avoid spawning a persistent zombie daemon with --no-startup-window!
        proc_map = {"brave": "brave", "google-chrome-stable": "chrome", "chromium": "chromium"}
        proc_name = proc_map.get(cmd, cmd)
        if subprocess.run(["pgrep", "-x", proc_name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            subprocess.run(
                [cmd, "--refresh-platform-policy", "--no-startup-window"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )"""
new_refresh = """        # Only refresh policy if the browser is already running, with a strict timeout
        # so theme switching never hangs or leaves theme.lock stuck.
        proc_map = {"brave": "brave", "google-chrome-stable": "chrome", "chromium": "chromium"}
        proc_name = proc_map.get(cmd, cmd)
        if subprocess.run(["pgrep", "-x", proc_name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            try:
                subprocess.run(
                    [cmd, "--refresh-platform-policy", "--no-startup-window"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=2,
                )
            except subprocess.TimeoutExpired:
                pass"""
if old_refresh in text and "proc_map" not in text:
    text = text.replace(old_refresh, new_refresh, 1)
elif old_refresh_v2 in text:
    text = text.replace(old_refresh_v2, new_refresh, 1)

p.write_text(text)
'
fi

# 7. Caelestia QML patches - Restore live wallpaper & launcher customizations on upgrades
LIVEWALL_PATCH_DIR="/usr/local/share/caelestia-livewall/qml-patches"
if [ -n "$REPO_SRC" ] && [ -d "$REPO_SRC/custom/qml-patches" ]; then
    mkdir -p "$LIVEWALL_PATCH_DIR"
    cp -f "$REPO_SRC/custom/qml-patches/"*.qml "$LIVEWALL_PATCH_DIR/" 2>/dev/null || true
fi
if [ -d "$LIVEWALL_PATCH_DIR" ] && [ -d "/etc/xdg/quickshell/caelestia" ]; then
    cp -f "$LIVEWALL_PATCH_DIR/Wallpapers.qml" /etc/xdg/quickshell/caelestia/services/Wallpapers.qml
    cp -f "$LIVEWALL_PATCH_DIR/WallpaperItem.qml" /etc/xdg/quickshell/caelestia/modules/launcher/items/WallpaperItem.qml
    cp -f "$LIVEWALL_PATCH_DIR/ContentList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/ContentList.qml
    cp -f "$LIVEWALL_PATCH_DIR/WallpaperList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/WallpaperList.qml
    cp -f "$LIVEWALL_PATCH_DIR/Background.qml" /etc/xdg/quickshell/caelestia/modules/background/Background.qml
    if [ -f "$LIVEWALL_PATCH_DIR/Apps.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Apps.qml" /etc/xdg/quickshell/caelestia/modules/launcher/services/Apps.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Actions.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Actions.qml" /etc/xdg/quickshell/caelestia/modules/launcher/services/Actions.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/WindowFactory.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/WindowFactory.qml" /etc/xdg/quickshell/caelestia/modules/nexus/WindowFactory.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/FanList.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/FanList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/FanList.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/FanItem.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/FanItem.qml" /etc/xdg/quickshell/caelestia/modules/launcher/items/FanItem.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Content.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Content.qml" /etc/xdg/quickshell/caelestia/modules/launcher/Content.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/AppList.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/AppList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/AppList.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/AppItem.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/AppItem.qml" /etc/xdg/quickshell/caelestia/modules/launcher/items/AppItem.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Icons.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Icons.qml" /etc/xdg/quickshell/caelestia/utils/Icons.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Notification.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Notification.qml" /etc/xdg/quickshell/caelestia/modules/notifications/Notification.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/NotifGroup.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/NotifGroup.qml" /etc/xdg/quickshell/caelestia/modules/sidebar/NotifGroup.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/PresentationList.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/PresentationList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/PresentationList.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/PresentationItem.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/PresentationItem.qml" /etc/xdg/quickshell/caelestia/modules/launcher/items/PresentationItem.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/SystemAppsList.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/SystemAppsList.qml" /etc/xdg/quickshell/caelestia/modules/launcher/SystemAppsList.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/SystemAppsItem.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/SystemAppsItem.qml" /etc/xdg/quickshell/caelestia/modules/launcher/items/SystemAppsItem.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Shortcuts.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Shortcuts.qml" /etc/xdg/quickshell/caelestia/daemons/Shortcuts.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/IdleInhibitor.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/IdleInhibitor.qml" /etc/xdg/quickshell/caelestia/services/IdleInhibitor.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/BatteryStatus.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/BatteryStatus.qml" /etc/xdg/quickshell/caelestia/modules/bar/components/status/BatteryStatus.qml
    fi
    if [ -f "$LIVEWALL_PATCH_DIR/Tray.qml" ]; then
        cp -f "$LIVEWALL_PATCH_DIR/Tray.qml" /etc/xdg/quickshell/caelestia/modules/bar/components/Tray.qml
    fi
fi

# 8. ProtonVPN Keyring Newline Corruption Fix
PROTON_KR1="/usr/lib/python3.14/site-packages/proton/keyring_linux/core/keyring_linux.py"
if [ -f "$PROTON_KR1" ] && ! grep -q "__PROTON_NL__" "$PROTON_KR1"; then
    python3 -c '
for p in [
    "/usr/lib/python3.14/site-packages/proton/keyring_linux/core/keyring_linux.py",
    "/usr/lib/python3.14/site-packages/proton/keyring_linux/secretservice/secretservice_backend.py"
]:
    with open(p, "r") as f:
        c = f.read()
    c = c.replace(
        "        try:\n            return json.loads(stored_data)",
        "        stored_data = stored_data.replace(\"__PROTON_NL__\", \"\\\\n\").replace(\"\\n\", \"\\\\n\")\n        try:\n            return json.loads(stored_data)",
        1
    ).replace(
        "        json_data = json.dumps(value)",
        "        json_data = json.dumps(value).replace(\"\\\\n\", \"__PROTON_NL__\").replace(\"\\n\", \"__PROTON_NL__\")"
    )
    with open(p, "w") as f:
        f.write(c)
'
fi

# 9. Filee Linux Tray Icon Visibility Support (allow hiding tray icon via showMenuBarIcon=false)
FILEE_CORE="/opt/filee/Filee.Core.dll"
if [ -f "$FILEE_CORE" ]; then
    python3 -c '
import struct
data = bytearray(open("/opt/filee/Filee.Core.dll", "rb").read())
pe_off = struct.unpack_from("<I", data, 0x3c)[0]
opt_off = pe_off + 24
magic = struct.unpack_from("<H", data, opt_off)[0]
dd_off = opt_off + (112 if magic == 0x20b else 96)
cli_rva = struct.unpack_from("<I", data, dd_off + 14*8)[0]
num_sections = struct.unpack_from("<H", data, pe_off + 6)[0]
opt_size = struct.unpack_from("<H", data, pe_off + 20)[0]
sec_off = pe_off + 24 + opt_size
sections = [struct.unpack_from("<IIII", data, sec_off + i*40 + 8) for i in range(num_sections)]
def rva_to_off(rva):
    for vsize, vrva, rsize, roff in sections:
        if vrva <= rva < vrva + max(vsize, rsize): return roff + (rva - vrva)
cli_off = rva_to_off(cli_rva)
meta_rva = struct.unpack_from("<I", data, cli_off + 8)[0]
meta_off = rva_to_off(meta_rva)
ver_len = struct.unpack_from("<I", data, meta_off + 12)[0]
pos = meta_off + 16 + ver_len
num_streams = struct.unpack_from("<H", data, pos + 2)[0]
pos += 4
streams = {}
for _ in range(num_streams):
    s_off, s_size = struct.unpack_from("<II", data, pos); pos += 8; s_name = b""
    while data[pos] != 0: s_name += bytes([data[pos]]); pos += 1
    pos += 1
    while (pos - meta_off) % 4 != 0: pos += 1
    streams[s_name.decode()] = (meta_off + s_off, s_size)
str_off, _ = streams["#Strings"]
tilde_off, _ = streams["#~"]
_, _, _, heap_sizes, _, valid_mask, _ = struct.unpack_from("<IBBBBQQ", data, tilde_off)
str_sz = 4 if (heap_sizes & 1) else 2; guid_sz = 4 if (heap_sizes & 2) else 2; blob_sz = 4 if (heap_sizes & 4) else 2
t_pos = tilde_off + 24; rc = {}
for i in range(64):
    rc[i] = struct.unpack_from("<I", data, t_pos)[0] if ((valid_mask >> i) & 1) else 0
    if (valid_mask >> i) & 1: t_pos += 4
def cs(ts, b): return 4 if max(rc[t] for t in ts) >= (1 << (16 - b)) else 2
def ts(t): return 4 if rc[t] >= 65536 else 2
rs = {0: 2+str_sz+3*guid_sz, 1: cs([0,26,35,1],2)+2*str_sz, 2: 4+2*str_sz+cs([2,1,27],2)+ts(4)+ts(6), 3: ts(4), 4: 2+str_sz+blob_sz, 5: ts(6)}
for t in range(6): t_pos += rc[t] * rs[t]
msz = 8 + str_sz + blob_sz + ts(8); changed = False
for r in range(rc[6]):
    r_off = t_pos + r * msz
    rva = struct.unpack_from("<I", data, r_off)[0]
    n_idx = struct.unpack_from("<I" if str_sz == 4 else "<H", data, r_off + 8)[0]
    name = data[str_off + n_idx : data.find(b"\x00", str_off + n_idx)].decode("utf-8", "ignore")
    if name in ("get_SupportsDockVisibility", "TrySetShowInDock") and rva:
        bo = rva_to_off(rva)
        if data[bo:bo+3] == b"\x0a\x16\x2a":
            data[bo+1] = 0x17; changed = True
if changed: open("/opt/filee/Filee.Core.dll", "wb").write(data)
'
fi

# 10. Browser Policies & Defaults (Brave, Chrome, Chromium)
for p in /etc/brave/policies/managed /etc/chromium/policies/managed /etc/opt/chrome/policies/managed; do
    mkdir -p "$p"
    cat << 'EOF' > "$p/default_settings.json"
{
  "BackgroundModeEnabled": false
}
EOF
done

if [ -f "/usr/local/bin/configure-browser-defaults.py" ]; then
    /usr/local/bin/configure-browser-defaults.py --all-users 2>/dev/null || true
fi

# 11. Hide standalone mpv player entry (Haruna is the primary GUI video player, mpv remains backend for livewall and haruna)
if [ -f "/usr/share/applications/mpv.desktop" ]; then
    if ! grep -q "^NoDisplay=" /usr/share/applications/mpv.desktop; then
        echo "NoDisplay=true" >> /usr/share/applications/mpv.desktop
    fi
fi

# 12. Quick Toggles - Ensure Caelestia import & hotspot toggle
TOGGLES_QML="/etc/xdg/quickshell/caelestia/modules/utilities/cards/Toggles.qml"
if [ -f "$TOGGLES_QML" ]; then
    python3 -c '
with open("/etc/xdg/quickshell/caelestia/modules/utilities/cards/Toggles.qml", "r") as f:
    c = f.read()

# Ensure Caelestia import for Toaster
if "import Caelestia\n" not in c and "import Caelestia " not in c:
    c = c.replace("import Caelestia.Components", "import Caelestia\nimport Caelestia.Components", 1)

# Replace wallpaperPlaying with hotspot
wp_target = """                DelegateChoice {
                    roleValue: "wallpaperPlaying"
                    delegate: Toggle {
                        icon: "smart_display"
                        checked: PersistentState.wallpaperPlaying
                        onClicked: PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying
                    }
                }"""
hotspot_replacement = """                DelegateChoice {
                    roleValue: "hotspot"
                    delegate: Toggle {
                        icon: "wifi_tethering"
                        checked: Hotspot.active
                        disabled: Hotspot.inProgress
                        onClicked: Hotspot.toggle()
                    }
                }"""
if wp_target in c:
    c = c.replace(wp_target, hotspot_replacement, 1)

with open("/etc/xdg/quickshell/caelestia/modules/utilities/cards/Toggles.qml", "w") as f:
    f.write(c)
'
fi

PANEL_QML="/etc/xdg/quickshell/caelestia/modules/nexus/pages/panels/UtilitiesPanel.qml"
if [ -f "$PANEL_QML" ] && ! grep -q 'isToggleOn("hotspot")' "$PANEL_QML"; then
    python3 -c '
with open("/etc/xdg/quickshell/caelestia/modules/nexus/pages/panels/UtilitiesPanel.qml", "r") as f:
    c = f.read()
target = """        ToggleRow {
            text: Tr.tr("Game mode")
            subtext: Tr.tr("Toggle game mode")
            disabled: !Config.utilities.cards.quickToggles
            checked: root.isToggleOn("gameMode")
            onToggled: root.setToggleOn("gameMode", checked)
        }"""
replacement = """        ToggleRow {
            text: Tr.tr("Game mode")
            subtext: Tr.tr("Toggle game mode")
            disabled: !Config.utilities.cards.quickToggles
            checked: root.isToggleOn("gameMode")
            onToggled: root.setToggleOn("gameMode", checked)
        }

        ToggleRow {
            text: Tr.tr("Hotspot")
            subtext: Tr.tr("Toggle Wi-Fi hotspot tethering")
            disabled: !Config.utilities.cards.quickToggles
            checked: root.isToggleOn("hotspot")
            onToggled: root.setToggleOn("hotspot", checked)
        }"""
if target in c:
    with open("/etc/xdg/quickshell/caelestia/modules/nexus/pages/panels/UtilitiesPanel.qml", "w") as f:
        f.write(c.replace(target, replacement, 1))
'
fi

# 13. Hotspot service, regulatory domain and CLI setup
NETWORK_PAGE_QML="/etc/xdg/quickshell/caelestia/modules/nexus/pages/NetworkPage.qml"
if [ -f "$NETWORK_PAGE_QML" ] && ! grep -q 'Tr.tr("Wi-Fi Hotspot")' "$NETWORK_PAGE_QML"; then
    python3 -c '
with open("/etc/xdg/quickshell/caelestia/modules/nexus/pages/NetworkPage.qml", "r") as f:
    c = f.read()
target = """        // Add provider
        RowButton {
            last: true
            icon: "add"
            text: Tr.tr("Add provider")
            onClicked: {
                root.nState.editingVpnIndex = -1;
                root.nState.openSubPage(4); // Add/edit provider sub-page
            }
        }"""
replacement = """        // Add provider
        RowButton {
            icon: "add"
            text: Tr.tr("Add provider")
            onClicked: {
                root.nState.editingVpnIndex = -1;
                root.nState.openSubPage(4); // Add/edit provider sub-page
            }
        }

        // ---- Hotspot ---------------------------------------------------------
        ToggleRow {
            Layout.topMargin: Tokens.spacing.large
            Layout.fillWidth: true
            first: true
            text: Tr.tr("Wi-Fi Hotspot")
            subtext: Hotspot.active ? Tr.tr("Active (SSID: %1)").arg(Hotspot.ssid) : Tr.tr("Tethering inactive")
            font: Tokens.font.body.medium
            horizontalPadding: Tokens.padding.largeIncreased
            checked: Hotspot.active
            disabled: Hotspot.inProgress
            onToggled: Hotspot.toggle()
        }

        RowButton {
            icon: "badge"
            text: Tr.tr("SSID: %1").arg(Hotspot.ssid)
            subtext: Tr.tr("Password: %1 • %2").arg(Hotspot.password).arg(Hotspot.security)
            trailingIcon: "edit"
            onClicked: Hotspot.openGui()
        }

        RowButton {
            last: true
            icon: "qr_code_2"
            text: Tr.tr("Hotspot Settings & QR Code")
            subtext: Tr.tr("Configure SSID, password and scan QR")
            trailingIcon: "open_in_new"
            onClicked: Hotspot.openGui()
        }"""
if target in c:
    with open("/etc/xdg/quickshell/caelestia/modules/nexus/pages/NetworkPage.qml", "w") as f:
        f.write(c.replace(target, replacement, 1))
'
fi

if nmcli connection show "Hotspot" >/dev/null 2>&1; then
    nmcli connection delete "Hotspot" >/dev/null 2>&1 || true
fi
if [ -f "/etc/conf.d/wireless-regdom" ]; then
    sed -i 's/^#WIRELESS_REGDOM="ID"/WIRELESS_REGDOM="ID"/' /etc/conf.d/wireless-regdom 2>/dev/null || true
fi
if [ ! -f "/etc/sudoers.d/99-caelestia-hotspot" ]; then
    echo "ALL ALL=(ALL) NOPASSWD: /usr/local/bin/caelestia-hotspot, /usr/bin/create_ap" > /etc/sudoers.d/99-caelestia-hotspot
    chmod 440 /etc/sudoers.d/99-caelestia-hotspot
fi
if [ -n "$REPO_SRC" ] && [ -f "$REPO_SRC/custom/bin/caelestia-hotspot" ]; then
    cp -f "$REPO_SRC/custom/bin/caelestia-hotspot" /usr/local/bin/caelestia-hotspot
    chmod 755 /usr/local/bin/caelestia-hotspot
fi
if [ -x "/usr/local/bin/caelestia-hotspot" ]; then
    /usr/local/bin/caelestia-hotspot setup || true
fi
if [ -f "/etc/xdg/quickshell/caelestia/shell.qml" ] && ! grep -q "Hotspot;" "/etc/xdg/quickshell/caelestia/shell.qml"; then
    sed -i '/Weather.reload();/a \        Hotspot;' "/etc/xdg/quickshell/caelestia/shell.qml"
fi

# 14. Hotspot status bar icon, quick toggles & themed toast integration
STATUS_ICONS_QML="/etc/xdg/quickshell/caelestia/modules/bar/components/StatusIcons.qml"
NETWORK_POPOUT_QML="/etc/xdg/quickshell/caelestia/modules/bar/popouts/Network.qml"
BAR_STATUS_ICONS_QML="/etc/xdg/quickshell/caelestia/modules/nexus/pages/panels/taskbar/BarStatusIcons.qml"

if [ -z "$REPO_SRC" ]; then
    for cand in "${SCRIPT_DIR%/*/*}" "${SCRIPT_DIR:-}" "$(pwd)" "/home/${SUDO_USER:-hafidz}/Projects/caelestia-fork" "/home/hafidz/Projects/caelestia-fork"; do
        if [ -f "$cand/modules/bar/components/StatusIcons.qml" ]; then
            REPO_SRC="$cand"
            break
        fi
    done
fi

if [ -n "$REPO_SRC" ]; then
    if [ -f "$STATUS_ICONS_QML" ] && ! grep -q 'roleValue: "hotspot"' "$STATUS_ICONS_QML"; then
        cp -f "$REPO_SRC/modules/bar/components/StatusIcons.qml" "$STATUS_ICONS_QML"
    fi
    if [ -f "$NETWORK_POPOUT_QML" ] && ! grep -q 'Hotspot.active' "$NETWORK_POPOUT_QML"; then
        cp -f "$REPO_SRC/modules/bar/popouts/Network.qml" "$NETWORK_POPOUT_QML"
    fi
    if [ -f "$BAR_STATUS_ICONS_QML" ] && ! grep -q 'hotspot: Tr.tr("Hotspot")' "$BAR_STATUS_ICONS_QML"; then
        cp -f "$REPO_SRC/modules/nexus/pages/panels/taskbar/BarStatusIcons.qml" "$BAR_STATUS_ICONS_QML"
    fi
    for rel in \
        modules/utilities/cards/Toggles.qml \
        modules/nexus/pages/panels/UtilitiesPanel.qml \
        modules/utilities/toasts/ToastItem.qml \
        modules/bar/popouts/Content.qml \
        modules/bar/popouts/Bluetooth.qml \
        modules/nexus/pages/BluetoothPage.qml \
        modules/drawers/ContentWindow.qml \
        daemons/IdleInhibit.qml \
        services/Colours.qml \
        services/Nmcli.qml \
        services/Location.qml \
        services/Dolby.qml \
        services/Airplane.qml \
        services/Warp.qml; do
        src="$REPO_SRC/$rel"
        dst="/etc/xdg/quickshell/caelestia/$rel"
        if [ -f "$src" ] && [ -d "$(dirname "$dst")" ] && ! cmp -s "$src" "$dst"; then
            cp -f "$src" "$dst"
        fi
    done
    # Remove stale legacy GameMode service so daemons/GameMode.qml owns gameMode IPC & RuntimeState.gameMode
    rm -f /etc/xdg/quickshell/caelestia/services/GameMode.qml
    if [ -d "/etc/xdg/quickshell/caelestia" ] && [ -d "$REPO_SRC/assets/icons" ]; then
        mkdir -p /etc/xdg/quickshell/caelestia/assets/icons
        cp -f "$REPO_SRC/assets/icons/"*.svg /etc/xdg/quickshell/caelestia/assets/icons/
        rm -f /etc/xdg/quickshell/caelestia/assets/icons/dolby-outline.svg \
              /etc/xdg/quickshell/caelestia/assets/icons/warp-outline.svg
    fi
fi

# 15. Lenovo RGB keyboard udev rules & boot/resume automation
KBLIGHT_RULES="/etc/udev/rules.d/99-kblight.rules"
if [ ! -f "$KBLIGHT_RULES" ]; then
    cat << "EOF" > "$KBLIGHT_RULES"
# Lenovo IdeaPad Gaming & Legion ITE 8295 / 8176 Keyboard RGB controller
SUBSYSTEM=="usb", ATTR{idVendor}=="048d", ATTR{idProduct}=="c963", MODE="0666", TAG+="uaccess"
SUBSYSTEM=="usb", ATTR{idVendor}=="048d", ATTR{idProduct}=="c966", MODE="0666", TAG+="uaccess"
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="048d", ATTRS{idProduct}=="c963", MODE="0666", TAG+="uaccess"
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="048d", ATTRS{idProduct}=="c966", MODE="0666", TAG+="uaccess"
EOF
    udevadm control --reload-rules && udevadm trigger 2>/dev/null || true
fi

LEGIONAURA_SERVICE="/etc/systemd/system/legionaura.service"
cat << "EOF" > "$LEGIONAURA_SERVICE"
[Unit]
Description=Set Lenovo Legion Keyboard RGB Lighting
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/bin/legionaura wave ltr --speed 4 --brightness 2
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload && systemctl enable legionaura.service 2>/dev/null || true

LEGIONAURA_SLEEP="/usr/lib/systemd/system-sleep/legionaura"
cat << "EOF" > "$LEGIONAURA_SLEEP"
#!/bin/sh
case "$1" in
    post)
        /usr/bin/legionaura wave ltr --speed 4 --brightness 2
        ;;
esac
EOF
chmod +x "$LEGIONAURA_SLEEP"

# 16. Caelestia Fan notification icons & binary
if [ -n "$REPO_SRC" ]; then
    if [ -d "$REPO_SRC/custom/icons/fan" ]; then
        mkdir -p /usr/local/share/caelestia-fan/icons
        cp -f "$REPO_SRC/custom/icons/fan/"*.svg /usr/local/share/caelestia-fan/icons/
    fi
    if [ -f "$REPO_SRC/custom/bin/caelestia-fan" ]; then
        cp -f "$REPO_SRC/custom/bin/caelestia-fan" /usr/local/bin/caelestia-fan
        chmod 755 /usr/local/bin/caelestia-fan
    fi
fi

# 17. Caelestia Display & Projector Manager binary
if [ -n "$REPO_SRC" ]; then
    if [ -f "$REPO_SRC/custom/bin/caelestia-display" ]; then
        cp -f "$REPO_SRC/custom/bin/caelestia-display" /usr/local/bin/caelestia-display
        chmod 755 /usr/local/bin/caelestia-display
    fi
fi

exit 0

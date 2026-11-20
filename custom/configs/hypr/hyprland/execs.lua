local vars = require("variables")
local fn   = require("utils.functions")

hl.on("hyprland.start", function()
    -- Keyring and auth
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")

    -- Clipboard history (wiped on startup for privacy)
    hl.exec_cmd("wl-copy --clear && rm -f \"${XDG_CACHE_HOME:-$HOME/.cache}/cliphist/db\" && cliphist wipe")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")

    -- Auto delete trash 30 days old
    hl.exec_cmd("trash-empty 30")

    -- Cursors
    hl.exec_cmd("hyprctl setcursor " .. vars.cursorTheme .. " " .. vars.cursorSize)
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-theme " .. vars.cursorTheme)
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-size " .. vars.cursorSize)

    -- Location provider and night light (respect saved location toggle state)
    hl.exec_cmd('if [ "$(gsettings get org.gnome.system.location enabled 2>/dev/null)" = "true" ]; then /usr/lib/geoclue-2.0/demos/agent; fi')
    hl.exec_cmd("sleep 1 && gammastep")

    -- Forward bluetooth media commands to MPRIS
    hl.exec_cmd("mpris-proxy")

    -- Keyboard RGB lighting (Lenovo Legion)
    hl.exec_cmd("legionaura wave ltr --speed 4 --brightness 2")

    -- Audio DSP effects service (EasyEffects - background/tray only, inactive until manually enabled)
    hl.exec_cmd('kwriteconfig6 --file "$HOME/.config/easyeffects/db/easyeffectsrc" --group EffectsPipelines --key bypass --type bool true && sleep 2 && easyeffects --service-mode --hide-window')

    -- Start shell
    hl.exec_cmd("caelestia shell -d")
    hl.exec_cmd("sleep 2 && caelestia shell idleInhibitor enable")

    -- Automatic Dark/Light mode switcher based on BIOS/system clock
    hl.exec_cmd("sleep 3 && caelestia-theme-auto --startup")
end)

-- Resizer listeners
local function apply_resizer_rules(win)
    local float_center = {
        hl.dsp.window.float({ action = "on", window = win }),
        hl.dsp.window.center({ window = win }),
    }
    local pip_actions = fn.move_actions(win) or {}

    -- Bitwarden
    fn.resizer(win, "Bitwarden", 20, 54, float_center, true, "class")                                       -- Native app
    fn.resizer(win, "^Extension: %(Bitwarden Password Manager%) %- Bitwarden", 20, 54, float_center, false) -- Firefox
    fn.resizer(win, "nngceckbapebfimnlniiiahkandclblb", 20, 54, float_center, true, "class")                -- Chromium

    -- Picture in picture
    fn.resizer(win, "Picture[- ]in[- ][Pp]icture", 0, 0, pip_actions, false)
end

hl.on("window.title", apply_resizer_rules)
hl.on("window.open", apply_resizer_rules)

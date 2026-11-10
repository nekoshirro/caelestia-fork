hl.on("hyprland.start", function()
    hl.exec_cmd("caelestia shell idleInhibitor enable")
    hl.exec_cmd("sleep 2 && protonvpn-app --start-minimized")
    hl.exec_cmd("sleep 2 && misterdownloadmanager /startup")
    hl.exec_cmd("caelestia-livewall restore")
    hl.exec_cmd("systemctl --user start filee.service")
end)

hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("caelestia-livewall menu"))

hl.window_rule({
    workspace = "special:communication",
    match = { class = "zapfast" },
})

-- Filee Donut (radial menu at cursor)
hl.window_rule({
    match       = { title = "^(Filee Donut)$" },
    float       = true,
    move        = "(cursor_x-window_w*0.5) (cursor_y-window_h*0.5)",
    border_size = 0,
    no_shadow   = true,
    no_blur     = true,
    opaque      = true,
    no_anim     = true,
})

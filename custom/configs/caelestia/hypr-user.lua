hl.on("hyprland.start", function()
    hl.exec_cmd("caelestia shell idleInhibitor enable")
    hl.exec_cmd("systemctl --user start misterdownloadmanager.service")
    hl.exec_cmd("caelestia-livewall restore")
    hl.exec_cmd("systemctl --user start filee.service")
end)

hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("caelestia-livewall menu"))

hl.window_rule({
    workspace = "special:communication",
    match = { class = "zapfast" },
})

-- Mister Download Manager: float & center all download popups/dialogs, keep main window tiled
hl.window_rule({
    match  = { class = "^(misterdownloadmanager)$" },
    float  = true,
    center = true,
})

hl.window_rule({
    match = { class = "^(misterdownloadmanager)$", title = "^Mister Download Manager.*" },
    float = false,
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

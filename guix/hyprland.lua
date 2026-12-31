-- SPDX-License-Identifier: GPL-3.0-or-later
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
hl.config({
    general = {
        layout = "dwindle", gaps_in = 5, gaps_out = 10, border_size = 3,
        resize_on_border = true,
        col = { active_border = "rgba(bd93f9ff)", inactive_border = "rgba(694b8aff)" }
    },
    decoration = { rounding = 10 },
    dwindle = { preserve_split = true },
    input = { follow_mouse = 1, touchpad = { tap_to_click = true } },
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true }
})
hl.on("hyprland.start", function()
    hl.exec_cmd('sh "$HOME/.config/hypr/start-desktop"')
end)

local d = hl.dsp
local function bind(key, action) hl.bind("SUPER + " .. key, action) end
bind("Return", d.exec_cmd('sh "$HOME/.config/quickshell/control.sh" kitty'))
bind("A", d.exec_cmd("fuzzel"))
bind("E", d.exec_cmd("thunar"))
bind("B", d.exec_cmd("helium"))
bind("L", d.exec_cmd("swaylock -c 282a36"))
bind("Q", d.window.close())
hl.bind("ALT + Return", d.window.fullscreen({ mode = "fullscreen" }))
bind("W", d.window.float({ action = "toggle" }))
bind("SHIFT + C", d.exec_cmd("hyprctl reload"))
bind("SHIFT + E", d.exit())
hl.bind("SUPER + mouse:272", d.window.drag(), { mouse = true })
bind("mouse_up", d.focus({ workspace = "e-1" }))
bind("mouse_down", d.focus({ workspace = "e+1" }))
hl.bind("SUPER + mouse:273", d.window.resize(), { mouse = true })
for key, direction in pairs({
    Left = "left", Down = "down", Up = "up", Right = "right",
    J = "left", K = "down", U = "up", semicolon = "right"
}) do
    bind(key, d.focus({ direction = direction }))
    bind("SHIFT + " .. key, d.window.move({ direction = direction }))
end
for i = 1, 10 do
    bind(tostring(i % 10), d.focus({ workspace = i }))
    bind("SHIFT + " .. (i % 10), d.window.move({ workspace = i }))
end
for key, command in pairs({
    XF86AudioRaiseVolume = "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 10%+",
    XF86AudioLowerVolume = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%-",
    XF86AudioMute = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
    XF86AudioMicMute = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle",
    XF86MonBrightnessUp = "brightnessctl -c backlight -n 1 set +10%",
    XF86MonBrightnessDown = "brightnessctl -c backlight -n 1 set 10%-"
}) do
    hl.bind(key, d.exec_cmd(command), { repeating = not key:find("Mute") })
end
hl.bind("Print", d.exec_cmd("grim - | wl-copy -t image/png"))
hl.bind("SHIFT + Print", d.exec_cmd('area=$(slurp) && grim -g "$area" - | wl-copy -t image/png'))

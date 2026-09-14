-- See https://wiki.hypr.land/configuring/core/binds/
--
-- Atalhos de interface chamam o DankMaterialShell por IPC (`dms ipc call
-- <alvo> <metodo>`). Lista de alvos: `dms ipc call` sem argumentos, ou
-- https://danklinux.com/docs/1.5/dankmaterialshell/keybinds-ipc

local programs = require("programs")
local mainMod = programs.mainMod

-- Apps
hl.bind(mainMod .. " + T",         hl.dsp.exec_cmd(programs.terminal))
hl.bind(mainMod .. " + B",         hl.dsp.exec_cmd(programs.browser))
hl.bind(mainMod .. " + E",         hl.dsp.exec_cmd(programs.fileManager))
hl.bind(mainMod .. " + N",         hl.dsp.exec_cmd(programs.notes))
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd(programs.quickNotes))

-- DankMaterialShell
hl.bind(mainMod .. " + SPACE",     hl.dsp.exec_cmd(programs.menu))
hl.bind(mainMod .. " + C",         hl.dsp.exec_cmd("dms ipc call clipboard toggle"))
hl.bind(mainMod .. " + P",         hl.dsp.exec_cmd("dms ipc call color-picker toggle"))
hl.bind(mainMod .. " + ESCAPE",    hl.dsp.exec_cmd("dms ipc call powermenu toggle"))
hl.bind(mainMod .. " + L",         hl.dsp.exec_cmd("dms ipc call lock lock"))
hl.bind(mainMod .. " + ALT + N",   hl.dsp.exec_cmd("dms ipc call notifications toggle"))
hl.bind(mainMod .. " + M",         hl.dsp.exec_cmd("dms ipc call processlist focusOrToggle"))
hl.bind(mainMod .. " + comma",     hl.dsp.exec_cmd("dms ipc call settings focusOrToggle"))
-- Antes recarregava a waybar; agora reinicia o shell inteiro.
hl.bind(mainMod .. " + R",         hl.dsp.exec_cmd("dms restart"))

-- Bloqueio de sites no /etc/hosts. Tambem existe como widget da barra (plugin
-- toggleHosts); o atalho garante o acesso mesmo sem o widget adicionado.
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.exec_cmd([[pkexec "$HOME/.myscripts/hosts/toggle_hosts.sh"]]))

-- Screenshot: o DMS so tira print no niri, entao continua o script do rofi
-- (grim + slurp + swappy).
hl.bind("Print",         hl.dsp.exec_cmd("~/.config/rofi/screenshot/type-1/screenshot.sh"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("~/.config/rofi/screenshot/type-1/screenshot.sh area"))

-- Janelas
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging.
-- { mouse = true } e o equivalente ao antigo bindm; sem ele o bind nao arrasta.
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Volume e brilho pelo DMS, que mostra o OSD na tela.
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("dms ipc call audio increment 5"),      { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("dms ipc call audio decrement 5"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("dms ipc call audio mute"),             { locked = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("dms ipc call audio micmute"),          { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("dms ipc call brightness increment 5"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("dms ipc call brightness decrement 5"), { locked = true, repeating = true })

-- Midia
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("dms ipc call mpris next"),      { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("dms ipc call mpris playPause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("dms ipc call mpris playPause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("dms ipc call mpris previous"),  { locked = true })

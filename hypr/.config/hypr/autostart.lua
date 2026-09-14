-- See https://wiki.hypr.land/configuring/core/autostart/
--
-- Equivalente ao antigo exec-once: roda uma vez, quando o Hyprland inicia.

hl.on("hyprland.start", function()
    hl.exec_cmd("waybar")
    hl.exec_cmd("dunst")
    hl.exec_cmd("wl-paste --type text --watch cliphist store -max-items 500")
    hl.exec_cmd("wl-paste --type image --watch cliphist store -max-items 500")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    hl.exec_cmd("hyprsunset")

    -- corectrl so e instalado em desktop com GPU AMD (ver PKG_GPU_TUNING_AMD); o
    -- teste evita um erro de startup em notebook ou em maquina Intel/NVIDIA.
    hl.exec_cmd("sh -c 'command -v corectrl >/dev/null && corectrl --minimize-systray'")

    -- Vigia a remocao de monitor com a tampa fechada (ver monitor-guard.sh).
    -- Em desktop o script sai imediatamente, por nao haver painel interno.
    hl.exec_cmd("~/.myscripts/hypr/monitor-guard.sh")
end)

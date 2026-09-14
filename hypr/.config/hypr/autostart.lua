-- See https://wiki.hypr.land/configuring/core/autostart/
--
-- Equivalente ao antigo exec-once: roda uma vez, quando o Hyprland inicia.

hl.on("hyprland.start", function()
    -- DankMaterialShell: barra, notificacoes, lock e idle (tempos separados
    -- para bateria e tomada), launcher, clipboard, agente de polkit e wallpaper,
    -- tudo num processo so. Substitui waybar, dunst, hypridle, hyprlock,
    -- hyprpaper, cliphist e polkit-gnome.
    hl.exec_cmd("dms run")

    -- Mantido fora do DMS: o modo noturno do DMS tem so dois niveis (dia/noite),
    -- e o hyprsunset.conf usa tres degraus por horario.
    hl.exec_cmd("hyprsunset")

    -- corectrl so e instalado em desktop com GPU AMD (ver PKG_GPU_TUNING_AMD); o
    -- teste evita um erro de startup em notebook ou em maquina Intel/NVIDIA.
    hl.exec_cmd("sh -c 'command -v corectrl >/dev/null && corectrl --minimize-systray'")

    -- Vigia a remocao de monitor com a tampa fechada (ver monitor-guard.sh).
    -- Em desktop o script sai imediatamente, por nao haver painel interno.
    hl.exec_cmd("~/.myscripts/hypr/monitor-guard.sh")
end)

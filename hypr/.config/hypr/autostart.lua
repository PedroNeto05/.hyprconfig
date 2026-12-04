-- See https://wiki.hypr.land/configuring/core/autostart/
-- Equivalente ao antigo exec-once: roda uma unica vez, quando o Hyprland sobe
-- (nao a cada reload da config).

local startup = {
    "waybar",
    "dunst",
    "wl-paste --type text --watch cliphist -max-items 500 store",
    "wl-paste --type image --watch cliphist -max-items 500 store",
    "hyprpaper",
    "hypridle",
    "hyprsunset",

    -- O processo do Hyprland fica fora do session-N.scope do logind, entao o que
    -- ele lanca "nao tem sessao" e o agente polkit morre com "No session for
    -- pid". Rodar numa scope do systemd --user resolve (o polkit acha a sessao
    -- grafica do usuario). O corectrl precisa disso pelo mesmo motivo: o helper
    -- dele autentica via polkit ("Cannot start helper").
    "systemd-run --user --scope --quiet --unit=polkit-gnome-agent /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1",

    -- corectrl so e instalado em desktop com GPU AMD (ver PKG_GPU_TUNING_AMD); o
    -- teste evita um erro de startup em notebook ou em maquina Intel/NVIDIA.
    "sh -c 'command -v corectrl >/dev/null && exec systemd-run --user --scope --quiet --unit=corectrl corectrl --minimize-systray'",

    -- Pendrive / HD externo na bandeja da waybar, com menu para abrir e ejetar.
    -- O icone so existe enquanto houver dispositivo conectado.
    "~/.config/waybar/scripts/removable-media.py",

    -- Vigia a remocao de monitor com a tampa fechada (ver monitor-guard.sh).
    -- Em desktop o script sai imediatamente, por nao haver painel interno.
    "~/.myscripts/hypr/monitor-guard.sh",

    -- Daemon do ditado por voz (ver modules/post/04_voxtype.sh). Sobe aqui e nao
    -- pela unit systemd do pacote: sem uwsm o graphical-session.target nunca fica
    -- ativo, e o daemon precisa herdar WAYLAND_DISPLAY (wtype) e
    -- HYPRLAND_INSTANCE_SIGNATURE (hyprctl).
    -- O sleep e proposital: o daemon le o modelo large-v3-turbo (1,6 GB) e sobe
    -- pra VRAM ao iniciar, saturando o SSD por ~20 s logo apos o login; nesse
    -- intervalo kitty/browser/nautilus ficavam travados esperando disco. O
    -- escalonador e mq-deadline (ignora ionice), entao a saida e adiar.
    -- GGML_VK_VISIBLE_DEVICES=1: o whisper usa o device Vulkan 0 por padrao, que
    -- aqui e a Intel UHD (integrada); o 1 e a RTX 3050. Na Intel a transcricao
    -- ficava ~10x mais lenta. Conferir a ordem com `vulkaninfo --summary`.
    -- So vale com NVIDIA (vendor 0x10de) presente: no desktop com uma unica placa
    -- (RX 580) o device 1 nao existe e o padrao ja e a placa certa.
    "sh -c 'command -v voxtype >/dev/null || exit 0; sleep 45; grep -qs 0x10de /sys/bus/pci/devices/*/vendor && export GGML_VK_VISIBLE_DEVICES=1; exec voxtype -q daemon'",
}

hl.on("hyprland.start", function()
    for _, cmd in ipairs(startup) do
        hl.exec_cmd(cmd)
    end
end)

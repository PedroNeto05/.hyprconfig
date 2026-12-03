-- See https://wiki.hypr.land/configuring/core/environment-variables/

-- Cursor Wayland (Hyprcursor)
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_SIZE", "20")

-- Cursor XWayland / GTK
hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "20")

-- Desktop/session info
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- GTK backend
hl.env("GDK_BACKEND", "wayland,x11,*")

-- Qt
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
-- hl.env("QT_STYLE_OVERRIDE", "kvantum")

-- GTK / Libadwaita
hl.env("GTK_APPLICATION_PREFER_DARK_THEME", "1")
hl.env("GTK_APPEARANCE_PREFERENCE", "dark")

-- --- GPUs ---------------------------------------------------------------------
-- Detectado em tempo de execucao, sem nada fixo por maquina:
--
--  * So NVIDIA (desktop): variaveis que a NVIDIA precisa no Wayland.
--  * Hibrida (iGPU + dGPU, notebook gamer): a sessao roda na iGPU que liga o
--    painel (boot_vga=1). Em muitos notebooks (ex.: Acer Nitro 5) a HDMI sai
--    direto da dGPU; o Hyprland so enxerga monitor de uma placa que esteja no
--    AQ_DRM_DEVICES. Entao toda placa secundaria com saida externa (HDMI/DP/DVI)
--    entra na lista, depois da iGPU: plugar o monitor funciona a qualquer hora.
--    A iGPU continua renderizando; a dGPU so faz a saida da HDMI.
--    Preferir bateria a plug-and-play: crie ~/.config/hypr/igpu-only e a dGPU
--    so entra se ja houver monitor ligado nela no login (sem monitor o
--    Hyprland nem abre a placa e ela dorme com certeza).
--    Apps escolhidos rodam na dGPU com `prime-run <app>` (pacote nvidia-prime).
--  * Placa unica AMD/Intel: nada a fazer.
--
-- AQ_DRM_DEVICES so vale na subida do Hyprland, entao num reload (ja definida)
-- nada e refeito: evita acordar a dGPU a cada vez que a config e salva.
local NVIDIA = "0x10de"

local function read_line(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local v = f:read("*l")
    f:close()
    return v
end

-- Placas DRM com dispositivo PCI (o simpledrm do boot nao tem "vendor").
local function drm_cards()
    local cards = {}
    for n = 0, 15 do
        local sys = "card" .. n
        local vendor = read_line("/sys/class/drm/" .. sys .. "/device/vendor")
        if vendor then
            table.insert(cards, {
                sys    = sys,
                dev    = "/dev/dri/" .. sys,
                vendor = vendor,
                boot   = read_line("/sys/class/drm/" .. sys .. "/device/boot_vga") == "1",
            })
        end
    end
    return cards
end

-- Conectores externos da placa (HDMI, DP, DVI, VGA; nao eDP/LVDS/DSI).
-- only_connected = so os que tem monitor ligado agora.
local function has_external_output(card, only_connected)
    local p = io.popen("ls -1 /sys/class/drm/ 2>/dev/null")
    if not p then return false end
    local found = false
    for name in p:lines() do
        local conn = name:match("^" .. card.sys .. "%-(.+)$")
        if conn and not conn:match("^eDP") and not conn:match("^LVDS") and not conn:match("^DSI")
            and not conn:match("^Writeback")
            and (not only_connected
                 or read_line("/sys/class/drm/" .. name .. "/status") == "connected") then
            found = true
        end
    end
    p:close()
    return found
end

local function file_exists(path)
    local f = io.open(path, "r")
    if f then f:close() return true end
    return false
end

local function nvidia_env()
    hl.env("LIBVA_DRIVER_NAME", "nvidia")
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
    hl.env("NVD_BACKEND", "direct")
end

if os.getenv("AQ_DRM_DEVICES") == nil then
    local cards = drm_cards()

    if #cards == 1 and cards[1].vendor == NVIDIA then
        nvidia_env()
    elseif #cards >= 2 then
        local primary
        for _, c in ipairs(cards) do
            if c.boot then primary = c end
        end
        if not primary then
            for _, c in ipairs(cards) do
                if c.vendor ~= NVIDIA then primary = c; break end
            end
        end
        primary = primary or cards[1]

        if primary.vendor == NVIDIA then
            -- Painel ligado na NVIDIA (MUX em modo dGPU): ela e a GPU principal.
            nvidia_env()
        else
            local igpu_only = file_exists((os.getenv("HOME") or "") .. "/.config/hypr/igpu-only")
            local devs = { primary.dev }
            for _, c in ipairs(cards) do
                if c ~= primary and has_external_output(c, igpu_only) then
                    table.insert(devs, c.dev)
                end
            end
            hl.env("AQ_DRM_DEVICES", table.concat(devs, ":"))
            -- Ditado por voz: carrega o modelo na GPU so durante a transcricao,
            -- para a dGPU poder dormir entre um uso e outro.
            hl.env("VOXTYPE_GPU_ISOLATION", "true")
        end
    end
end

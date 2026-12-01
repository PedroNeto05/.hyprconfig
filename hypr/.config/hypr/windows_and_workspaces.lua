-- See https://wiki.hypr.land/configuring/core/rules/

hl.window_rule({
    -- Ignora pedidos de maximizar de todos os apps.
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

hl.window_rule({
    -- Corrige problemas de arrastar no XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

-- O Wine abre Browser/Comments do Fusion como janelas independentes, sem
-- herdar a workspace da janela principal. Isso ocorre tambem durante comandos
-- MCP executados enquanto outra workspace esta ativa.
local syncing_fusion_panels = false

local function is_fusion_window(window)
    return window and window.class:lower() == "fusion360.exe"
end

local function is_fusion_main(window)
    return is_fusion_window(window)
        and window.title:find("Autodesk Fusion", 1, true) ~= nil
end

local function sync_fusion_panels()
    if syncing_fusion_panels then return end
    syncing_fusion_panels = true

    local windows = hl.get_windows()
    local owners = {}
    for _, window in ipairs(windows) do
        if is_fusion_main(window) and window.mapped and window.workspace then
            owners[window.pid] = window
        end
    end

    for _, window in ipairs(windows) do
        local owner = owners[window.pid]
        if is_fusion_window(window) and window.floating
            and not is_fusion_main(window) and owner and window.workspace
            and window.workspace.addressable_name ~= owner.workspace.addressable_name then
            hl.dispatch(hl.dsp.window.move({
                window = window,
                workspace = owner.workspace.addressable_name,
                follow = false,
            }))
        end
    end

    syncing_fusion_panels = false
end

for _, event in ipairs({ "window.open", "window.title", "window.move_to_workspace" }) do
    hl.on(event, function(window)
        if is_fusion_window(window) then sync_fusion_panels() end
    end)
end

hl.on("config.reloaded", sync_fusion_panels)

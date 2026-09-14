-- Programas e modificador usados pelos binds.
--
-- Em Lua, `local` so e visivel dentro do proprio arquivo (no hyprlang, $variavel
-- valia para todos os arquivos com source). Por isso este modulo devolve uma
-- tabela e quem precisa faz: local programs = require("programs")

local M = {}

M.mainMod = "SUPER" -- tecla "Windows" como modificador principal

M.terminal = "kitty"
M.fileManager = "nautilus"
M.menu = "~/.config/rofi/launchers/type-2/launcher.sh"
M.browser = "zen-browser || flatpak run app.zen_browser.zen || firefox"
M.notes = "obsidian || flatpak run md.obsidian.Obsidian"

-- String longa [[...]] para nao precisar escapar as aspas: o $(date) e o $URI
-- sao expandidos pelo shell na hora do bind, nao pelo Lua.
M.quickNotes = [[sh -c 'URI="obsidian://new?vault=notes&file=quicknotes/$(date +%Y-%m-%d_%H-%M-%S)"; obsidian "$URI" || flatpak run md.obsidian.Obsidian "$URI"']]

return M

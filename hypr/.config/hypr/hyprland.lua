-- Ponto de entrada da config do Hyprland (formato Lua, Hyprland 0.55+).
--
-- Este arquivo so despacha para os arquivos de topico no mesmo diretorio:
-- edite o topico, nao este arquivo. O diretorio da config ja esta no
-- package.path do Lua, entao require("monitor") carrega monitor.lua.
--
-- Se hyprland.lua existe, o Hyprland o carrega no lugar do hyprland.conf.
-- Essa escolha e feita so na inicializacao: trocar de formato exige reiniciar
-- a sessao.

require("monitor")
require("autostart")
require("environment")
require("permissions")
require("look_and_feel")
require("input")
require("keybinds")
require("windows_and_workspaces")

-- Carregado por ultimo. Em desktop as regras daqui nao casam com nenhum
-- dispositivo (sem "Lid Switch", sem teclas XF86Kbd*).
require("laptop")

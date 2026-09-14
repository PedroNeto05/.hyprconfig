import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

// Substitui o antigo modulo custom/toggle_hosts da waybar.
//
// O estado vem do proprio /etc/hosts (presenca do marcador do bloco), entao o
// widget continua certo mesmo quando o bloqueio e alternado pelo atalho
// SUPER+SHIFT+H em vez do clique.
PluginComponent {
    id: root

    readonly property string marker: "# === SCRIPT BLOCK START ==="
    property bool blocked: false

    function refresh() {
        Proc.runCommand("toggleHosts.status",
            ["sh", "-c", "grep -qF '" + root.marker + "' /etc/hosts && echo blocked || echo free"],
            (stdout, exitCode) => {
                root.blocked = stdout.trim() === "blocked";
            });
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    horizontalBarPill: Component {
        DankIcon {
            name: root.blocked ? "block" : "public"
            size: Theme.iconSize
            color: root.blocked ? Theme.primary : Theme.surfaceText
        }
    }

    verticalBarPill: Component {
        DankIcon {
            name: root.blocked ? "block" : "public"
            size: Theme.iconSize
            color: root.blocked ? Theme.primary : Theme.surfaceText
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    // O script edita /etc/hosts, por isso roda via pkexec (o agente de polkit do
    // DMS pede a senha). O $HOME e expandido pelo sh.
    pillClickAction: () => {
        Proc.runCommand("toggleHosts.toggle",
            ["sh", "-c", "pkexec \"$HOME/.myscripts/hosts/toggle_hosts.sh\""],
            (stdout, exitCode) => root.refresh());
    }
}

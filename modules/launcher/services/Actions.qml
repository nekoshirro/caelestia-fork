pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.services
import qs.utils
import qs.modules.launcher

Searcher {
    id: root

    property bool fanOpen: false
    property bool presentationOpen: false
    property bool systemAppsOpen: false

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: {
            const enableDangerous = GlobalConfig.launcher.enableDangerousActions;
            const baseActions = GlobalConfig.launcher.actions.values.filter(a =>
                a.enabled
                && (enableDangerous || !a.dangerous)
                && (!a.name || (!a.name.toLowerCase().includes("fan") && !a.name.toLowerCase().includes("presentation") && !a.name.toLowerCase().includes("project") && !a.name.toLowerCase().includes("systemapps")))
                && (!a.command || (!a.command.some(c => c.toLowerCase().includes("fan")) && !a.command.some(c => c.toLowerCase().includes("caelestia-display")) && !a.command.some(c => c.toLowerCase().includes("opensystemapps"))))
            );
            return [
                ...baseActions,
                {
                    name: "Fan",
                    description: "Thermal & fan mode slider",
                    icon: "mode_fan",
                    command: ["openFan"],
                    enabled: true,
                    dangerous: false
                },
                {
                    name: "Presentation",
                    description: "Display & presentation mode slider",
                    icon: "present_to_all",
                    command: ["openPresentation"],
                    enabled: true,
                    dangerous: false
                },
                {
                    name: "Systemapps",
                    description: "System & diagnostic utilities",
                    icon: "build",
                    command: ["openSystemApps"],
                    enabled: true,
                    dangerous: false
                }
            ];
        }

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "openFan") {
                root.fanOpen = true;
                list.search.text = `${GlobalConfig.launcher.actionPrefix}fan `;
            } else if (command[0] === "openPresentation") {
                root.presentationOpen = true;
                list.search.text = `${GlobalConfig.launcher.actionPrefix}presentation `;
            } else if (command[0] === "openSystemApps") {
                root.systemAppsOpen = true;
                list.search.text = `${GlobalConfig.launcher.actionPrefix}systemapps `;
            } else if (command[0] === "autocomplete" && command.length > 1) {
                list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "setMode" && command.length > 1) {
                list.screenState.launcher = false;
                Colours.setMode(command[1]);
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}

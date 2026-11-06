pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n

Singleton {
    id: root

    property bool active: false
    property bool inProgress: false

    function checkActive(): void {
        checkProc.running = true;
    }

    function toggle(): void {
        if (inProgress)
            return;
        inProgress = true;
        if (active) {
            downProc.running = true;
        } else {
            upProc.running = true;
        }
    }

    function enable(): void {
        if (!active)
            toggle();
    }

    function disable(): void {
        if (active)
            toggle();
    }

    IpcHandler {
        target: "hotspot"

        function isEnabled(): bool {
            return root.active;
        }

        function enable(): void {
            root.enable();
        }

        function disable(): void {
            root.disable();
        }

        function toggle(): void {
            root.toggle();
        }
    }

    Process {
        id: checkProc

        command: ["nmcli", "-t", "-f", "NAME", "connection", "show", "--active"]
        stdout: StdioCollector {
            onStreamFinished: {
                const conns = text.trim().split("\n");
                root.active = conns.includes("Hotspot");
            }
        }
    }

    Process {
        id: upProc

        command: ["caelestia-hotspot", "on"]
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0) {
                Toaster.toast(Tr.tr("Hotspot enabled"), Tr.tr("SSID: Lenovo IdeaPad Gaming 3"), "wifi_tethering");
            } else {
                Toaster.toast(Tr.tr("Hotspot error"), Tr.tr("Failed to start Wi-Fi hotspot"), "wifi_tethering_off", Toast.Error);
            }
        }
    }

    Process {
        id: downProc

        command: ["caelestia-hotspot", "off"]
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0) {
                Toaster.toast(Tr.tr("Hotspot disabled"), Tr.tr("Wi-Fi connection restored"), "wifi_tethering_off");
            } else {
                Toaster.toast(Tr.tr("Hotspot error"), Tr.tr("Failed to stop Wi-Fi hotspot"), "wifi_tethering_off", Toast.Warning);
            }
        }
    }

    Process {
        id: monitorProc

        running: true
        command: ["nmcli", "monitor"]
        environment: ({
            LANG: "C.UTF-8",
            LC_ALL: "C.UTF-8"
        })
        stdout: SplitParser {
            onRead: root.checkActive()
        }
        onExited: monitorRestartTimer.start()
    }

    Timer {
        id: monitorRestartTimer

        interval: 2000
        onTriggered: monitorProc.running = true
    }

    Component.onCompleted: {
        checkActive();
    }
}

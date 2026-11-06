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
    property string ssid: "Lenovo IdeaPad Gaming 3"
    property string password: "archlinuxbyhafidz"
    property string security: "WPA3 Transition"

    function checkActive(): void {
        if (!checkProc.running)
            checkProc.running = true;
    }

    function refreshConfig(): void {
        if (!configProc.running)
            configProc.running = true;
    }

    function openGui(): void {
        Quickshell.execDetached(["caelestia-hotspot", "gui"]);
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

        function getSsid(): string {
            return root.ssid;
        }

        function getPassword(): string {
            return root.password;
        }

        function getSecurity(): string {
            return root.security;
        }
    }

    Process {
        id: checkProc

        command: ["caelestia-hotspot", "status"]
        onExited: exitCode => {
            root.active = (exitCode === 0);
        }
    }

    Process {
        id: configProc

        command: ["caelestia-hotspot", "get-config"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("\t");
                if (parts.length >= 2) {
                    root.ssid = parts[0];
                    root.password = parts[1];
                    if (parts.length >= 3) {
                        root.security = parts[2];
                    }
                }
            }
        }
    }

    Process {
        id: upProc

        command: ["caelestia-hotspot", "on"]
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            root.refreshConfig();
            if (exitCode === 0) {
                Toaster.toast(Tr.tr("Hotspot enabled"), Tr.tr("SSID: %1").arg(root.ssid), "wifi_tethering");
            } else {
                Toaster.toast(Tr.tr("Hotspot failed"), Tr.tr("Could not start tethering (Wi-Fi intact)"), "wifi_tethering_off", Toast.Error);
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
                Toaster.toast(Tr.tr("Hotspot disabled"), Tr.tr("Hotspot turned off"), "wifi_tethering_off");
            } else {
                Toaster.toast(Tr.tr("Hotspot error"), Tr.tr("Failed to stop Wi-Fi hotspot"), "wifi_tethering_off", Toast.Warning);
            }
        }
    }

    Timer {
        id: pollTimer

        interval: 3000
        repeat: true
        running: true
        onTriggered: {
            root.checkActive();
            root.refreshConfig();
        }
    }

    Component.onCompleted: {
        checkActive();
        refreshConfig();
    }
}

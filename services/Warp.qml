pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n

Singleton {
    id: root

    property bool connected: false
    property bool inProgress: false

    function checkStatus(): void {
        if (!statusProc.running)
            statusProc.running = true;
    }

    function toggle(): void {
        if (inProgress)
            return;
        inProgress = true;
        if (connected)
            disconnectProc.running = true;
        else
            connectProc.running = true;
    }

    function enable(): void {
        if (!connected)
            toggle();
    }

    function disable(): void {
        if (connected)
            toggle();
    }

    IpcHandler {
        target: "warp"

        function isEnabled(): bool {
            return root.connected;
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
        id: statusProc

        command: ["/usr/bin/warp-cli", "status"]
        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8"
            })
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text;
                if (out.includes("Disconnected"))
                    root.connected = false;
                else if (out.includes("Connected"))
                    root.connected = true;
                else
                    root.connected = false;
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                root.connected = false;
        }
    }

    Process {
        id: connectProc

        command: ["/usr/local/bin/warp-cli", "connect"]
        onExited: exitCode => {
            root.inProgress = false;
            recheckTimer.restart();
            if (exitCode === 0) {
                root.connected = true;
                Toaster.toast(Tr.tr("WARP 1.1.1.1 connected"), Tr.tr("Cloudflare WARP tunnel active"), "assets/icons/warp.svg");
            } else {
                root.checkStatus();
                Toaster.toast(Tr.tr("WARP 1.1.1.1 failed"), Tr.tr("Could not connect to Cloudflare WARP"), "assets/icons/warp-outline.svg", Toast.Error);
            }
        }
    }

    Process {
        id: disconnectProc

        command: ["/usr/local/bin/warp-cli", "disconnect"]
        onExited: exitCode => {
            root.inProgress = false;
            recheckTimer.restart();
            if (exitCode === 0) {
                root.connected = false;
                Toaster.toast(Tr.tr("WARP 1.1.1.1 disconnected"), Tr.tr("Cloudflare WARP tunnel turned off"), "assets/icons/warp-outline.svg");
            } else {
                root.checkStatus();
                Toaster.toast(Tr.tr("WARP 1.1.1.1 error"), Tr.tr("Failed to disconnect Cloudflare WARP"), "assets/icons/warp-outline.svg", Toast.Warning);
            }
        }
    }

    Timer {
        id: recheckTimer

        interval: 1500
        repeat: false
        onTriggered: root.checkStatus()
    }

    Timer {
        interval: 4000
        repeat: true
        running: true
        onTriggered: root.checkStatus()
    }

    Component.onCompleted: checkStatus()
}

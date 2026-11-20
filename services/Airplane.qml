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
    property bool prevWifi: true
    property bool prevBluetooth: false

    function checkActive(): void {
        if (!checkProc.running)
            checkProc.running = true;
    }

    function toggle(): void {
        if (inProgress)
            return;
        inProgress = true;
        if (active) {
            offProc.command = ["sh", "-c", `
                if [ "${root.prevWifi ? "1" : "0"}" = "1" ]; then
                    rfkill unblock wifi 2>/dev/null || true
                    nmcli radio wifi on 2>/dev/null || true
                fi
                if [ "${root.prevBluetooth ? "1" : "0"}" = "1" ]; then
                    rfkill unblock bluetooth 2>/dev/null || true
                fi
                if [ "${root.prevWifi ? "1" : "0"}" = "0" ] && [ "${root.prevBluetooth ? "1" : "0"}" = "0" ]; then
                    rfkill unblock all 2>/dev/null || true
                    nmcli radio wifi on 2>/dev/null || true
                fi
            `];
            offProc.running = true;
        } else {
            root.prevWifi = Nmcli.wifiEnabled;
            onProc.running = true;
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
        target: "airplane"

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

        command: ["sh", "-c", "out=$(rfkill -n -o SOFT 2>/dev/null); [ -n \"$out\" ] && ! printf '%s\\n' \"$out\" | grep -qv '^blocked$'"]
        onExited: exitCode => {
            root.active = (exitCode === 0);
        }
    }

    Process {
        id: onProc

        command: ["sh", "-c", `
            bt_unblocked=0
            rfkill -n -o TYPE,SOFT 2>/dev/null | grep -q '^bluetooth[[:space:]]*unblocked' && bt_unblocked=1
            echo "BT:$bt_unblocked"
            if command -v caelestia-hotspot >/dev/null 2>&1 && caelestia-hotspot status >/dev/null 2>&1; then
                caelestia-hotspot off >/dev/null 2>&1 || true
            fi
            rfkill block all
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                root.prevBluetooth = text.includes("BT:1");
            }
        }
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0)
                Toaster.toast(Tr.tr("Airplane mode enabled"), Tr.tr("All wireless radios disabled"), "airplanemode_active");
            else
                Toaster.toast(Tr.tr("Airplane mode error"), Tr.tr("Failed to block wireless radios"), "airplanemode_inactive", Toast.Error);
        }
    }

    Process {
        id: offProc

        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0)
                Toaster.toast(Tr.tr("Airplane mode disabled"), Tr.tr("Wireless radios restored"), "airplanemode_inactive");
            else
                Toaster.toast(Tr.tr("Airplane mode error"), Tr.tr("Failed to restore wireless radios"), "airplanemode_active", Toast.Warning);
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: true
        onTriggered: root.checkActive()
    }

    Component.onCompleted: checkActive()
}

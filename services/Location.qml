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
        if (!checkProc.running)
            checkProc.running = true;
    }

    function toggle(): void {
        if (inProgress)
            return;
        inProgress = true;
        if (active)
            disableProc.running = true;
        else
            enableProc.running = true;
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
        target: "location"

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

        command: ["sh", "-c", "test \"$(gsettings get org.gnome.system.location enabled 2>/dev/null)\" = 'true' && ! systemctl is-enabled geoclue.service 2>/dev/null | grep -q '^masked'"]
        onExited: exitCode => {
            root.active = (exitCode === 0);
        }
    }

    Process {
        id: enableProc

        command: ["sh", "-c", "sudo systemctl unmask geoclue.service 2>/dev/null; sudo systemctl start geoclue.service && gsettings set org.gnome.system.location enabled true && (pgrep -f '/usr/lib/geoclue-2.0/demos/agent' >/dev/null 2>&1 || nohup /usr/lib/geoclue-2.0/demos/agent >/dev/null 2>&1 &)"]
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0)
                Toaster.toast(Tr.tr("Location enabled"), Tr.tr("GPS & GeoClue location services active"), "location_on");
            else
                Toaster.toast(Tr.tr("Location error"), Tr.tr("Failed to enable location services"), "location_off", Toast.Error);
        }
    }

    Process {
        id: disableProc

        command: ["sh", "-c", "gsettings set org.gnome.system.location enabled false; pkill -f '/usr/lib/geoclue-2.0/demos/agent' 2>/dev/null || true; sudo systemctl mask --now geoclue.service 2>/dev/null"]
        onExited: exitCode => {
            root.inProgress = false;
            root.checkActive();
            if (exitCode === 0)
                Toaster.toast(Tr.tr("Location disabled"), Tr.tr("Location services turned off"), "location_off");
            else
                Toaster.toast(Tr.tr("Location error"), Tr.tr("Failed to disable location services"), "location_off", Toast.Warning);
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: true
        onTriggered: root.checkActive()
    }

    Component.onCompleted: checkActive()
}

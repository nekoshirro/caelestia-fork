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
            if (!root.inProgress)
                root.active = (exitCode === 0);
        }
    }

    Process {
        id: enableProc

        command: ["sh", "-c", "sudo -n systemctl unmask geoclue.service >/dev/null 2>&1 || true; sudo -n systemctl start geoclue.service && gsettings set org.gnome.system.location enabled true && ([ ! -x /usr/lib/geoclue-2.0/demos/agent ] || pgrep -f '^/usr/lib/geoclue-2.0/demos/agent' >/dev/null 2>&1 || setsid -f /usr/lib/geoclue-2.0/demos/agent </dev/null >/dev/null 2>&1)"]
        onExited: exitCode => {
            root.inProgress = false;
            if (exitCode === 0) {
                root.active = true;
                Toaster.toast(Tr.tr("Location enabled"), Tr.tr("GPS & GeoClue location services active"), "location_on");
            } else {
                Toaster.toast(Tr.tr("Location error"), Tr.tr("Failed to enable location services"), "location_off", Toast.Error);
            }
            root.checkActive();
        }
    }

    Process {
        id: disableProc

        command: ["sh", "-c", "gsettings set org.gnome.system.location enabled false && (pkill -f '^/usr/lib/geoclue-2.0/demos/agent' 2>/dev/null || true) && sudo -n systemctl mask --now geoclue.service >/dev/null 2>&1"]
        onExited: exitCode => {
            root.inProgress = false;
            if (exitCode === 0) {
                root.active = false;
                Toaster.toast(Tr.tr("Location disabled"), Tr.tr("Location services turned off"), "location_off");
            } else {
                Toaster.toast(Tr.tr("Location error"), Tr.tr("Failed to disable location services"), "location_off", Toast.Warning);
            }
            root.checkActive();
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: true
        onTriggered: {
            if (!root.inProgress)
                root.checkActive();
        }
    }

    Component.onCompleted: checkActive()
}

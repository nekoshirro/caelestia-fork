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
    readonly property string presetName: "Loudness+Autogain"
    readonly property string maxSafeVolume: "0.85"

    function checkActive(): void {
        if (!checkProc.running)
            checkProc.running = true;
    }

    function toggle(): void {
        if (inProgress)
            return;
        inProgress = true;
        if (active)
            offProc.running = true;
        else
            onProc.running = true;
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
        target: "dolby"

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

        command: ["sh", "-c", "pgrep -x easyeffects >/dev/null 2>&1 && easyeffects -b 3 2>/dev/null | grep -qx '2'"]
        onExited: exitCode => {
            root.active = (exitCode === 0);
        }
    }

    Process {
        id: onProc

        // Soft-mute during DSP transition + cap full volume at 85% to prevent speaker pop/clipping
        command: ["sh", "-c", `
            if ! pgrep -x easyeffects >/dev/null 2>&1; then
                nohup easyeffects --service-mode --hide-window >/dev/null 2>&1 &
                for i in $(seq 1 30); do
                    easyeffects -b 3 >/dev/null 2>&1 && break
                    sleep 0.1
                done
            fi
            sink_info=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)
            vol=$(printf '%s' "$sink_info" | awk '{print $2}')
            muted=0
            printf '%s' "$sink_info" | grep -q 'MUTED' && muted=1
            target="$vol"
            if [ -n "$vol" ] && awk -v v="$vol" -v m="${root.maxSafeVolume}" 'BEGIN {exit !(v > m)}'; then
                target="${root.maxSafeVolume}"
            fi
            if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 2>/dev/null || true
            fi
            easyeffects -l "${root.presetName}" >/dev/null 2>&1
            easyeffects -b 2 >/dev/null 2>&1
            rc=$?
            sleep 0.12
            if [ "$muted" -eq 0 ] && [ -n "$target" ]; then
                s1=$(awk -v t="$target" 'BEGIN {printf "%.2f", t * 0.35}')
                s2=$(awk -v t="$target" 'BEGIN {printf "%.2f", t * 0.70}')
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$s1" 2>/dev/null || true
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 2>/dev/null || true
                sleep 0.04
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$s2" 2>/dev/null || true
                sleep 0.04
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$target" 2>/dev/null || true
            fi
            exit $rc
        `]
        onExited: exitCode => {
            root.inProgress = false;
            if (exitCode === 0) {
                root.active = true;
                Toaster.toast(Tr.tr("Dolby Atmos enabled"), Tr.tr("Spatial audio enhancement active"), "assets/icons/dolby.svg");
            } else {
                Toaster.toast(Tr.tr("Dolby Atmos error"), Tr.tr("Failed to enable Dolby Atmos"), "assets/icons/dolby.svg", Toast.Error);
            }
            root.checkActive();
        }
    }

    Process {
        id: offProc

        // Soft-mute and smooth ramp when bypassing DSP to avoid speaker pop
        command: ["sh", "-c", `
            sink_info=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)
            vol=$(printf '%s' "$sink_info" | awk '{print $2}')
            muted=0
            printf '%s' "$sink_info" | grep -q 'MUTED' && muted=1
            if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 2>/dev/null || true
            fi
            easyeffects -b 1 >/dev/null 2>&1
            rc=$?
            sleep 0.10
            if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                s1=$(awk -v t="$vol" 'BEGIN {printf "%.2f", t * 0.40}')
                s2=$(awk -v t="$vol" 'BEGIN {printf "%.2f", t * 0.75}')
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$s1" 2>/dev/null || true
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 2>/dev/null || true
                sleep 0.04
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$s2" 2>/dev/null || true
                sleep 0.04
                wpctl set-volume @DEFAULT_AUDIO_SINK@ "$vol" 2>/dev/null || true
            fi
            exit $rc
        `]
        onExited: exitCode => {
            root.inProgress = false;
            if (exitCode === 0) {
                root.active = false;
                Toaster.toast(Tr.tr("Dolby Atmos disabled"), Tr.tr("Spatial audio enhancement turned off"), "assets/icons/dolby.svg");
            } else {
                Toaster.toast(Tr.tr("Dolby Atmos error"), Tr.tr("Failed to disable Dolby Atmos"), "assets/icons/dolby.svg", Toast.Warning);
            }
            root.checkActive();
        }
    }

    Timer {
        interval: 4000
        repeat: true
        running: true
        onTriggered: root.checkActive()
    }

    Component.onCompleted: checkActive()
}

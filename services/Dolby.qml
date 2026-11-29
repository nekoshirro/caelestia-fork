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

        // Soft-mute, bypass Nahimic virtual sink during EasyEffects, and cap full volume at 85%
        command: ["sh", "-c", `
            if ! pgrep -x easyeffects >/dev/null 2>&1; then
                setsid -f easyeffects --service-mode --hide-window </dev/null >/dev/null 2>&1
                for i in $(seq 1 50); do
                    pw-dump 2>/dev/null | grep -q '"easyeffects_sink"' && break
                    sleep 0.1
                done
                sleep 0.5
            fi
            ids=$(python3 -c '
import json, subprocess
objs = json.loads(subprocess.check_output(["pw-dump"]))
def_name = ""
for o in objs:
    if o.get("type") == "PipeWire:Interface:Metadata":
        for m in o.get("metadata", []):
            if m.get("key") == "default.audio.sink":
                v = m.get("value", {})
                def_name = v.get("name", "") if isinstance(v, dict) else ""
alsa_id = nahimic_id = def_id = ""
for o in objs:
    props = o.get("info", {}).get("props", {})
    n = props.get("node.name", "")
    if n == "alsa_output.pci-0000_05_00.6.analog-stereo":
        alsa_id = str(o["id"])
    elif n == "nahimic_speakers_sink":
        nahimic_id = str(o["id"])
    if n and n == def_name:
        def_id = str(o["id"])
print(def_name, def_id, nahimic_id, alsa_id)
' 2>/dev/null || true)
            set -- $ids
            def_name="$1"; def_id="$2"; nahimic_id="$3"; alsa_id="$4"

            sink_info=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)
            vol=$(printf '%s' "$sink_info" | awk '{print $2}')
            muted=0
            printf '%s' "$sink_info" | grep -q 'MUTED' && muted=1
            target="$vol"
            if [ -n "$vol" ] && awk -v v="$vol" -v m="${root.maxSafeVolume}" 'BEGIN {exit !(v > m)}'; then
                target="${root.maxSafeVolume}"
            fi

            if [ "$def_name" = "nahimic_speakers_sink" ] && [ -n "$alsa_id" ] && [ -n "$nahimic_id" ]; then
                wpctl set-mute "$nahimic_id" 1 2>/dev/null || true
                wpctl set-mute "$alsa_id" 1 2>/dev/null || true
                wpctl set-default "$alsa_id" 2>/dev/null || true
                if [ -n "$target" ]; then
                    s1=$(awk -v t="$target" 'BEGIN {printf "%.2f", t * 0.35}')
                    s2=$(awk -v t="$target" 'BEGIN {printf "%.2f", t * 0.70}')
                    wpctl set-volume "$alsa_id" "$s1" 2>/dev/null || true
                fi
                timeout 3 easyeffects -l "${root.presetName}" >/dev/null 2>&1 || true
                timeout 3 easyeffects -b 2 >/dev/null 2>&1
                rc=$?
                sleep 0.15
                wpctl set-mute "$nahimic_id" 0 2>/dev/null || true
                if [ "$muted" -eq 0 ] && [ -n "$target" ]; then
                    wpctl set-mute "$alsa_id" 0 2>/dev/null || true
                    sleep 0.04
                    wpctl set-volume "$alsa_id" "$s2" 2>/dev/null || true
                    sleep 0.04
                    wpctl set-volume "$alsa_id" "$target" 2>/dev/null || true
                fi
                exit $rc
            fi

            if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 2>/dev/null || true
            fi
            timeout 3 easyeffects -l "${root.presetName}" >/dev/null 2>&1 || true
            timeout 3 easyeffects -b 2 >/dev/null 2>&1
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

        // Soft-mute, restore ALSA 1.00, and return default sink to Nahimic smoothly
        command: ["sh", "-c", `
            ids=$(python3 -c '
import json, subprocess
objs = json.loads(subprocess.check_output(["pw-dump"]))
def_name = ""
for o in objs:
    if o.get("type") == "PipeWire:Interface:Metadata":
        for m in o.get("metadata", []):
            if m.get("key") == "default.audio.sink":
                v = m.get("value", {})
                def_name = v.get("name", "") if isinstance(v, dict) else ""
alsa_id = nahimic_id = def_id = ""
for o in objs:
    props = o.get("info", {}).get("props", {})
    n = props.get("node.name", "")
    if n == "alsa_output.pci-0000_05_00.6.analog-stereo":
        alsa_id = str(o["id"])
    elif n == "nahimic_speakers_sink":
        nahimic_id = str(o["id"])
    if n and n == def_name:
        def_id = str(o["id"])
print(def_name, def_id, nahimic_id, alsa_id)
' 2>/dev/null || true)
            set -- $ids
            def_name="$1"; def_id="$2"; nahimic_id="$3"; alsa_id="$4"

            sink_info=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)
            vol=$(printf '%s' "$sink_info" | awk '{print $2}')
            muted=0
            printf '%s' "$sink_info" | grep -q 'MUTED' && muted=1
            if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                wpctl set-mute @DEFAULT_AUDIO_SINK@ 1 2>/dev/null || true
            fi
            timeout 3 easyeffects -b 1 >/dev/null 2>&1
            rc=$?
            sleep 0.12

            if [ "$def_name" = "alsa_output.pci-0000_05_00.6.analog-stereo" ] && [ -n "$nahimic_id" ] && [ -n "$alsa_id" ]; then
                wpctl set-mute "$nahimic_id" 1 2>/dev/null || true
                if [ -n "$vol" ]; then
                    s1=$(awk -v t="$vol" 'BEGIN {printf "%.2f", t * 0.40}')
                    s2=$(awk -v t="$vol" 'BEGIN {printf "%.2f", t * 0.75}')
                    wpctl set-volume "$nahimic_id" "$s1" 2>/dev/null || true
                fi
                wpctl set-default "$nahimic_id" 2>/dev/null || true
                wpctl set-volume "$alsa_id" 1.00 2>/dev/null || true
                wpctl set-mute "$alsa_id" 0 2>/dev/null || true
                if [ "$muted" -eq 0 ] && [ -n "$vol" ]; then
                    wpctl set-mute "$nahimic_id" 0 2>/dev/null || true
                    sleep 0.04
                    wpctl set-volume "$nahimic_id" "$s2" 2>/dev/null || true
                    sleep 0.04
                    wpctl set-volume "$nahimic_id" "$vol" 2>/dev/null || true
                fi
                exit $rc
            fi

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

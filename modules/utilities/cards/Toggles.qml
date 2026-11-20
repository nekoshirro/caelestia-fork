pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.nexus
import qs.modules.bar.popouts as BarPopouts

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    readonly property var quickToggles: {
        const seenIds = new Set();

        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;

            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            seenIds.add(item.id);
            return true;
        });
    }
    readonly property int columnsPerRow: 4
    readonly property int maxVisibleRows: 2
    readonly property var quickToggleRows: {
        const rows = [];
        for (let i = 0; i < quickToggles.length; i += columnsPerRow)
            rows.push(quickToggles.slice(i, i + columnsPerRow));
        return rows;
    }
    property int rowOffset: 0
    readonly property int maxRowOffset: Math.max(0, quickToggleRows.length - maxVisibleRows)
    readonly property bool canScrollUp: rowOffset > 0
    readonly property bool canScrollDown: rowOffset < maxRowOffset

    onMaxRowOffsetChanged: {
        if (rowOffset > maxRowOffset)
            rowOffset = maxRowOffset;
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    Connections {
        target: root.screenState

        function onUtilitiesChanged(): void {
            if (!root.screenState.utilities)
                root.rowOffset = 0;
        }
    }

    WheelHandler {
        property real accumulatedDelta: 0
        property double lastEventMs: 0
        property double lastStepMs: 0

        enabled: root.maxRowOffset > 0
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        onWheel: event => {
            const now = Date.now();
            if (now - lastStepMs < 140) {
                event.accepted = true;
                return;
            }

            if (now - lastEventMs > 250)
                accumulatedDelta = 0;
            lastEventMs = now;

            const useAngle = event.angleDelta.y !== 0;
            const delta = useAngle ? event.angleDelta.y : event.pixelDelta.y;
            if (delta === 0)
                return;

            if ((accumulatedDelta > 0 && delta < 0) || (accumulatedDelta < 0 && delta > 0))
                accumulatedDelta = 0;

            accumulatedDelta += delta;

            const threshold = useAngle ? 60 : 40;
            if (Math.abs(accumulatedDelta) >= threshold) {
                if (accumulatedDelta < 0)
                    root.rowOffset = Math.min(root.maxRowOffset, root.rowOffset + 1);
                else
                    root.rowOffset = Math.max(0, root.rowOffset - 1);

                accumulatedDelta = 0;
                lastStepMs = now;
            }

            event.accepted = true;
        }
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small
            z: 1

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: Tr.tr("Quick toggles")
                font: Tokens.font.body.medium
            }

            RowLayout {
                visible: root.maxRowOffset > 0
                spacing: Tokens.spacing.extraSmall

                ScrollArrowButton {
                    icon: "keyboard_arrow_up"
                    disabled: !root.canScrollUp
                    onClicked: if (root.canScrollUp) root.rowOffset--
                }

                ScrollArrowButton {
                    icon: "keyboard_arrow_down"
                    disabled: !root.canScrollDown
                    onClicked: if (root.canScrollDown) root.rowOffset++
                }
            }
        }

        Item {
            id: viewport

            property Item firstRow: null
            readonly property int visibleRowCount: Math.min(root.quickToggleRows.length, root.maxVisibleRows)
            readonly property real rowHeight: firstRow?.implicitHeight ?? 0

            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            implicitWidth: rowsColumn.implicitWidth
            implicitHeight: visibleRowCount > 0 ? rowHeight * visibleRowCount + Tokens.spacing.small * (visibleRowCount - 1) : 0
            clip: true

            ColumnLayout {
                id: rowsColumn

                x: 0
                y: -root.rowOffset * (viewport.rowHeight + Tokens.spacing.small)
                width: parent.width
                spacing: Tokens.spacing.small

                Repeater {
                    id: rowsRepeater

                    model: root.quickToggleRows

                    onItemAdded: (index, item) => {
                        if (index === 0)
                            viewport.firstRow = item;
                    }
                    onItemRemoved: (index, item) => {
                        if (item === viewport.firstRow)
                            viewport.firstRow = null;
                    }

                    QuickToggleRow {
                        required property var modelData
                        required property int index

                        model: modelData
                        enabled: index >= root.rowOffset && index < root.rowOffset + root.maxVisibleRows
                    }
                }

                Behavior on y {
                    Anim {}
                }
            }
        }
    }

    component ScrollArrowButton: IconButton {
        Layout.alignment: Qt.AlignVCenter
        type: IconButton.Text
        font: Tokens.font.icon.medium
        isRound: true
        inactiveOnColour: Colours.palette.m3primary
    }

    component QuickToggleRow: ButtonRow {
        property alias model: repeater.model

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: repeater

            delegate: DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "wifi"
                    delegate: Toggle {
                        icon: Nmcli.wifiEnabled ? "wifi" : "wifi_off"
                        checked: Nmcli.wifiEnabled
                        onClicked: Nmcli.toggleWifi()
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: Toggle {
                        icon: (Bluetooth.defaultAdapter?.enabled ?? false) ? "bluetooth" : "bluetooth_disabled"
                        checked: Bluetooth.defaultAdapter?.enabled ?? false
                        onClicked: {
                            const adapter = Bluetooth.defaultAdapter;
                            if (adapter) {
                                const next = !adapter.enabled;
                                adapter.enabled = next;
                                if (next)
                                    Toaster.toast(Tr.tr("Bluetooth enabled"), Tr.tr("Bluetooth adapter turned on"), "bluetooth");
                                else
                                    Toaster.toast(Tr.tr("Bluetooth disabled"), Tr.tr("Bluetooth adapter turned off"), "bluetooth_disabled");
                            } else {
                                Toaster.toast(Tr.tr("Bluetooth unavailable"), Tr.tr("No Bluetooth adapter available"), "bluetooth_disabled", Toast.Warning);
                            }
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "mic"
                    delegate: Toggle {
                        icon: Audio.sourceMuted ? "mic_off" : "mic"
                        checked: !Audio.sourceMuted
                        onClicked: {
                            if (Audio.source?.ready && Audio.source?.audio) {
                                const audio = Audio.source.audio;
                                const nextMuted = !audio.muted;
                                audio.muted = nextMuted;
                                if (nextMuted)
                                    Toaster.toast(Tr.tr("Microphone muted"), Tr.tr("Audio input muted"), "mic_off");
                                else
                                    Toaster.toast(Tr.tr("Microphone unmuted"), Tr.tr("Audio input active"), "mic");
                            } else {
                                Toaster.toast(Tr.tr("Microphone unavailable"), Tr.tr("No audio input device available"), "mic_off", Toast.Warning);
                            }
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "darkMode"
                    delegate: Toggle {
                        icon: Colours.light ? "light_mode" : "dark_mode"
                        checked: !Colours.light
                        onClicked: Colours.setMode(Colours.light ? "dark" : "light")
                    }
                }
                DelegateChoice {
                    roleValue: "settings"
                    delegate: Toggle {
                        id: settingsToggle

                        icon: "settings"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            WindowFactory.create();
                        }

                        Component.onCompleted: settingsToggle.label.fill = Qt.binding(() => settingsToggle.pressed ? 1 : 0)
                    }
                }
                DelegateChoice {
                    roleValue: "gameMode"
                    delegate: Toggle {
                        icon: "sports_esports"
                        checked: RuntimeState.gameMode
                        onClicked: RuntimeState.gameMode = !RuntimeState.gameMode
                    }
                }
                DelegateChoice {
                    roleValue: "hotspot"
                    delegate: Toggle {
                        icon: Hotspot.active ? "wifi_tethering" : "wifi_tethering_off"
                        checked: Hotspot.active
                        disabled: Hotspot.inProgress
                        onClicked: Hotspot.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "dnd"
                    delegate: Toggle {
                        icon: PersistentState.doNotDisturb ? "do_not_disturb_on" : "do_not_disturb_off"
                        checked: PersistentState.doNotDisturb
                        onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                    }
                }
                DelegateChoice {
                    roleValue: "location"
                    delegate: Toggle {
                        icon: Location.active ? "location_on" : "location_off"
                        checked: Location.active
                        disabled: Location.inProgress
                        onClicked: Location.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "dolby"
                    delegate: SvgToggle {
                        activeIcon: "assets/icons/dolby.svg"
                        inactiveIcon: "assets/icons/dolby-outline.svg"
                        checked: Dolby.active
                        disabled: Dolby.inProgress
                        onClicked: Dolby.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "airplane"
                    delegate: Toggle {
                        icon: Airplane.active ? "airplanemode_active" : "airplanemode_inactive"
                        checked: Airplane.active
                        disabled: Airplane.inProgress
                        onClicked: Airplane.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "warp"
                    delegate: SvgToggle {
                        activeIcon: "assets/icons/warp.svg"
                        inactiveIcon: "assets/icons/warp-outline.svg"
                        checked: Warp.connected
                        disabled: Warp.inProgress
                        onClicked: Warp.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "vpn"
                    delegate: Toggle {
                        icon: "vpn_key"
                        checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        enabled: !VPN.connecting && !VPN.disconnecting
                        isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: VPN.toggle()
                    }
                }
            }
        }
    }

    component Toggle: IconButton {
        activeColour: Colours.palette.m3primary
        activeOnColour: Colours.palette.m3onPrimary
        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        inactiveOnColour: Colours.palette.m3onSurfaceVariant
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true
        radiusMorph: true
    }

    component SvgToggle: Toggle {
        id: svgToggle

        required property string activeIcon
        required property string inactiveIcon

        icon: "info"

        Component.onCompleted: svgToggle.label.opacity = 0

        Image {
            anchors.centerIn: parent
            width: svgToggle.label.implicitHeight
            height: width
            source: Quickshell.shellPath(svgToggle.internalChecked ? svgToggle.activeIcon : svgToggle.inactiveIcon)
            sourceSize: Qt.size(Math.max(1, Math.round(width * 2)), Math.max(1, Math.round(height * 2)))
            fillMode: Image.PreserveAspectFit
            smooth: true

            layer.enabled: true
            layer.effect: Colouriser {
                sourceColor: "black"
                colorizationColor: svgToggle.onColour
            }
        }
    }
}

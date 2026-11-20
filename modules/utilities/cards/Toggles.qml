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
    readonly property var quickToggleRows: {
        const rows = [];
        for (let i = 0; i < quickToggles.length; i += columnsPerRow)
            rows.push(quickToggles.slice(i, i + columnsPerRow));
        return rows;
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledText {
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: root.quickToggleRows

                QuickToggleRow {
                    required property var modelData

                    model: modelData
                }
            }
        }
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
                            const audio = Audio.source?.audio;
                            if (audio) {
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
                        onClicked: {
                            if (Colours.light) {
                                Colours.setMode("dark");
                                Toaster.toast(Tr.tr("Dark mode enabled"), Tr.tr("Applied dark theme palette"), "dark_mode");
                            } else {
                                Colours.setMode("light");
                                Toaster.toast(Tr.tr("Light mode enabled"), Tr.tr("Applied light theme palette"), "light_mode");
                            }
                        }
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

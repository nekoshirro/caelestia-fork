pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services

Item {
    id: root

    required property var modelData
    required property var screenState
    required property string currentProfile

    readonly property bool isCurrent: ListView.isCurrentItem ?? false
    readonly property bool isActive: modelData?.profile === currentProfile

    readonly property color accentColor: {
        switch (modelData?.id) {
        case "quiet": return Colours.palette.m3secondary;
        case "balanced": return Colours.palette.m3primary;
        case "performance": return Colours.palette.m3tertiary;
        case "max": return Colours.palette.m3error;
        case "dust": return Colours.palette.m3success;
        default: return Colours.palette.m3primary;
        }
    }

    readonly property color onAccentColor: {
        switch (modelData?.id) {
        case "quiet": return Colours.palette.m3onSecondary;
        case "balanced": return Colours.palette.m3onPrimary;
        case "performance": return Colours.palette.m3onTertiary;
        case "max": return Colours.palette.m3onError;
        case "dust": return Colours.palette.m3onSuccess;
        default: return Colours.palette.m3onPrimary;
        }
    }

    readonly property color containerColor: {
        switch (modelData?.id) {
        case "quiet": return Colours.palette.m3secondaryContainer;
        case "balanced": return Colours.palette.m3primaryContainer;
        case "performance": return Colours.palette.m3tertiaryContainer;
        case "max": return Colours.palette.m3errorContainer;
        case "dust": return Colours.palette.m3successContainer;
        default: return Colours.palette.m3primaryContainer;
        }
    }

    readonly property color onContainerColor: {
        switch (modelData?.id) {
        case "quiet": return Colours.palette.m3onSecondaryContainer;
        case "balanced": return Colours.palette.m3onPrimaryContainer;
        case "performance": return Colours.palette.m3onTertiaryContainer;
        case "max": return Colours.palette.m3onErrorContainer;
        case "dust": return Colours.palette.m3onSuccessContainer;
        default: return Colours.palette.m3onPrimaryContainer;
        }
    }

    implicitWidth: 141
    implicitHeight: 182

    function applyMode(): void {
        if (!root.modelData?.cmd)
            return;
        Quickshell.execDetached(["caelestia-fan", root.modelData.cmd]);
        root.screenState.launcher = false;
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        opacity: root.isActive ? 0.9 : root.isCurrent ? 0.7 : 0.2
        level: root.isActive ? 4 : root.isCurrent ? 3 : 1

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    StyledRect {
        id: card

        anchors.fill: parent
        anchors.margins: 2
        radius: Tokens.rounding.extraLarge
        color: root.isActive
            ? Qt.alpha(root.containerColor, 0.92)
            : root.isCurrent
                ? Colours.tPalette.m3surfaceContainerHighest
                : Colours.tPalette.m3surfaceContainer

        border.width: root.isActive ? 2 : root.isCurrent ? 1.5 : 1
        border.color: root.isActive
            ? root.accentColor
            : root.isCurrent
                ? Colours.palette.m3primary
                : Qt.alpha(Colours.palette.m3outlineVariant, 0.4)

        StateLayer {
            radius: card.radius
            onClicked: root.applyMode()
        }

        Item {
            anchors.fill: parent
            anchors.margins: Tokens.padding.small

            StyledRect {
                id: iconBox

                anchors.top: parent.top
                anchors.topMargin: Tokens.spacing.extraSmall
                anchors.horizontalCenter: parent.horizontalCenter
                implicitWidth: 46
                implicitHeight: 46
                radius: Tokens.rounding.medium
                color: root.isActive
                    ? root.accentColor
                    : Qt.alpha(root.accentColor, 0.16)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.modelData.icon
                    color: root.isActive
                        ? root.onAccentColor
                        : root.accentColor
                    fontStyle: Tokens.font.icon.builders.large.scale(1.2).build()
                }

                Behavior on color {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            StyledText {
                id: nameText

                anchors.top: iconBox.bottom
                anchors.topMargin: Tokens.spacing.small
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width

                horizontalAlignment: Text.AlignHCenter
                text: root.modelData.name
                font: Tokens.font.title.small
                color: root.isActive
                    ? root.onContainerColor
                    : Colours.palette.m3onSurface
            }

            StyledText {
                id: descText

                anchors.top: nameText.bottom
                anchors.topMargin: 2
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width

                horizontalAlignment: Text.AlignHCenter
                text: root.modelData.desc
                font: Tokens.font.label.medium
                color: root.isActive
                    ? Qt.alpha(root.onContainerColor, 0.8)
                    : Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            StyledRect {
                id: statusBadge

                anchors.bottom: parent.bottom
                anchors.bottomMargin: Tokens.spacing.extraSmall
                anchors.horizontalCenter: parent.horizontalCenter
                implicitWidth: badgeRow.implicitWidth + Tokens.padding.medium
                implicitHeight: badgeRow.implicitHeight + Tokens.padding.extraSmall
                radius: Tokens.rounding.full

                color: root.isActive
                    ? root.accentColor
                    : Qt.alpha(Colours.palette.m3surfaceVariant, 0.5)

                Row {
                    id: badgeRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        visible: root.isActive
                        anchors.verticalCenter: parent.verticalCenter
                        text: "check"
                        color: root.onAccentColor
                        fontStyle: Tokens.font.icon.extraSmall
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isActive ? Tr.tr("ACTIVE") : root.modelData.ledShort
                        font: Tokens.font.label.small
                        color: root.isActive ? root.onAccentColor : Colours.palette.m3onSurfaceVariant
                    }
                }

                Behavior on color {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }

        Behavior on color {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on border.color {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    scale: root.isCurrent ? 1.04 : root.isActive ? 1.02 : 1.0

    Behavior on scale {
        Anim {
            duration: Tokens.anim.durations.small
            easing: Tokens.anim.emphasizedDecel
        }
    }
}

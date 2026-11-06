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

    implicitWidth: 141
    implicitHeight: 172

    function applyMode(): void {
        if (!root.modelData?.cmd)
            return;
        Quickshell.execDetached(["caelestia-fan", root.modelData.cmd]);
        root.screenState.launcher = false;
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        opacity: root.isCurrent ? 1 : 0
        level: 3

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
        radius: Tokens.rounding.large
        color: root.isCurrent
            ? Colours.tPalette.m3surfaceContainerHighest
            : Colours.tPalette.m3surfaceContainer

        border.width: root.isActive ? 2 : root.isCurrent ? 1.5 : 1
        border.color: root.isActive
            ? root.modelData.accent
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
                implicitWidth: 42
                implicitHeight: 42
                radius: Tokens.rounding.medium
                color: Qt.alpha(root.modelData.accent, 0.16)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.modelData.icon
                    color: root.modelData.accent
                    fontStyle: Tokens.font.icon.builders.medium.scale(1.2).build()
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
                color: Colours.palette.m3onSurface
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
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            StyledRect {
                id: statusBadge

                anchors.bottom: parent.bottom
                anchors.bottomMargin: Tokens.spacing.extraSmall
                anchors.horizontalCenter: parent.horizontalCenter
                implicitWidth: badgeText.implicitWidth + Tokens.padding.medium
                implicitHeight: badgeText.implicitHeight + Tokens.padding.extraSmall
                radius: Tokens.rounding.full

                color: root.isActive
                    ? Qt.alpha(root.modelData.accent, 0.22)
                    : Qt.alpha(Colours.palette.m3surfaceVariant, 0.4)

                StyledText {
                    id: badgeText

                    anchors.centerIn: parent
                    text: root.isActive ? Tr.tr("ACTIVE") : root.modelData.ledShort
                    font: Tokens.font.label.small
                    color: root.isActive ? root.modelData.accent : Colours.palette.m3outline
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

    scale: root.isCurrent ? 1.02 : 1.0

    Behavior on scale {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}

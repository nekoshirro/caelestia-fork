pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Item {
    id: root

    required property var modelData
    required property var screenState
    required property string currentMode

    readonly property bool isCurrent: ListView.isCurrentItem ?? false
    readonly property bool isActive: modelData?.id === currentMode

    implicitWidth: 141
    implicitHeight: 182
    width: implicitWidth
    height: implicitHeight

    function applyMode(): void {
        if (!root.modelData?.cmd)
            return;
        Quickshell.execDetached(["caelestia-fan", root.modelData.cmd]);
        root.screenState.launcher = false;
    }

    StyledRect {
        id: card

        anchors.fill: parent
        anchors.margins: 2
        radius: Tokens.rounding.extraLarge

        // Uniform Material You color palette for all modes (per user requirement)
        color: root.isActive
            ? Colours.palette.m3primaryContainer
            : root.isCurrent
                ? Colours.palette.m3surfaceContainerHighest
                : Colours.palette.m3surfaceContainerLow

        border.width: root.isActive ? 2 : root.isCurrent ? 1.5 : 1
        border.color: root.isActive || root.isCurrent
            ? Colours.palette.m3primary
            : Colours.palette.m3outlineVariant

        Behavior on border.color {
            CAnim {}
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
                    ? Colours.palette.m3primary
                    : root.isCurrent
                        ? Colours.palette.m3surfaceContainerHighest
                        : Colours.palette.m3surfaceContainerHigh

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.modelData.icon
                    color: root.isActive
                        ? Colours.palette.m3onPrimary
                        : root.isCurrent
                            ? Colours.palette.m3primary
                            : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.large.scale(1.2).build()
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
                    ? Colours.palette.m3onPrimaryContainer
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
                    ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.8)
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
                    ? Colours.palette.m3primary
                    : Colours.palette.m3surfaceContainerHigh

                Row {
                    id: badgeRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        visible: root.isActive
                        anchors.verticalCenter: parent.verticalCenter
                        text: "check"
                        color: Colours.palette.m3onPrimary
                        fontStyle: Tokens.font.icon.builders.small.scale(0.8).build()
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isActive ? Tr.tr("ACTIVE") : root.modelData.ledShort
                        font: Tokens.font.label.small
                        color: root.isActive
                            ? Colours.palette.m3onPrimary
                            : Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        // MouseArea with StateLayer to receive all clicks and display Material 3 ripples
        MouseArea {
            id: mouseArea
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: root.applyMode()

            StateLayer {
                radius: card.radius
                manualHoverOverride: mouseArea.containsMouse
                manualPressOverride: mouseArea.pressed
            }
        }
    }

    scale: root.isCurrent ? 1.03 : 1.0

    Behavior on scale {
        Anim {
            duration: Tokens.anim.durations.small
            easing: Tokens.anim.emphasizedDecel
        }
    }
}

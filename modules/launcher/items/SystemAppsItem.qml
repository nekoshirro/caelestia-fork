pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property var screenState
    required property int index
    required property int currentIndex

    readonly property bool isCurrent: (GridView.isCurrentItem ?? false) || (root.currentIndex === root.index)

    implicitWidth: 380
    implicitHeight: 68
    width: GridView.view?.cellWidth ?? implicitWidth
    height: GridView.view?.cellHeight ?? implicitHeight

    function launchApp(): void {
        if (!root.modelData)
            return;

        if (root.modelData.desktopId) {
            const entry = DesktopEntries.applications.values.find(e =>
                e.id === root.modelData.desktopId || e.id === `${root.modelData.desktopId}.desktop`
            );
            if (entry) {
                Apps.launch(entry);
                root.screenState.launcher = false;
                return;
            }
        }

        if (root.modelData.terminal) {
            Quickshell.execDetached([
                ...GlobalConfig.general.apps.terminal,
                `${Quickshell.shellDir}/assets/wrap_term_launch.sh`,
                ...root.modelData.cmd
            ]);
        } else {
            Quickshell.execDetached(root.modelData.cmd);
        }
        root.screenState.launcher = false;
    }

    StyledRect {
        id: card

        anchors.fill: parent
        anchors.margins: 3
        radius: Tokens.rounding.large

        color: root.isCurrent
            ? Colours.palette.m3surfaceContainerHighest
            : Colours.palette.m3surfaceContainerLow

        border.width: root.isCurrent ? 1.5 : 1
        border.color: root.isCurrent
            ? Colours.palette.m3primary
            : Colours.palette.m3outlineVariant

        Behavior on border.color {
            CAnim {}
        }

        Behavior on color {
            CAnim {}
        }

        Item {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.medium
            anchors.margins: Tokens.padding.small

            StyledRect {
                id: iconBox

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 40
                implicitHeight: 40
                radius: Tokens.rounding.medium

                color: root.isCurrent
                    ? Colours.palette.m3primaryContainer
                    : Colours.tPalette.m3surfaceContainerHigh

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.modelData.icon ?? "terminal"
                    color: root.isCurrent
                        ? Colours.palette.m3onPrimaryContainer
                        : Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.medium
                }
            }

            Item {
                id: textContainer

                anchors.left: iconBox.right
                anchors.leftMargin: Tokens.spacing.medium
                anchors.right: badgeBox.left
                anchors.rightMargin: Tokens.spacing.small
                anchors.verticalCenter: parent.verticalCenter

                implicitHeight: nameText.implicitHeight + descText.implicitHeight

                StyledText {
                    id: nameText

                    text: root.modelData.name ?? ""
                    font: Tokens.font.title.small
                    color: root.isCurrent
                        ? Colours.palette.m3primary
                        : Colours.palette.m3onSurface
                    elide: Text.ElideRight
                    width: parent.width
                }

                StyledText {
                    id: descText

                    anchors.top: nameText.bottom
                    text: root.modelData.desc ?? ""
                    font: Tokens.font.body.small
                    color: Colours.palette.m3outline
                    elide: Text.ElideRight
                    width: parent.width
                }
            }

            StyledRect {
                id: badgeBox

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 22
                implicitWidth: badgeText.implicitWidth + Tokens.padding.small * 2
                radius: Tokens.rounding.full

                color: root.isCurrent
                    ? Colours.palette.m3primaryContainer
                    : Colours.tPalette.m3surfaceContainerHigh

                StyledText {
                    id: badgeText

                    anchors.centerIn: parent
                    text: root.modelData.badge ?? ""
                    font: Tokens.font.body.small
                    color: root.isCurrent
                        ? Colours.palette.m3onPrimaryContainer
                        : Colours.palette.m3onSurfaceVariant
                }
            }
        }

        StateLayer {
            radius: card.radius
            onClicked: root.launchApp()
        }
    }
}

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

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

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

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.launchApp()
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
            implicitWidth: 36
            implicitHeight: 36
            radius: Tokens.rounding.medium

            color: Colours.tPalette.m3surfaceContainerHigh

            MaterialIcon {
                anchors.centerIn: parent
                text: root.modelData?.icon ?? "build"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.large
            }
        }

        Column {
            id: textCol

            anchors.left: iconBox.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.right: badgeBox.left
            anchors.rightMargin: Tokens.spacing.medium
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: root.modelData?.name ?? ""
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
                width: parent.width
            }

            StyledText {
                text: root.modelData?.desc ?? ""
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

            color: Colours.tPalette.m3surfaceContainerHigh

            StyledText {
                id: badgeText

                anchors.centerIn: parent
                text: root.modelData?.badge ?? ""
                font: Tokens.font.body.small
                color: Colours.palette.m3primary
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services

StyledRect {
    id: root

    required property Toast modelData

    readonly property bool isSvgIcon: root.modelData.icon.endsWith(".svg")
    readonly property color iconBadgeColour: {
        if (root.modelData.type === Toast.Success)
            return Colours.palette.m3success;
        if (root.modelData.type === Toast.Warning)
            return Colours.palette.m3secondaryContainer;
        if (root.modelData.type === Toast.Error)
            return Colours.palette.m3error;
        return Colours.palette.m3primary;
    }
    readonly property color iconColour: {
        if (root.modelData.type === Toast.Success)
            return Colours.palette.m3onSuccess;
        if (root.modelData.type === Toast.Warning)
            return Colours.palette.m3onSecondaryContainer;
        if (root.modelData.type === Toast.Error)
            return Colours.palette.m3onError;
        return Colours.palette.m3onPrimary;
    }

    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: layout.implicitHeight + Tokens.padding.large

    radius: Tokens.rounding.large
    color: {
        if (root.modelData.type === Toast.Success)
            return Colours.palette.m3successContainer;
        if (root.modelData.type === Toast.Warning)
            return Colours.palette.m3secondary;
        if (root.modelData.type === Toast.Error)
            return Colours.palette.m3errorContainer;
        return Colours.palette.m3surfaceContainer;
    }

    border.width: 1
    border.color: {
        let colour = Colours.palette.m3primary;
        if (root.modelData.type === Toast.Success)
            colour = Colours.palette.m3success;
        if (root.modelData.type === Toast.Warning)
            colour = Colours.palette.m3secondaryContainer;
        if (root.modelData.type === Toast.Error)
            colour = Colours.palette.m3error;
        return Qt.alpha(colour, 0.4);
    }

    Elevation {
        anchors.fill: parent
        radius: parent.radius
        opacity: parent.opacity
        z: -1
        level: 3
    }

    RowLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.small
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        StyledRect {
            radius: Tokens.rounding.large
            color: root.iconBadgeColour

            implicitWidth: implicitHeight
            implicitHeight: icon.implicitHeight + Tokens.padding.large

            MaterialIcon {
                id: icon

                anchors.centerIn: parent
                text: root.isSvgIcon ? "info" : root.modelData.icon
                visible: !root.isSvgIcon
                color: root.iconColour
                fill: 1
                fontStyle: Tokens.font.icon.builders.large.scale(1.2).build()
            }

            Loader {
                anchors.centerIn: parent
                width: icon.implicitHeight
                height: width
                active: root.isSvgIcon
                visible: active

                sourceComponent: Image {
                    source: root.modelData.icon.startsWith("/") || root.modelData.icon.startsWith("file://")
                        ? root.modelData.icon
                        : Quickshell.shellPath(root.modelData.icon)
                    sourceSize: Qt.size(Math.max(1, Math.round(width * 2)), Math.max(1, Math.round(height * 2)))
                    fillMode: Image.PreserveAspectFit
                    smooth: true

                    layer.enabled: true
                    layer.effect: Colouriser {
                        sourceColor: "black"
                        colorizationColor: root.iconColour
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                id: title

                Layout.fillWidth: true
                text: Tr.trMarked(root.modelData.title)
                color: {
                    if (root.modelData.type === Toast.Success)
                        return Colours.palette.m3onSuccessContainer;
                    if (root.modelData.type === Toast.Warning)
                        return Colours.palette.m3onSecondary;
                    if (root.modelData.type === Toast.Error)
                        return Colours.palette.m3onErrorContainer;
                    return Colours.palette.m3onSurface;
                }
                font: Tokens.font.title.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.modelData.message.length > 0
                textFormat: Text.StyledText
                text: root.modelData.message.length > 0 ? Tr.trMarked(root.modelData.message) : ""
                color: {
                    if (root.modelData.type === Toast.Success)
                        return Colours.palette.m3onSuccessContainer;
                    if (root.modelData.type === Toast.Warning)
                        return Colours.palette.m3onSecondary;
                    if (root.modelData.type === Toast.Error)
                        return Colours.palette.m3onErrorContainer;
                    return Colours.palette.m3onSurfaceVariant;
                }
                opacity: root.modelData.type === Toast.Info ? 1 : 0.8
                elide: Text.ElideRight
            }
        }
    }

    Behavior on border.color {
        CAnim {}
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.utils

Item {
    id: root

    required property SearchBar search
    required property var screenState
    required property var panels
    required property var content

    property string currentMode: "pc"
    property string internalDisplay: "eDP-1"
    property string externalDisplay: ""

    function decrementCurrentIndex(): void {
        listView.decrementCurrentIndex();
    }

    function incrementCurrentIndex(): void {
        listView.incrementCurrentIndex();
    }

    readonly property alias currentItem: listView.currentItem
    readonly property alias currentIndex: listView.currentIndex
    readonly property alias count: listView.count

    readonly property string queryText: {
        const prefix = GlobalConfig.launcher.actionPrefix;
        const text = search.text.toLowerCase();
        if (text.startsWith(`${prefix}presentation `))
            return text.slice(prefix.length + 13).trim();
        if (text.startsWith(`${prefix}project `))
            return text.slice(prefix.length + 8).trim();
        return "";
    }

    readonly property var allModes: [
        {
            id: "mirror",
            cmd: "mirror",
            name: Tr.tr("Duplicate"),
            desc: Tr.tr("Mirror Screen"),
            badge: Tr.tr("Present"),
            icon: "present_to_all"
        },
        {
            id: "extend",
            cmd: "extend",
            name: Tr.tr("Extend"),
            desc: Tr.tr("To the Right"),
            badge: Tr.tr("Standard"),
            icon: "splitscreen"
        },
        {
            id: "pc",
            cmd: "pc",
            name: Tr.tr("PC Screen"),
            desc: Tr.tr("Internal Only"),
            badge: Tr.tr("Laptop"),
            icon: "laptop"
        },
        {
            id: "second",
            cmd: "second",
            name: Tr.tr("Projector"),
            desc: Tr.tr("Second Screen"),
            badge: Tr.tr("External"),
            icon: "tv"
        },
        {
            id: "auto",
            cmd: "auto",
            name: Tr.tr("Auto Reset"),
            desc: Tr.tr("Detect & Reset"),
            badge: Tr.tr("Detect"),
            icon: "restart_alt"
        }
    ]

    function syncActiveIndex(): void {
        for (let i = 0; i < listView.count; i++) {
            const m = listView.model[i];
            if (m && m.id === root.currentMode) {
                listView.currentIndex = i;
                return;
            }
        }
    }

    implicitWidth: 740
    implicitHeight: header.implicitHeight + Tokens.spacing.small + listView.implicitHeight

    FileView {
        id: modeStateWatcher

        path: `${Paths.state}/display_mode`
        printErrors: false
        onLoaded: {
            const m = text().trim();
            if (m && m.length > 0) {
                root.currentMode = m;
                root.syncActiveIndex();
            }
        }
    }

    FileView {
        id: drmWatcher

        path: "/sys/class/drm/card1-HDMI-A-1/status"
        printErrors: false
        onLoaded: {
            const s = text().trim();
            if (s === "connected")
                root.externalDisplay = "HDMI-A-1";
            else
                root.externalDisplay = "";
        }
    }

    Timer {
        interval: 1500
        running: root.screenState?.launcher ?? false
        repeat: true
        onTriggered: {
            modeStateWatcher.reload();
            drmWatcher.reload();
        }
    }

    Item {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: 32

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.small

            StyledRect {
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3primary, 0.16)
                implicitWidth: 28
                implicitHeight: 28

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "present_to_all"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.small
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Tr.tr("Display & Presentation")
                font: Tokens.font.title.small
                color: Colours.palette.m3onSurface
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.small

            StyledRect {
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh
                implicitHeight: 28
                implicitWidth: internalRow.implicitWidth + Tokens.padding.medium * 2

                Row {
                    id: internalRow
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "laptop"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.extraSmall
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Tr.tr("Internal: %1").arg(root.internalDisplay)
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }

            StyledRect {
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh
                implicitHeight: 28
                implicitWidth: extRow.implicitWidth + Tokens.padding.medium * 2

                Row {
                    id: extRow
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.externalDisplay ? "tv" : "tv_off"
                        color: root.externalDisplay ? Colours.palette.m3primary : Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.extraSmall
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.externalDisplay ? Tr.tr("External: %1").arg(root.externalDisplay) : Tr.tr("No External Display")
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }
    }

    ListView {
        id: listView

        highlight: null
        anchors.top: header.bottom
        anchors.topMargin: Tokens.spacing.small
        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: 182

        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: Tokens.spacing.small

        model: {
            if (!root.queryText)
                return root.allModes;
            const res = [];
            for (let i = 0; i < root.allModes.length; i++) {
                const m = root.allModes[i];
                if (m.name.toLowerCase().includes(root.queryText) ||
                    m.desc.toLowerCase().includes(root.queryText) ||
                    m.id.toLowerCase().includes(root.queryText)) {
                    res.push(m);
                }
            }
            return res;
        }

        delegate: PresentationItem {
            screenState: root.screenState
            currentMode: root.currentMode
        }

        onModelChanged: {
            if (currentIndex < 0 || currentIndex >= count)
                currentIndex = 0;
        }

        WheelHandler {
            onWheel: event => {
                if (event.angleDelta.y > 0 || event.angleDelta.x < 0)
                    listView.decrementCurrentIndex();
                else if (event.angleDelta.y < 0 || event.angleDelta.x > 0)
                    listView.incrementCurrentIndex();
            }
        }
    }

    Component.onCompleted: {
        modeStateWatcher.reload();
        drmWatcher.reload();
        syncActiveIndex();
    }
}

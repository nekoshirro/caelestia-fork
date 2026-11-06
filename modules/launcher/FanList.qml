pragma ComponentBehavior: Bound

import "items"
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.utils

Item {
    id: root

    required property SearchBar search
    required property var screenState
    required property var panels
    required property var content

    property string currentMode: "balanced"
    property string lastHardwareProfile: ""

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
        if (text.startsWith(`${prefix}fan `))
            return text.slice(prefix.length + 4).trim();
        return "";
    }

    readonly property var allModes: [
        {
            id: "quiet",
            cmd: "quiet",
            name: Tr.tr("Quiet"),
            desc: Tr.tr("Silent Eco"),
            ledShort: Tr.tr("Blue LED"),
            icon: "volume_off",
            profile: "low-power"
        },
        {
            id: "balanced",
            cmd: "balanced",
            name: Tr.tr("Balanced"),
            desc: Tr.tr("Standard"),
            ledShort: Tr.tr("White LED"),
            icon: "balance",
            profile: "balanced"
        },
        {
            id: "performance",
            cmd: "performance",
            name: Tr.tr("Performance"),
            desc: Tr.tr("Aggressive"),
            ledShort: Tr.tr("Red LED"),
            icon: "speed",
            profile: "performance"
        },
        {
            id: "max",
            cmd: "max",
            name: Tr.tr("Maximum"),
            desc: Tr.tr("Turbo Fans"),
            ledShort: Tr.tr("Full RPM"),
            icon: "cyclone",
            profile: "max"
        },
        {
            id: "dust",
            cmd: "dust",
            name: Tr.tr("Dust Clean"),
            desc: Tr.tr("Dust Pulse"),
            ledShort: Tr.tr("Air Pulse"),
            icon: "cleaning_services",
            profile: "dust"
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

    ServiceRef {
        service: Cpu
    }

    ServiceRef {
        service: Gpu
    }

    FileView {
        id: modeStateWatcher

        path: `${Paths.state}/fan_mode`
        printErrors: false
        onLoaded: {
            const m = text().trim();
            if (m && m.length > 0) {
                root.currentMode = m;
                root.syncActiveIndex();
            }
        }
        onLoadFailed: {
            profileWatcher.reload();
        }
    }

    FileView {
        id: profileWatcher

        path: "/sys/firmware/acpi/platform_profile"
        printErrors: false
        onLoaded: {
            const p = text().trim();
            if (p !== root.lastHardwareProfile) {
                root.lastHardwareProfile = p;
                if (!modeStateWatcher.loaded || root.currentMode === "quiet" || root.currentMode === "balanced" || (root.currentMode === "performance" && p !== "performance")) {
                    if (p === "low-power")
                        root.currentMode = "quiet";
                    else if (p === "performance")
                        root.currentMode = "performance";
                    else
                        root.currentMode = "balanced";
                    root.syncActiveIndex();
                }
            }
        }
    }

    Timer {
        interval: 1500
        running: root.screenState?.launcher ?? false
        repeat: true
        onTriggered: {
            modeStateWatcher.reload();
            profileWatcher.reload();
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
                    text: "mode_fan"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.small
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Tr.tr("Thermal & Fan Modes")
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
                implicitWidth: cpuRow.implicitWidth + Tokens.padding.medium * 2

                Row {
                    id: cpuRow
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "memory"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.builders.small.scale(0.8).build()
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Tr.tr("CPU %1°C").arg(Math.round(Cpu.temperature))
                        font: Tokens.font.label.medium
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }

            StyledRect {
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh
                implicitHeight: 28
                implicitWidth: gpuRow.implicitWidth + Tokens.padding.medium * 2

                Row {
                    id: gpuRow
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "videogame_asset"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.builders.small.scale(0.8).build()
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Tr.tr("GPU %1°C").arg(Math.round(Gpu.temperature))
                        font: Tokens.font.label.medium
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

        delegate: FanItem {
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
        profileWatcher.reload();
        syncActiveIndex();
    }
}

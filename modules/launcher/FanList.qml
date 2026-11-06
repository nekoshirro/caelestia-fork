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

Item {
    id: root

    required property SearchBar search
    required property var screenState
    required property var panels
    required property var content

    property string currentProfile: "balanced"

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
            profile: "low-power",
            accent: Colours.palette.m3secondary,
            onAccent: Colours.palette.m3onSecondary,
            container: Colours.palette.m3secondaryContainer,
            onContainer: Colours.palette.m3onSecondaryContainer
        },
        {
            id: "balanced",
            cmd: "balanced",
            name: Tr.tr("Balanced"),
            desc: Tr.tr("Standard"),
            ledShort: Tr.tr("White LED"),
            icon: "balance",
            profile: "balanced",
            accent: Colours.palette.m3primary,
            onAccent: Colours.palette.m3onPrimary,
            container: Colours.palette.m3primaryContainer,
            onContainer: Colours.palette.m3onPrimaryContainer
        },
        {
            id: "performance",
            cmd: "performance",
            name: Tr.tr("Performance"),
            desc: Tr.tr("Aggressive"),
            ledShort: Tr.tr("Red LED"),
            icon: "speed",
            profile: "performance",
            accent: Colours.palette.m3tertiary,
            onAccent: Colours.palette.m3onTertiary,
            container: Colours.palette.m3tertiaryContainer,
            onContainer: Colours.palette.m3onTertiaryContainer
        },
        {
            id: "max",
            cmd: "max",
            name: Tr.tr("Maximum"),
            desc: Tr.tr("Turbo Fans"),
            ledShort: Tr.tr("Full RPM"),
            icon: "cyclone",
            profile: "max",
            accent: Colours.palette.m3error,
            onAccent: Colours.palette.m3onError,
            container: Colours.palette.m3errorContainer,
            onContainer: Colours.palette.m3onErrorContainer
        },
        {
            id: "dust",
            cmd: "dust",
            name: Tr.tr("Dust Clean"),
            desc: Tr.tr("Dust Pulse"),
            ledShort: Tr.tr("Air Pulse"),
            icon: "cleaning_services",
            profile: "dust",
            accent: Colours.palette.m3success,
            onAccent: Colours.palette.m3onSuccess,
            container: Colours.palette.m3successContainer,
            onContainer: Colours.palette.m3onSuccessContainer
        }
    ]

    function isModeActive(item: var): bool {
        if (!item)
            return false;
        return item.profile === root.currentProfile;
    }

    function syncActiveIndex(): void {
        for (let i = 0; i < listView.count; i++) {
            const m = listView.model[i];
            if (m && m.profile === root.currentProfile) {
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
        id: profileWatcher

        path: "/sys/firmware/acpi/platform_profile"
        printErrors: false
        onLoaded: {
            root.currentProfile = text().trim();
            if (listView.currentIndex === -1 || !root.queryText)
                root.syncActiveIndex();
        }
    }

    Timer {
        interval: 1500
        running: root.screenState?.launcher ?? false
        repeat: true
        onTriggered: profileWatcher.reload()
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
                        fontStyle: Tokens.font.icon.extraSmall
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
                        color: Colours.palette.m3tertiary
                        fontStyle: Tokens.font.icon.extraSmall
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
            currentProfile: root.currentProfile
        }

        onModelChanged: {
            if (currentIndex < 0 || currentIndex >= count)
                currentIndex = 0;
        }

        CustomMouseArea {
            function onWheel(event: WheelEvent): void {
                if (event.angleDelta.y > 0 || event.angleDelta.x < 0)
                    listView.decrementCurrentIndex();
                else if (event.angleDelta.y < 0 || event.angleDelta.x > 0)
                    listView.incrementCurrentIndex();
            }

            anchors.fill: parent
        }
    }

    Component.onCompleted: {
        profileWatcher.reload();
        syncActiveIndex();
    }
}

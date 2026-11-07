pragma ComponentBehavior: Bound

import "items"
import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property SearchBar search
    required property var screenState
    required property var panels
    required property var content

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
        const prefix = GlobalConfig.launcher.actionPrefix.toLowerCase();
        const text = search.text.toLowerCase().trim();
        if (text.startsWith(`${prefix}systemapps `))
            return text.slice(prefix.length + 11).trim();
        if (text.startsWith(`${prefix}systemapps`))
            return text.slice(prefix.length + 10).trim();
        if (text.startsWith(`${prefix}system `))
            return text.slice(prefix.length + 7).trim();
        if (text.startsWith(`${prefix}system`))
            return text.slice(prefix.length + 6).trim();
        return "";
    }

    readonly property var allApps: [
        {
            id: "btop",
            desktopId: "btop",
            name: "btop++",
            desc: "Resource monitor & processes",
            badge: "Monitor",
            icon: "monitoring",
            terminal: true,
            cmd: ["btop"],
            keywords: ["system", "process", "cpu", "memory", "top", "task"]
        },
        {
            id: "cmake-gui",
            desktopId: "cmake-gui",
            name: "CMake GUI",
            desc: "Cross-platform build system",
            badge: "Build",
            icon: "build",
            terminal: false,
            cmd: ["cmake-gui"],
            keywords: ["make", "compile", "development", "c++", "c"]
        },
        {
            id: "footclient",
            desktopId: "footclient",
            name: "Foot Client",
            desc: "Fast Wayland terminal client",
            badge: "Terminal",
            icon: "terminal",
            terminal: false,
            cmd: ["footclient"],
            keywords: ["cli", "shell", "bash", "console"]
        },
        {
            id: "foot-server",
            desktopId: "foot-server",
            name: "Foot Server",
            desc: "Terminal daemon process",
            badge: "Daemon",
            icon: "dns",
            terminal: false,
            cmd: ["foot", "--server"],
            keywords: ["server", "service", "background", "foot"]
        },
        {
            id: "htop",
            desktopId: "htop",
            name: "Htop",
            desc: "Interactive process viewer",
            badge: "Monitor",
            icon: "speed",
            terminal: true,
            cmd: ["htop"],
            keywords: ["process", "cpu", "memory", "system"]
        },
        {
            id: "lstopo",
            desktopId: "lstopo",
            name: "Hardware Locality",
            desc: "Hardware & NUMA topology",
            badge: "Hardware",
            icon: "memory",
            terminal: false,
            cmd: ["lstopo"],
            keywords: ["topology", "hwloc", "cpu", "cache", "pci"]
        },
        {
            id: "micro",
            desktopId: "micro",
            name: "Micro",
            desc: "Terminal text editor",
            badge: "Editor",
            icon: "edit_note",
            terminal: true,
            cmd: ["micro"],
            keywords: ["text", "code", "nano", "vim", "edit"]
        },
        {
            id: "wdisplays",
            desktopId: "network.cycles.wdisplays",
            name: "Wdisplays",
            desc: "Wayland display manager",
            badge: "Display",
            icon: "display_settings",
            terminal: false,
            cmd: ["wdisplays"],
            keywords: ["screen", "monitor", "resolution", "scale"]
        },
        {
            id: "ibus-setup",
            desktopId: "org.freedesktop.IBus.Setup",
            name: "IBus Preferences",
            desc: "Input method settings",
            badge: "Input",
            icon: "keyboard",
            terminal: false,
            cmd: ["ibus-setup"],
            keywords: ["ime", "language", "typing", "input"]
        },
        {
            id: "gcm-viewer",
            desktopId: "org.gnome.ColorProfileViewer",
            name: "Color Profile",
            desc: "Color management & ICC",
            badge: "Color",
            icon: "palette",
            terminal: false,
            cmd: ["gcm-viewer"],
            keywords: ["icc", "display", "calibrate", "gamma"]
        },
        {
            id: "loupe",
            desktopId: "org.gnome.Loupe",
            name: "Image Viewer",
            desc: "GNOME Loupe image viewer",
            badge: "Viewer",
            icon: "image",
            terminal: false,
            cmd: ["loupe"],
            keywords: ["picture", "photo", "gallery", "png", "jpg"]
        },
        {
            id: "nautilus",
            desktopId: "org.gnome.Nautilus",
            name: "Files (Nautilus)",
            desc: "GNOME file manager",
            badge: "Files",
            icon: "folder_copy",
            terminal: false,
            cmd: ["nautilus", "--new-window"],
            keywords: ["directory", "explorer", "browser", "gnome"]
        },
        {
            id: "qtractor",
            desktopId: "org.rncbc.qtractor",
            name: "Qtractor",
            desc: "Audio & MIDI multi-track DAW",
            badge: "Audio",
            icon: "graphic_eq",
            terminal: false,
            cmd: ["qtractor"],
            keywords: ["sound", "midi", "music", "sequencer"]
        },
        {
            id: "qv4l2",
            desktopId: "qv4l2",
            name: "V4L2 Test Utility",
            desc: "Video4Linux test and control",
            badge: "Video",
            icon: "videocam",
            terminal: false,
            cmd: ["qv4l2"],
            keywords: ["webcam", "camera", "video"]
        },
        {
            id: "qvidcap",
            desktopId: "qvidcap",
            name: "V4L2 Video Capture",
            desc: "Video4Linux capture viewer",
            badge: "Capture",
            icon: "fiber_manual_record",
            terminal: false,
            cmd: ["qvidcap"],
            keywords: ["record", "webcam", "camera"]
        },
        {
            id: "xfce4-about",
            desktopId: "xfce4-about",
            name: "About Xfce",
            desc: "Xfce desktop environment",
            badge: "System",
            icon: "info",
            terminal: false,
            cmd: ["xfce4-about"],
            keywords: ["xfce", "about", "version"]
        }
    ]

    readonly property var filteredApps: {
        const q = queryText.toLowerCase();
        if (!q)
            return allApps;
        return allApps.filter(app =>
            app.name.toLowerCase().includes(q)
            || app.desc.toLowerCase().includes(q)
            || app.id.toLowerCase().includes(q)
            || app.badge.toLowerCase().includes(q)
            || (app.keywords && app.keywords.some(k => k.toLowerCase().includes(q)))
        );
    }

    onFilteredAppsChanged: {
        listView.currentIndex = 0;
    }

    implicitWidth: Tokens.sizes.launcher.itemWidth
    implicitHeight: header.implicitHeight + Tokens.spacing.small + listView.implicitHeight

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
                    text: "build"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.small
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: "System & Diagnostic Tools"
                font: Tokens.font.title.small
                color: Colours.palette.m3onSurface
            }

            StyledRect {
                anchors.verticalCenter: parent.verticalCenter
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh
                implicitHeight: 22
                implicitWidth: countText.implicitWidth + Tokens.padding.small * 2

                StyledText {
                    id: countText

                    anchors.centerIn: parent
                    text: `${root.filteredApps.length} Tools`
                    font: Tokens.font.body.small
                    color: Colours.palette.m3primary
                }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.small

            StyledRect {
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh
                implicitHeight: 26
                implicitWidth: hintRow.implicitWidth + Tokens.padding.medium * 2

                Row {
                    id: hintRow
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "keyboard_return"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.extraSmall
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Press Enter or Click to Launch"
                        font: Tokens.font.body.small
                        color: Colours.palette.m3outline
                    }
                }
            }
        }
    }

    Component {
        id: systemAppsItem

        SystemAppsItem {
            screenState: root.screenState
        }
    }

    StyledListView {
        id: listView

        anchors.top: header.bottom
        anchors.topMargin: Tokens.spacing.small
        anchors.left: parent.left
        anchors.right: parent.right

        spacing: Tokens.spacing.small
        orientation: Qt.Vertical
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        implicitHeight: (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing

        preferredHighlightBegin: 0
        preferredHighlightEnd: height
        highlightRangeMode: ListView.ApplyRange

        highlightFollowsCurrentItem: false
        highlight: StyledRect {
            radius: Tokens.rounding.large
            color: Colours.palette.m3onSurface
            opacity: 0.08

            y: listView.currentItem?.y ?? 0
            implicitWidth: listView.width
            implicitHeight: listView.currentItem?.implicitHeight ?? 0

            Behavior on y {
                Anim {}
            }
        }

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: listView
        }

        model: root.filteredApps
        delegate: systemAppsItem
    }
}

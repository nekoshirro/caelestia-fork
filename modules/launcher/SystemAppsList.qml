pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.services
import qs.modules.launcher.items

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
            id: "lsp-plugins",
            desktopId: "lsp-plugins",
            name: "LSP Plugins",
            desc: "Linux Studio Plugins audio suite",
            badge: "Audio",
            icon: "tune",
            terminal: false,
            cmd: ["lsp-plugins"],
            keywords: ["audio", "sound", "dsp", "equalizer", "effects", "plugin"]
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
        },
        {
            id: "jconsole-java11-openjdk",
            desktopId: "jconsole-java11-openjdk",
            name: "OpenJDK 11 Console",
            desc: "Java 11 monitoring & management console",
            badge: "Java 11",
            icon: "coffee",
            terminal: false,
            cmd: ["/usr/lib/jvm/java-11-openjdk/bin/jconsole"],
            keywords: ["java", "openjdk", "console", "jvm", "monitoring", "jconsole", "11"]
        },
        {
            id: "jshell-java11-openjdk",
            desktopId: "jshell-java11-openjdk",
            name: "OpenJDK 11 Shell",
            desc: "Java 11 interactive REPL shell",
            badge: "Java 11",
            icon: "coffee",
            terminal: true,
            cmd: ["/usr/lib/jvm/java-11-openjdk/bin/jshell"],
            keywords: ["java", "openjdk", "shell", "repl", "jshell", "terminal", "11"]
        },
        {
            id: "jconsole-java17-openjdk",
            desktopId: "jconsole-java17-openjdk",
            name: "OpenJDK 17 Console",
            desc: "Java 17 monitoring & management console",
            badge: "Java 17",
            icon: "coffee",
            terminal: false,
            cmd: ["/usr/lib/jvm/java-17-openjdk/bin/jconsole"],
            keywords: ["java", "openjdk", "console", "jvm", "monitoring", "jconsole", "17"]
        },
        {
            id: "jshell-java17-openjdk",
            desktopId: "jshell-java17-openjdk",
            name: "OpenJDK 17 Shell",
            desc: "Java 17 interactive REPL shell",
            badge: "Java 17",
            icon: "coffee",
            terminal: true,
            cmd: ["/usr/lib/jvm/java-17-openjdk/bin/jshell"],
            keywords: ["java", "openjdk", "shell", "repl", "jshell", "terminal", "17"]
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
    implicitHeight: listView.implicitHeight

    Component {
        id: systemAppsItem

        SystemAppsItem {
            screenState: root.screenState
        }
    }

    StyledListView {
        id: listView

        anchors.fill: parent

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

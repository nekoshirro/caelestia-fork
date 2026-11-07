pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.launcher.services

Item {
    id: root

    required property var content
    required property ScreenState screenState
    required property var panels
    required property real maxHeight
    required property SearchBar search
    required property int padding
    required property int rounding

    readonly property bool showWallpapers: search.text === `${GlobalConfig.launcher.actionPrefix}wallpaper` || search.text.startsWith(`${GlobalConfig.launcher.actionPrefix}wallpaper `)
    readonly property bool showFan: Actions.fanOpen && (search.text.toLowerCase().includes("fan") || search.text === "")
    readonly property bool showPresentation: Actions.presentationOpen && (search.text.toLowerCase().includes("presentation") || search.text.toLowerCase().includes("project") || search.text === "")
    readonly property bool showSystemApps: (Actions.systemAppsOpen || search.text.toLowerCase() === `${GlobalConfig.launcher.actionPrefix}systemapps` || search.text.toLowerCase().startsWith(`${GlobalConfig.launcher.actionPrefix}systemapps `)) && search.text.startsWith(GlobalConfig.launcher.actionPrefix)
    readonly property var currentList: showWallpapers ? wallpaperList.item : showFan ? fanList.item : showPresentation ? presentationList.item : showSystemApps ? systemAppsList.item : appList.item // Can be either ListView or PathView, so can't type properly
    property string animState: showWallpapers ? "wallpapers" : showFan ? "fan" : showPresentation ? "presentation" : showSystemApps ? "systemapps" : "apps"

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom

    clip: true
    state: animState

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, appList.implicitHeight > 0 ? appList.implicitHeight : empty.implicitHeight)
                appList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "wallpapers"

            PropertyChanges {
                root.implicitWidth: Math.max(root.Tokens.sizes.launcher.itemWidth * 1.2, wallpaperList.implicitWidth)
                root.implicitHeight: root.Tokens.sizes.launcher.wallpaperHeight
                wallpaperList.active: true
            }
        },
        State {
            name: "fan"

            PropertyChanges {
                root.implicitWidth: fanList.item?.implicitWidth ?? 740
                root.implicitHeight: fanList.item?.implicitHeight ?? 222
                fanList.active: true
            }
        },
        State {
            name: "presentation"

            PropertyChanges {
                root.implicitWidth: presentationList.item?.implicitWidth ?? 740
                root.implicitHeight: presentationList.item?.implicitHeight ?? 222
                presentationList.active: true
            }
        },
        State {
            name: "systemapps"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, systemAppsList.implicitHeight > 0 ? systemAppsList.implicitHeight : empty.implicitHeight)
                systemAppsList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        }
    ]

    Behavior on animState {
        SequentialAnimation {
            Anim {
                target: root
                property: "opacity"
                from: 1
                to: 0
                type: Anim.DefaultEffects
            }
            PropertyAction {}
            Anim {
                target: root
                property: "opacity"
                from: 0
                to: 1
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: appList

        active: false

        anchors.fill: parent

        sourceComponent: AppList {
            objectName: "launcherAppList"

            search: root.search
            screenState: root.screenState
        }
    }

    Loader {
        id: wallpaperList

        asynchronous: true
        active: false

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: WallpaperList {
            objectName: "launcherWallpaperList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Loader {
        id: fanList

        asynchronous: false
        active: false

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: FanList {
            objectName: "launcherFanList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Loader {
        id: presentationList

        asynchronous: false
        active: false

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: PresentationList {
            objectName: "launcherPresentationList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Loader {
        id: systemAppsList

        active: false

        anchors.fill: parent

        sourceComponent: SystemAppsList {
            objectName: "launcherSystemAppsList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Row {
        id: empty

        opacity: root.currentList?.count === 0 ? 1 : 0
        scale: root.currentList?.count === 0 ? 1 : 0.5

        spacing: Tokens.spacing.medium
        padding: Tokens.padding.large

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter

        MaterialIcon {
            text: root.state === "wallpapers" ? "wallpaper_slideshow" : root.state === "fan" ? "mode_fan" : root.state === "presentation" ? "present_to_all" : root.state === "systemapps" ? "build" : "manage_search"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: root.state === "wallpapers" ? Tr.tr("No wallpapers found") : root.state === "fan" ? Tr.tr("No matching fan profile") : root.state === "presentation" ? Tr.tr("No matching display mode") : root.state === "systemapps" ? Tr.tr("No matching system tools") : Tr.tr("No results")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.builders.large.weight(Font.Medium).build()
            }

            StyledText {
                text: root.state === "wallpapers" && Wallpapers.list.length === 0 ? Tr.tr("Try putting some wallpapers in %1").arg(Paths.shortenHome(Paths.wallsdir)) : Tr.tr("Try searching for something else")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.medium
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            Anim {}
        }
    }

    Behavior on implicitWidth {
        enabled: root.screenState.launcher

        Anim {}
    }

    Behavior on implicitHeight {
        enabled: root.screenState.launcher

        Anim {}
    }

    Connections {
        function onTextChanged(): void {
            const p = GlobalConfig.launcher.actionPrefix.toLowerCase();
            const t = root.search.text.trim().toLowerCase();
            if (!t.startsWith(p) || !t.includes("fan")) {
                Actions.fanOpen = false;
            }
            if (!t.startsWith(p) || (!t.includes("presentation") && !t.includes("project"))) {
                Actions.presentationOpen = false;
            }
            if (!t.startsWith(p) || !t.includes("systemapps")) {
                Actions.systemAppsOpen = false;
            }
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged(): void {
            if (!root.screenState.launcher) {
                Actions.fanOpen = false;
                Actions.presentationOpen = false;
                Actions.systemAppsOpen = false;
            }
        }

        target: root.screenState
    }
}

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

ColumnLayout {
    id: root

    required property color colour
    readonly property color fgColour: !UPower.onBattery || UPower.displayDevice.percentage > 0.2 ? colour : Colours.palette.m3error

    spacing: 0

    MaterialIcon {
        Layout.alignment: Qt.AlignHCenter
        animate: true
        text: {
            if (!UPower.displayDevice.isLaptopBattery) {
                if (PowerProfiles.profile === PowerProfile.PowerSaver)
                    return "energy_savings_leaf";
                if (PowerProfiles.profile === PowerProfile.Performance)
                    return "rocket_launch";
                return "balance";
            }
            return Icons.getBatteryIcon(UPower.displayDevice.percentage, [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(UPower.displayDevice.state));
        }
        color: root.fgColour
        fill: 1
    }

    StyledText {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: -2
        visible: UPower.displayDevice.isLaptopBattery
        animate: true
        text: `${Math.round(UPower.displayDevice.percentage * 100)}`
        color: root.fgColour
        font: Tokens.font.body.builders.small.scale(0.85).build()
    }
}

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: page

    property alias cfg_command: command.text
    property alias cfg_step: step.value
    property alias cfg_showSilent: showSilent.checked
    // KDE's setting for levels above 100, with no item when its module does not load.
    readonly property Loader above100: Loader {
        source: "Above100.qml"
    }

    // Tells the dialog of a change that is not one of the widget's own settings.
    signal configurationChanged()

    // Called by the dialog when it applies.
    function saveConfig() {
        if (page.above100.item !== null && page.above100.item.raiseMaximumVolume !== allowAbove100.checked)
            page.above100.item.allow(allowAbove100.checked);
    }

    Kirigami.FormLayout {
        QQC2.TextField {
            id: command

            Kirigami.FormData.label: i18n("Command:")
            placeholderText: "soundmeister"
        }

        QQC2.SpinBox {
            id: step

            Kirigami.FormData.label: i18n("Scroll step:")
            from: 1
            to: 20
        }

        QQC2.CheckBox {
            id: showSilent

            Kirigami.FormData.label: i18n("Silent apps:")
            text: i18n("Show them when the widget opens")
        }

        QQC2.CheckBox {
            id: allowAbove100

            Kirigami.FormData.label: i18n("Outputs:")
            text: i18n("Let them go up to 150%")
            enabled: page.above100.item !== null
            checked: page.above100.item !== null && page.above100.item.raiseMaximumVolume
            onToggled: page.configurationChanged()
        }

        QQC2.Label {
            text: i18n("KDE's own setting: the volume keys follow it too.")
            font: Kirigami.Theme.smallFont
            opacity: 0.6
        }
    }
}

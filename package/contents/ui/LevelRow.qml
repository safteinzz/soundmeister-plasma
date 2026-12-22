// One row of the mixer: a name, and under it a mute button, a slider and the
// level. A channel's row is one line: its name, the slider, and how loud it is
// next to the loudest channel, which is at 100.

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3

ColumnLayout {
    id: row

    property string title
    // What goes at the right of the title: a state, where an app plays or records, or both.
    property string note
    // Whether the note is a button, for an app that can go to another device.
    property bool movable: false
    // The level in percent, or -1 for a device that is not connected.
    property int volume: -1
    property bool muted: false
    // Whether the row can be picked as the default, and whether it is.
    property bool selectable: false
    property bool selected: false
    // False dims the title, for a device that is not connected.
    property bool present: true
    // Whether a change is sent while the slider is dragged, or only when it is let go.
    property bool live: true
    // `audio-volume` for what plays, `microphone-sensitivity` for what records.
    property string iconBase: "audio-volume"
    // Where the slider ends. A level above it stretches the slider up to that level.
    property int ceiling: 100
    // Whether the row has channels to show under it, and whether they are shown.
    property bool expandable: false
    property bool expanded: false
    // Whether there is room between the title and the slider.
    property bool roomy: false
    // A channel's row: the title goes where the mute button is on the others.
    property bool compact: false
    // The level the slider was moved to by hand and that is still to be sent, -1 for none.
    property int wanted: -1
    // A level above 100 is drawn in the theme's colour for a warning up to this
    // level, and in the one for an error past it.
    readonly property int loud: 125

    signal moved(int percent)
    // A hand took hold of the slider, and let it go once its last level was sent.
    signal grabbed()
    signal released()
    signal picked()
    signal muteToggled()
    signal expandToggled()
    // The note was clicked: a menu opens under `button`.
    signal moveRequested(Item button)

    function icon() {
        if (row.muted || row.volume <= 0)
            return row.iconBase + "-muted";
        if (row.volume <= 33)
            return row.iconBase + "-low";
        if (row.volume <= 66)
            return row.iconBase + "-medium";
        return row.iconBase + "-high";
    }

    // Puts the row's level on the slider, unless a hand is on it. The end of the
    // slider goes first: a level set before it is cut down to the old end.
    function show() {
        if (slider.pressed)
            return;
        slider.to = Math.max(row.ceiling, row.volume);
        slider.value = row.volume;
    }

    // Sends the level the hand left the slider on, unless the row is on it already.
    function send() {
        if (row.wanted >= 0 && row.wanted !== row.volume)
            row.moved(row.wanted);
    }

    spacing: row.roomy ? Kirigami.Units.smallSpacing : 0
    onVolumeChanged: row.show()
    onCeilingChanged: row.show()
    Component.onCompleted: row.show()

    RowLayout {
        Layout.fillWidth: true
        visible: !row.compact
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents3.RadioButton {
            visible: row.selectable
            checked: row.selected
            // A click checks the button by itself, so the binding is put back.
            onClicked: {
                row.picked();
                checked = Qt.binding(() => row.selected);
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: row.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            opacity: row.present ? 1 : 0.6
        }

        PlasmaComponents3.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 14
            text: row.note
            textFormat: Text.PlainText
            elide: Text.ElideRight
            visible: text !== "" && !row.movable
            opacity: 0.6
            font: Kirigami.Theme.smallFont
        }

        PlasmaComponents3.ToolButton {
            id: move

            // A fixed width, never a share of the row's: the row asks its buttons how wide to be, and the two would go round.
            Layout.maximumWidth: Kirigami.Units.gridUnit * 14
            Layout.preferredHeight: Kirigami.Units.iconSizes.small + 2 * Kirigami.Units.smallSpacing
            visible: row.movable
            Accessible.name: i18n("Move %1, now: %2", row.title, row.note)
            onClicked: row.moveRequested(move)

            // The button's own text would read a device's name as markup.
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: row.note
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    opacity: 0.6
                    font: Kirigami.Theme.smallFont
                }

                Kirigami.Icon {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    source: "arrow-down"
                    opacity: 0.6
                }
            }
        }

        PlasmaComponents3.ToolButton {
            id: expand

            Layout.preferredWidth: Kirigami.Units.iconSizes.small + 2 * Kirigami.Units.smallSpacing
            Layout.preferredHeight: Layout.preferredWidth
            visible: row.expandable
            icon.name: row.expanded ? "arrow-down" : "arrow-right"
            icon.width: Kirigami.Units.iconSizes.small
            icon.height: Kirigami.Units.iconSizes.small
            text: row.expanded ? i18n("Hide channels") : i18n("Show channels")
            display: PlasmaComponents3.AbstractButton.IconOnly
            onClicked: row.expandToggled()

            PlasmaComponents3.ToolTip {
                text: expand.text
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: row.volume >= 0
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents3.Label {
            Layout.preferredWidth: Kirigami.Units.gridUnit * 6
            visible: row.compact
            text: row.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }

        PlasmaComponents3.ToolButton {
            id: mute

            visible: !row.compact
            icon.name: row.icon()
            text: row.muted ? i18n("Unmute") : i18n("Mute")
            display: PlasmaComponents3.AbstractButton.IconOnly
            onClicked: row.muteToggled()

            PlasmaComponents3.ToolTip {
                text: mute.text
            }
        }

        PlasmaComponents3.Slider {
            id: slider

            // The level shown when the slider was pressed, whether the press landed
            // on the handle, and how far along the slider the pointer has gone since.
            property int heldAt: 0
            property bool byHandle: false
            property real travel: 0

            // Where along the slider the middle of the handle is at `level`.
            function middleAt(level) {
                const share = (level - slider.from) / (slider.to - slider.from);
                return slider.leftPadding + slider.handle.width / 2 + (slider.availableWidth - slider.handle.width) * (slider.mirrored ? 1 - share : share);
            }

            Layout.fillWidth: true
            from: 0
            to: 100
            stepSize: 1
            opacity: row.muted ? 0.5 : 1
            // Plasma's slider takes the wheel through a MouseArea of its own and
            // has no switch for it, so in a list that scrolls, the wheel would
            // move whichever slider the pointer rests on. With that area off,
            // the wheel passes through to the list.
            Component.onCompleted: {
                for (const child of slider.children) {
                    if (child instanceof MouseArea)
                        child.enabled = false;
                }
            }
            onMoved: {
                if (!pressed) {
                    // Moved with the keys: sent once they rest.
                    row.wanted = Math.round(value);
                    settle.restart();
                    return;
                }
                // The slider puts the middle of its handle under the pointer, so a
                // press on the handle, off its middle, would already change the
                // level. Taken by its handle, the slider keeps the level it had
                // and moves it by as far as the pointer goes.
                const track = slider.availableWidth - slider.handle.width;
                if (slider.byHandle && track > 0) {
                    const gone = (slider.mirrored ? -slider.travel : slider.travel) / track * (slider.to - slider.from);
                    slider.value = Math.max(slider.from, Math.min(slider.to, slider.heldAt + Math.round(gone)));
                }
                row.wanted = Math.round(value);
                if (row.live && !throttle.running)
                    throttle.start();
            }
            onPressedChanged: {
                if (pressed) {
                    row.wanted = -1;
                    row.grabbed();
                    slider.heldAt = Math.round(slider.value);
                    const at = hand.point.pressPosition.x;
                    slider.byHandle = hand.active && at >= slider.handle.x && at <= slider.handle.x + slider.handle.width;
                    return;
                }
                throttle.stop();
                row.send();
                row.wanted = -1;
                row.released();
                row.show();
            }

            // Watches the pointer that holds the slider. The slider itself only
            // tells where along its length the pointer is, which stops at both ends.
            PointHandler {
                id: hand

                target: null
                onPointChanged: {
                    if (active)
                        slider.travel = point.position.x - point.pressPosition.x;
                }
            }

            // The stretch above 100, in two parts: up to `loud`, then past it. Over the groove, under the handle.
            Repeater {
                model: 2

                Rectangle {
                    required property int index
                    readonly property int low: index === 0 ? 100 : row.loud
                    readonly property real start: slider.middleAt(low)
                    readonly property real end: slider.middleAt(index === 0 ? Math.min(slider.value, row.loud) : slider.value)

                    z: -0.5
                    visible: slider.value > low
                    x: Math.min(start, end)
                    y: slider.background.y
                    width: Math.abs(end - start)
                    height: slider.background.height
                    color: index === 0 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.negativeTextColor
                }
            }
        }

        PlasmaComponents3.Label {
            Layout.minimumWidth: widest.advanceWidth
            horizontalAlignment: Text.AlignRight
            text: Math.round(slider.value) + (row.compact ? "" : "%")
            color: slider.value <= 100 ? Kirigami.Theme.textColor : slider.value <= row.loud ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.negativeTextColor
        }
    }

    TextMetrics {
        id: widest

        text: "100%"
        font: Kirigami.Theme.defaultFont
    }

    // While dragged, the level is sent at most this often.
    Timer {
        id: throttle

        interval: 80
        onTriggered: row.send()
    }

    // Moved with the keys, the level is sent once they rest.
    Timer {
        id: settle

        interval: 200
        onTriggered: {
            row.send();
            row.wanted = -1;
        }
    }
}

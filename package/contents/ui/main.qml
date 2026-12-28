// The mixer in the panel: the `soundmeister` command does all the work, and
// this shows what `list --json` prints and runs a command for each change.

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    readonly property bool inPanel: [
        PlasmaCore.Types.TopEdge,
        PlasmaCore.Types.RightEdge,
        PlasmaCore.Types.BottomEdge,
        PlasmaCore.Types.LeftEdge,
    ].includes(Plasmoid.location)

    // Whether the layout is the comfortable one: more space, and a line between sections.
    readonly property bool roomy: !Plasmoid.configuration.compact

    // The default output, which the icon, the tooltip and the wheel go by.
    property string outKey: ""
    property string outLabel: ""
    property int outVolume: -1
    property bool outMuted: false

    property var presets: []
    // What `preset --json` last printed, kept to tell when the presets changed.
    property string presetsPrinted: ""
    // Whether the form that saves a preset is open, and the name of the
    // preset it changes, empty for a new one.
    property bool editing: false
    property string formOriginal: ""

    // Tells the form what to show: `preset`, or null for a new one.
    signal formRequested(var preset)

    function openForm(preset) {
        root.formOriginal = preset === null ? "" : preset.name;
        root.editing = true;
        root.formRequested(preset);
    }

    // Whether the device with this `key` is in `model` and connected.
    function connected(model, key) {
        for (let i = 0; i < model.count; i++) {
            const row = model.get(i);
            if (row.key === key)
                return row.connected;
        }
        return false;
    }

    // What `preset` switches, on one line.
    function describe(preset) {
        const named = (device, model, prefix) => {
            return root.connected(model, prefix + device.name) ? device.label : i18n("%1 (not connected)", device.label);
        };
        const parts = [];
        if (preset.output !== null)
            parts.push(named(preset.output, outputs, "out:"));
        if (preset.input !== null)
            parts.push(named(preset.input, inputs, "in:"));
        return parts.join(" · ");
    }
    // The program to run: the setting, or `soundmeister` when it is left empty.
    readonly property string command: Plasmoid.configuration.command.trim() || "soundmeister"
    // Whether the program was not found when it was last run, and what installs
    // it under its own name, which is not the name to run when the setting was changed.
    property bool missing: false
    readonly property string install: "cargo install soundmeister"
    readonly property bool renamed: root.command !== "soundmeister"
    // The highest level the command takes.
    readonly property int highest: 150
    // Where an output's slider and the wheel stop: at 100 unless KDE's setting lets them past it.
    readonly property int outputCeiling: above100.item !== null && above100.item.raiseMaximumVolume ? root.highest : 100
    // What the command said when a change last failed, when it last could not
    // list, and when it last could not list the presets.
    property string failure: ""
    property string unreachable: ""
    property string presetsFailure: ""
    // What was set here, by slot: the volume of a row, or its balance. Each is shown
    // until a listing that began after its command ended (`settled`), since any earlier one prints the old one.
    property var pending: ({})
    property var settled: ({})
    // The rows a `set` is running for, and what each sets once that ends, a
    // slot at a time. Two `set`s for one row race, and the one started first can
    // land last, or put back what the other one moved.
    property var sending: ({})
    property var queued: ({})
    // The level each device was at when `rebalance` was last run for it. One
    // that is still levelled at that level cannot hold a balance, and is left alone.
    property var rebalanced: ({})
    // What `list --json` last printed, to put on the rows again when a device is picked.
    property var mixer: null
    // The device picked here for `out:` and for `in:`, shown as the default until a
    // listing that began after its command ended (`done`) agrees: WirePlumber can take seconds to switch.
    // One made over another (`hurried`) stays until `pickLost`: the switches before it land meanwhile, and one may agree.
    property var picks: ({})
    // The keys of the output and the input chosen, connected or not, which the presets go by.
    property string outputChoice: ""
    property string inputChoice: ""
    // When the listing that is running started, in milliseconds, 0 for none,
    // and whether another was asked for meanwhile. The same for the presets.
    property double listing: 0
    property bool listAgain: false
    property double presetsListing: 0
    property bool presetsAgain: false
    // When a wait last returned, in milliseconds.
    property double heard: 0
    // The number of the wait loop that goes on: one that returns to find a later one running ends there.
    property int watching: 0
    // How long a `set` may run before its row stops waiting for it, in milliseconds.
    readonly property int setLost: 60000

    function icon(volume, muted) {
        if (muted || volume <= 0)
            return "audio-volume-muted";
        if (volume <= 33)
            return "audio-volume-low";
        if (volume <= 66)
            return "audio-volume-medium";
        return "audio-volume-high";
    }

    function quoted(word) {
        return "'" + String(word).replace(/'/g, "'\\''") + "'";
    }

    // Runs the command with `words` as its arguments, then calls `done` with
    // the exit code, what it printed and what it complained about.
    function invoke(words, done) {
        runner.run(root.command + " " + words.map(root.quoted).join(" "), done);
    }

    // What the command complained about, without the `error: ` it opens with:
    // the red text already says that.
    function complaintOf(text) {
        return text.trim().replace(/^error: /, "");
    }

    // Runs a command that changes something, calls `done` with its exit code, then lists again.
    function act(words, done) {
        root.invoke(words, (code, printed, complaint) => {
            root.failure = code === 0 ? "" : root.complaintOf(complaint);
            if (done)
                done(code);
            root.refresh();
        });
    }

    // Shows the devices called `keys` as the defaults, then runs `words`, which makes them so.
    function choose(keys, words) {
        const made = {};
        for (const key of keys) {
            const prefix = key.startsWith("in:") ? "in:" : "out:";
            made[prefix] = {"key": key, "done": 0, "hurried": prefix in root.picks};
        }
        Object.assign(root.picks, made);
        root.lay();
        pickLost.restart();
        root.act(words, code => {
            for (const prefix in made) {
                if (code === 0)
                    made[prefix].done = Date.now();
                else if (root.picks[prefix] === made[prefix])
                    delete root.picks[prefix];
            }
        });
    }

    // The key of the default among `devices` and of the one chosen, which differ
    // while that one is not connected. One picked here goes before what is listed.
    function standing(devices, prefix) {
        const keyOf = device => device ? prefix + device.name : "";
        const inUse = devices.find(device => device.default);
        const pick = root.picks[prefix];
        const picked = pick && devices.find(device => keyOf(device) === pick.key);
        if (picked)
            return {"inUse": keyOf(picked.connected ? picked : inUse), "choice": pick.key};
        return {"inUse": keyOf(inUse), "choice": keyOf(devices.find(device => device.chosen) || inUse)};
    }

    // Drops each pick that `mixer`, from a listing that began at `started`, agrees with.
    function settlePicks(mixer, started) {
        for (const [prefix, devices] of [["out:", mixer.outputs], ["in:", mixer.inputs]]) {
            const pick = root.picks[prefix];
            if (!pick || pick.hurried || pick.done === 0 || pick.done > started)
                continue;
            const device = devices.find(it => prefix + it.name === pick.key);
            if (!device || (device.chosen && (device.default || !device.connected)))
                delete root.picks[prefix];
        }
    }

    // The keys of the devices `preset` switches.
    function keysOf(preset) {
        const keys = [];
        if (preset.output !== null)
            keys.push("out:" + preset.output.name);
        if (preset.input !== null)
            keys.push("in:" + preset.input.name);
        return keys;
    }

    // Whether every device `preset` names is the one chosen. Worked out here and not
    // read from its `active`, which trails a pick and comes from another listing than the rows.
    function isActive(preset) {
        const keys = root.keysOf(preset);
        return keys.length > 0 && keys.every(key => key === root.outputChoice || key === root.inputChoice);
    }

    // The slot of a device's balance. The slot of a row's volume is its key.
    function balanceSlot(key) {
        return "balance " + key;
    }

    // Sets the volume of a row. With a `step` that is what goes to the
    // command, and `percent` is where it leads.
    function setVolume(key, percent, step = "") {
        const level = step === "" ? Math.min(percent, root.highest) : percent;
        root.place(key, "volume", level);
        root.ask(key, {
            "slot": key,
            "shown": level,
            "volume": step === "" ? String(level) : step
        });
    }

    // Sets how loud each channel of a device is next to the others.
    function setBalance(key, shares) {
        const shown = root.scaled(shares).join(",");
        root.place(key, "channelShares", shown);
        root.ask(key, {
            "slot": root.balanceSlot(key),
            "shown": shown,
            "volume": shares.join(":")
        });
    }

    // `shares` as the command lists them once set: only how they compare
    // counts, so the loudest is 100. Rounded twice, as there.
    function scaled(shares) {
        const top = Math.max(...shares);
        return shares.map(share => Math.round(Math.round(share / top * 1000) / 10));
    }

    // Runs `want` for the row called `key`, or keeps it for when the `set` that row waits for is done.
    function ask(key, want) {
        root.pending[want.slot] = want.shown;
        delete root.settled[want.slot];
        if (key in root.sending && Date.now() - root.sending[key] < root.setLost) {
            root.queued[key] = (root.queued[key] || []).filter(other => other.slot !== want.slot).concat([want]);
            return;
        }
        // A `set` that never answered would keep its row waiting for good.
        delete root.queued[key];
        root.send(key, want);
    }

    // Sets what `want` says on one row, then what was asked for that row meanwhile, if anything.
    function send(key, want) {
        const started = Date.now();
        root.sending[key] = started;
        root.act(["set", key, want.volume], () => {
            // The row gave up on this one and went on.
            if (root.sending[key] !== started)
                return;
            const waiting = root.queued[key] || [];
            if (!waiting.some(other => other.slot === want.slot))
                root.settled[want.slot] = Date.now();
            if (waiting.length > 0) {
                const next = waiting.shift();
                if (waiting.length === 0)
                    delete root.queued[key];
                root.send(key, next);
                return;
            }
            delete root.sending[key];
        });
    }

    // Shows `value` as the `role` of the row called `key`, before the command has answered.
    function place(key, role, value) {
        if (role === "volume" && key === root.outKey)
            root.outVolume = value;
        for (const model of [outputs, inputs, recorders, apps, silent, silentRecorders]) {
            for (let i = 0; i < model.count; i++) {
                if (model.get(i).key === key)
                    model.setProperty(i, role, value);
            }
        }
    }

    // One step of the wheel on the default output, up for 1 and down for -1.
    function step(direction) {
        if (root.outKey === "" || root.outVolume < 0)
            return;
        // The wheel stops where the slider ends, and leaves alone a level another mixer put above that.
        const ceiling = Math.max(root.outputCeiling, root.outVolume);
        const next = Math.max(0, Math.min(ceiling, root.outVolume + direction * Plasmoid.configuration.step));
        const by = next - root.outVolume;
        if (by === 0)
            return;
        // Above its top level the command takes a step, where it refuses a level.
        root.setVolume(root.outKey, next, next > root.highest ? (by > 0 ? "+" : "") + by : "");
    }

    function toggleOutMute() {
        if (root.outKey !== "")
            root.act([root.outMuted ? "unmute" : "mute", root.outKey]);
    }

    // What to show for a slot: what was set here while the command stores it, else what is listed.
    function level(slot, listed) {
        return slot in root.pending ? root.pending[slot] : listed;
    }

    // A ListModel role holds one type, so a missing level is -1 and a missing
    // output is empty, and the channels are two strings: a list in a role is a
    // model of its own, rebuilt with its sliders at every change.
    function deviceRow(device, prefix, standing) {
        const key = prefix + device.name;
        // A command from before balances were listed can set none, so its channels are left out.
        const channels = (device.channels || []).filter(channel => channel.balance !== undefined);
        return {
            "key": key,
            "title": device.label,
            "volume": device.volume === null ? -1 : root.level(key, device.volume),
            "muted": device.muted,
            "isDefault": key === standing.inUse,
            "connected": device.connected,
            "state": device.connected ? "" : (key === standing.choice ? "waiting" : "away"),
            "choice": device.connected ? device.label : i18n("%1 (not connected)", device.label),
            "where": "",
            "channelNames": JSON.stringify(channels.map(channel => channel.name)),
            "channelShares": root.level(root.balanceSlot(key), channels.map(channel => channel.balance).join(","))
        };
    }

    // Runs `rebalance` when `mixer` has a device another program levelled,
    // once for each level the device is found levelled at.
    function keepBalance(mixer) {
        let due = false;
        for (const [prefix, devices] of [["out:", mixer.outputs], ["in:", mixer.inputs]]) {
            for (const device of devices) {
                const key = prefix + device.name;
                if (!device.levelled) {
                    delete root.rebalanced[key];
                } else if (root.rebalanced[key] !== device.volume) {
                    root.rebalanced[key] = device.volume;
                    due = true;
                }
            }
        }
        if (due)
            root.act(["rebalance"]);
    }

    // The key of the device in `model` a new preset starts on: the one
    // chosen, which may be waiting to connect, else the one in use.
    function startKey(model) {
        let inUse = "";
        for (let i = 0; i < model.count; i++) {
            const row = model.get(i);
            if (row.state === "waiting")
                return row.key;
            if (row.isDefault)
                inUse = row.key;
        }
        return inUse;
    }

    // The row of an app as it plays, or with `records` as it records: one that
    // does both has a row for each. `devices` are the ones it can go to. A
    // recorder of what an output plays is on none of them, and stays there.
    function appRow(app, records, devices) {
        const key = (records ? "rec:" : "app:") + app.id;
        const device = records ? app.input : app.output;
        // A command from before the names were listed prints none, and then the label has to tell.
        const name = (records ? app.input_name : app.output_name) || "";
        const on = devices.find(it => it.connected && (name === "" ? it.label === device : it.name === name));
        return {
            "key": key,
            "title": app.name,
            "volume": root.level(key, app.volume === null ? 100 : app.volume),
            "muted": app.muted,
            "isDefault": false,
            "connected": true,
            "state": app.state,
            "where": device === null ? "" : device,
            "whereKey": on === undefined ? "" : (records ? "in:" : "out:") + on.name,
            "records": records
        };
    }

    // Whether an app's row goes in the list of silent ones. The cpal library
    // names an app after its process number, so no app comes back to such a
    // row. One under 300 is from a sandbox, where it is the same at every start.
    function isSilent(row) {
        const made = /^cpal-pulseaudio-(\d+)$/.exec(row.title);
        return row.state === "silent" && (made === null || Number(made[1]) < 300);
    }

    // Where an app can go: each connected output, or with `records` each input,
    // the default one first. Sent there by `out` or `in`, the app follows the default again.
    function places(records) {
        const model = records ? inputs : outputs;
        const found = [];
        for (let i = 0; i < model.count; i++) {
            const row = model.get(i);
            if (!row.connected)
                continue;
            if (row.isDefault)
                found.unshift({"handle": records ? "in" : "out", "key": row.key, "label": i18n("Default: %1", row.title)});
            else
                found.push({"handle": row.key, "key": row.key, "label": row.title});
        }
        return found;
    }

    // Makes `model` hold `rows` in their order, changing rows in place so a
    // slider under the pointer is not rebuilt.
    function sync(model, rows) {
        for (let i = model.count - 1; i >= 0; i--) {
            const key = model.get(i).key;
            if (!rows.some(row => row.key === key))
                model.remove(i);
        }
        rows.forEach((row, i) => {
            let at = -1;
            for (let j = i; j < model.count; j++) {
                if (model.get(j).key === row.key) {
                    at = j;
                    break;
                }
            }
            if (at === -1) {
                model.insert(i, row);
            } else {
                if (at !== i)
                    model.move(at, i, 1);
                model.set(i, row);
            }
        });
    }

    // Waits for the command to say something changed, then lists again, over and
    // over. A wait also ends after a minute: the command does not hear of every change.
    function watch() {
        const mine = ++root.watching;
        root.invoke(["wait", "-t", "60"], code => {
            root.heard = Date.now();
            if (code !== 0) {
                if (mine === root.watching)
                    retry.start();
                return;
            }
            // The next wait starts before the listing, so no change falls between the two.
            if (mine === root.watching)
                root.watch();
            soon.restart();
        });
    }

    // How long a listing may run before it counts as lost, in milliseconds.
    readonly property int listingLost: 10000

    // Lists the mixer, and the presets while the widget is open. One listing runs at a time:
    // asked for while one runs, it runs once more after it, so what shows is never older than the asking.
    function refresh() {
        if (root.expanded)
            root.refreshPresets();
        if (Date.now() - root.listing < root.listingLost) {
            root.listAgain = true;
            return;
        }
        const started = Date.now();
        root.listing = started;
        root.invoke(["list", "--json"], (code, printed, complaint) => {
            root.listing = 0;
            root.show(code, printed, complaint, started);
            if (root.listAgain) {
                root.listAgain = false;
                root.refresh();
            }
        });
    }

    function refreshPresets() {
        if (Date.now() - root.presetsListing < root.listingLost) {
            root.presetsAgain = true;
            return;
        }
        root.presetsListing = Date.now();
        root.invoke(["preset", "--json"], (code, printed, complaint) => {
            root.presetsListing = 0;
            root.presetsFailure = code === 0 ? "" : root.complaintOf(complaint);
            if (code === 0 && printed !== root.presetsPrinted) {
                try {
                    root.presets = JSON.parse(printed);
                    root.presetsPrinted = printed;
                } catch (e) {
                    root.presetsFailure = i18n("`%1` printed something this cannot read: update it and this widget", root.command);
                }
            }
            if (root.presetsAgain) {
                root.presetsAgain = false;
                root.refreshPresets();
            }
        });
    }

    // Puts what `list --json` printed on the rows, for a listing that began at `started`.
    function show(code, printed, complaint, started) {
        // What a shell answers for a program it cannot find.
        root.missing = code === 127;
        if (code !== 0) {
            root.unreachable = root.complaintOf(complaint) || i18n("`%1` did not run: check the command in this widget's settings", root.command);
            return;
        }
        let mixer;
        try {
            mixer = JSON.parse(printed);
        } catch (e) {
            root.unreachable = i18n("`%1` printed something this cannot read: update it and this widget", root.command);
            return;
        }
        root.unreachable = "";
        for (const slot in root.settled) {
            if (root.settled[slot] <= started) {
                delete root.pending[slot];
                delete root.settled[slot];
            }
        }
        root.settlePicks(mixer, started);
        root.mixer = mixer;
        root.lay();
        root.keepBalance(mixer);
    }

    // Puts the last listing on the rows, with what was set and picked here over it.
    function lay() {
        const mixer = root.mixer;
        if (mixer === null)
            return;
        const output = root.standing(mixer.outputs, "out:");
        const input = root.standing(mixer.inputs, "in:");
        root.sync(outputs, mixer.outputs.map(device => root.deviceRow(device, "out:", output)));
        root.sync(inputs, mixer.inputs.map(device => root.deviceRow(device, "in:", input)));
        root.outputChoice = output.choice;
        root.inputChoice = input.choice;
        const playing = mixer.apps.map(app => root.appRow(app, false, mixer.outputs));
        // A command from before recorders were listed prints none.
        const recording = (mixer.recorders || []).map(app => root.appRow(app, true, mixer.inputs));
        root.sync(apps, playing.filter(row => row.state !== "silent"));
        root.sync(recorders, recording.filter(row => row.state !== "silent"));
        root.sync(silent, playing.filter(root.isSilent));
        root.sync(silentRecorders, recording.filter(root.isSilent));

        const inUse = mixer.outputs.find(device => "out:" + device.name === output.inUse);
        root.outKey = output.inUse;
        root.outLabel = inUse ? inUse.label : "";
        root.outVolume = inUse ? root.level(root.outKey, inUse.volume) : -1;
        root.outMuted = inUse ? inUse.muted : false;
    }

    Plasmoid.icon: root.icon(root.outVolume, root.outMuted) + (root.inPanel ? "-symbolic" : "")
    Plasmoid.status: PlasmaCore.Types.ActiveStatus
    // Names come from other programs, and are never read as markup.
    toolTipTextFormat: Text.PlainText
    toolTipMainText: root.missing ? i18n("%1 is not installed", root.command) : root.outLabel === "" ? i18n("No output") : root.outLabel
    toolTipSubText: {
        if (root.outVolume < 0)
            return "";
        return root.outMuted ? i18n("Muted, at %1%", root.outVolume) : i18n("%1%", root.outVolume);
    }

    onExpandedChanged: {
        if (root.expanded) {
            root.refresh();
        } else {
            root.failure = "";
            root.editing = false;
        }
    }

    ListModel {
        id: outputs
    }

    ListModel {
        id: inputs
    }

    // The apps that record.
    ListModel {
        id: recorders
    }

    ListModel {
        id: apps
    }

    ListModel {
        id: silent
    }

    ListModel {
        id: silentRecorders
    }

    // KDE's setting for levels above 100, with no item when its module does not load.
    Loader {
        id: above100

        source: "Above100.qml"
    }

    // Runs command lines. The engine keys a command by its text and takes a
    // second one with the same text for the first, so each line is made
    // unlike any other by the name `sh` runs it under. The program is looked
    // for where `cargo install` puts it too: a login from before cargo was
    // installed left that folder out of the panel's `PATH`.
    P5Support.DataSource {
        id: runner

        property var callbacks: ({})
        property int runs: 0

        function run(command, callback) {
            const line = "sh -c 'PATH=\"$PATH:$HOME/.cargo/bin\"; exec \"$@\"' run" + (++runs) + " " + command;
            callbacks[line] = callback;
            connectSource(line);
        }

        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            const callback = callbacks[source];
            delete callbacks[source];
            if (callback)
                callback(data["exit code"], data["stdout"], data["stderr"]);
        }
    }

    // Lists a moment after a wait returns, by when the next wait is listening.
    Timer {
        id: soon

        interval: 60
        onTriggered: root.refresh()
    }

    // Shows the default as listed again when a pick never came true.
    Timer {
        id: pickLost

        interval: 10000
        onTriggered: {
            root.picks = {};
            root.lay();
            root.refresh();
        }
    }

    // With no sound server to wait on, looks again after a while.
    Timer {
        id: retry

        interval: 3000
        onTriggered: {
            root.refresh();
            root.watch();
        }
    }

    // Should a wait never return, this starts the next one.
    Timer {
        interval: 120000
        running: true
        repeat: true
        onTriggered: {
            if (Date.now() - root.heard > 100000)
                root.watch();
        }
    }

    Component.onCompleted: {
        root.refresh();
        root.watch();
    }

    // A dropdown of the devices in `model`, connected or not.
    component DevicePicker: PlasmaComponents3.ComboBox {
        id: picker

        // The key of the device picked, kept so the pick holds when the list changes under it.
        property string picked: ""

        function rowOf(key) {
            for (let i = 0; i < picker.model.count; i++) {
                if (picker.model.get(i).key === key)
                    return i;
            }
            return -1;
        }

        function pick(key) {
            picker.picked = key;
            picker.currentIndex = picker.rowOf(key);
        }

        textRole: "choice"
        valueRole: "key"
        onActivated: picker.picked = picker.currentValue

        // Plasma's own row reads the text as markup, and a device's name comes from another program.
        delegate: PlasmaComponents3.ItemDelegate {
            id: option

            required property var model
            required property int index

            width: ListView.view.width
            highlighted: picker.highlightedIndex === index
            contentItem: PlasmaComponents3.Label {
                text: option.model.choice
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
        }

        // A device that connects or goes moves rows, with or without changing how many there are.
        Connections {
            function onCountChanged() {
                picker.currentIndex = picker.rowOf(picker.picked);
            }

            function onRowsMoved() {
                picker.currentIndex = picker.rowOf(picker.picked);
            }

            target: picker.model
        }
    }

    // An output or input: its row, then a slider for each channel while they are shown, which set its balance.
    component DeviceRow: ColumnLayout {
        id: device

        property string key
        property string title
        // `waiting` or `away` for a device that is not connected.
        property string status
        property int volume: -1
        property bool muted: false
        property bool isDefault: false
        property bool connected: true
        property int ceiling: 100
        property string iconBase: "audio-volume"
        // The channels as `deviceRow` wrote them: their names, and how loud each is next to the loudest, at 100.
        property string channelNames: "[]"
        property string channelShares: ""
        readonly property var names: JSON.parse(device.channelNames)
        // The balance while one of its sliders is held, null while none is. The
        // loudest is not put back at 100 until it is let go: the other sliders
        // would move under a hand that holds one, and each step would start from
        // another balance than the drag did.
        property var held: null
        readonly property var shares: device.held !== null ? device.held : device.channelShares === "" ? [] : device.channelShares.split(",").map(Number)
        property bool channelsShown: false

        // The balance in one line: two channels as `90:100`, and of more only those
        // under the loudest, by name. With every channel as loud there is nothing to
        // say, except over the open sliders, whose numbers would read as volumes.
        function balance() {
            if (device.shares.every(share => share === 100))
                return device.channelsShown ? i18n("Balance") : "";
            const shares = device.shares.length === 2 ? device.shares.join(":")
                : device.names.map((name, i) => name + " " + device.shares[i]).filter((part, i) => device.shares[i] !== 100).join(" · ");
            return i18n("Balance: %1", shares);
        }

        // Puts channel number `index` at `share`, next to the others as they show.
        function weigh(index, share) {
            const next = device.shares.slice();
            next[index] = share;
            // A balance with no channel to hear is none, and the command refuses it.
            if (next.every(share => share === 0))
                next[index] = 1;
            if (device.held !== null)
                device.held = next;
            root.setBalance(device.key, next);
        }

        spacing: root.roomy ? Kirigami.Units.smallSpacing : 0

        LevelRow {
            Layout.fillWidth: true
            roomy: root.roomy
            title: device.title
            note: device.status !== "" ? device.status : device.balance()
            volume: device.volume
            muted: device.muted
            selectable: true
            selected: device.isDefault
            present: device.connected
            ceiling: device.ceiling
            iconBase: device.iconBase
            expandable: device.names.length > 1
            expanded: device.channelsShown
            onExpandToggled: device.channelsShown = !device.channelsShown
            onMoved: percent => root.setVolume(device.key, percent)
            onPicked: root.choose([device.key], ["default", device.key])
            onMuteToggled: root.act([device.muted ? "unmute" : "mute", device.key])
        }

        Repeater {
            model: device.channelsShown ? device.names : []

            LevelRow {
                required property string modelData
                required property int index

                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                compact: true
                title: modelData
                volume: index < device.shares.length ? device.shares[index] : -1
                muted: device.muted
                onGrabbed: device.held = device.shares.slice()
                onMoved: share => device.weigh(index, share)
                onReleased: device.held = null
            }
        }
    }

    // An app as it plays or as it records.
    component AppRow: LevelRow {
        id: app

        required property var model

        Layout.fillWidth: true
        roomy: root.roomy
        title: app.model.title
        // The label above the rows says playing, recording or silent, so only a paused app says its state.
        note: (app.model.state === "paused" ? [app.model.state, app.model.where] : [app.model.where]).filter(part => part !== "").join(" · ")
        volume: app.model.volume
        muted: app.model.muted
        iconBase: app.model.records ? "microphone-sensitivity" : "audio-volume"
        // A silent app's level takes over a second to store, so it is sent once, when the slider is let go.
        live: app.model.state !== "silent"
        movable: app.model.whereKey !== ""
        onMoved: percent => root.setVolume(app.model.key, percent)
        onMuteToggled: root.act([app.model.muted ? "unmute" : "mute", app.model.key])
        onMoveRequested: button => {
            // Emptied first, so every row is made anew: a click ticks its row by itself, and a refused move would leave it ticked.
            menu.places = [];
            menu.places = root.places(app.model.records);
            menu.popup(button, 0, button.height);
        }

        PlasmaComponents3.Menu {
            id: menu

            property var places: []

            Repeater {
                model: menu.places

                PlasmaComponents3.MenuItem {
                    id: place

                    required property var modelData

                    text: place.modelData.label
                    checkable: true
                    autoExclusive: true
                    checked: place.modelData.key === app.model.whereKey
                    // The label shows no underlined letter, and pressing that letter would tick the row and move nothing.
                    Kirigami.MnemonicData.enabled: false
                    // Plasma's own item reads the text as markup, and a device's name comes from another program.
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing

                        Item {
                            Layout.preferredWidth: place.indicator.width
                        }

                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            text: place.modelData.label
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }
                    }
                    onTriggered: root.act(["move", app.model.key, place.modelData.handle])
                }
            }
        }
    }

    // The line above a section in the comfortable layout.
    component Divider: Kirigami.Separator {
        Layout.fillWidth: true
        visible: root.roomy
    }

    component Section: Kirigami.Heading {
        Layout.fillWidth: true
        Layout.topMargin: root.roomy ? 0 : Kirigami.Units.smallSpacing
        level: root.roomy ? 4 : 5
        font.weight: root.roomy ? Font.DemiBold : Font.Normal
        opacity: root.roomy ? 1 : 0.7
    }

    // What the rows under it have in common, inside a section.
    component Group: PlasmaComponents3.Label {
        Layout.fillWidth: true
        font: root.roomy ? Kirigami.Theme.defaultFont : Kirigami.Theme.smallFont
        opacity: 0.6
    }

    // A button that shows or hides the rows under it.
    component Fold: PlasmaComponents3.ToolButton {
        property bool open: false

        Layout.fillWidth: true
        Layout.topMargin: root.roomy ? 0 : Kirigami.Units.smallSpacing
        icon.name: open ? "arrow-down" : "arrow-right"
    }

    compactRepresentation: MouseArea {
        // How far the wheel turned since the last whole step, in eighths of a degree.
        property int turned: 0

        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton)
                root.toggleOutMute();
            else
                root.expanded = !root.expanded;
        }
        onWheel: wheel => {
            turned += wheel.angleDelta.y;
            while (turned >= 120) {
                turned -= 120;
                root.step(1);
            }
            while (turned <= -120) {
                turned += 120;
                root.step(-1);
            }
        }

        Kirigami.Icon {
            anchors.fill: parent
            source: Plasmoid.icon
            active: parent.containsMouse
        }
    }

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: Kirigami.Units.gridUnit * 16
        Layout.preferredWidth: Kirigami.Units.gridUnit * (root.roomy ? 26 : 24)
        Layout.preferredHeight: Kirigami.Units.gridUnit * (root.roomy ? 36 : 30)
        collapseMarginsHint: true

        // Shown in place of the mixer while there is no program to run. Once
        // it is installed, the next try finds it and the mixer comes back.
        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - 4 * Kirigami.Units.gridUnit
            visible: root.missing
            iconName: "audio-volume-muted"
            text: i18n("%1 is not installed", root.command)
            explanation: root.renamed ? i18n("That is the command in this widget's settings, and no program has that name.") : i18n("This widget shows what the soundmeister command does. Install it, please, and the mixer appears here by itself:")

            RowLayout {
                Layout.fillWidth: true
                visible: !root.renamed
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents3.TextField {
                    id: how

                    Layout.fillWidth: true
                    readOnly: true
                    text: root.install
                }

                PlasmaComponents3.Button {
                    icon.name: "edit-copy"
                    text: i18n("Copy")
                    onClicked: {
                        how.selectAll();
                        how.copy();
                        how.deselect();
                    }
                }
            }
        }

        PlasmaComponents3.ScrollView {
            id: scroll

            anchors.fill: parent
            visible: !root.missing
            contentWidth: availableWidth
            contentHeight: page.implicitHeight
            PlasmaComponents3.ScrollBar.horizontal.policy: PlasmaComponents3.ScrollBar.AlwaysOff

            Item {
                id: page

                readonly property int margin: root.roomy ? Kirigami.Units.gridUnit : Kirigami.Units.largeSpacing

                width: scroll.availableWidth
                implicitHeight: column.implicitHeight + 2 * page.margin

                ColumnLayout {
                    id: column

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: page.margin
                    spacing: root.roomy ? 1.5 * Kirigami.Units.largeSpacing : Kirigami.Units.smallSpacing

                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: root.unreachable !== "" ? root.unreachable : root.failure
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Kirigami.Theme.negativeTextColor
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Section {
                            text: i18n("Presets")
                        }

                        PlasmaComponents3.ToolButton {
                            icon.name: "list-add"
                            text: i18n("New")
                            onClicked: root.openForm(null)
                        }
                    }

                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: root.presetsFailure
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Kirigami.Theme.negativeTextColor
                    }

                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        visible: root.presets.length === 0 && !root.editing && root.presetsFailure === ""
                        text: i18n("None yet. A preset switches the output and the input together.")
                        wrapMode: Text.Wrap
                        opacity: 0.6
                    }

                    Repeater {
                        model: root.presets

                        RowLayout {
                            id: preset

                            required property var modelData

                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            PlasmaComponents3.RadioButton {
                                checked: root.isActive(preset.modelData)
                                // A click checks the button by itself, so the binding is put back.
                                onClicked: {
                                    root.choose(root.keysOf(preset.modelData), ["preset", "apply", "--", preset.modelData.name]);
                                    checked = Qt.binding(() => root.isActive(preset.modelData));
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                PlasmaComponents3.Label {
                                    Layout.fillWidth: true
                                    text: preset.modelData.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                }

                                PlasmaComponents3.Label {
                                    Layout.fillWidth: true
                                    text: root.describe(preset.modelData)
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    opacity: 0.6
                                    font: Kirigami.Theme.smallFont
                                }
                            }

                            PlasmaComponents3.ToolButton {
                                id: change

                                icon.name: "document-edit"
                                text: i18n("Change or remove %1", preset.modelData.name)
                                display: PlasmaComponents3.AbstractButton.IconOnly
                                onClicked: root.openForm(preset.modelData)

                                PlasmaComponents3.ToolTip {
                                    text: change.text
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.editing
                        implicitHeight: form.implicitHeight + 2 * Kirigami.Units.largeSpacing
                        radius: Kirigami.Units.smallSpacing
                        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.07)

                        GridLayout {
                            id: form

                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.largeSpacing
                            columns: 2
                            columnSpacing: Kirigami.Units.smallSpacing
                            rowSpacing: Kirigami.Units.smallSpacing

                            Kirigami.Heading {
                                Layout.columnSpan: 2
                                Layout.fillWidth: true
                                level: 5
                                text: root.formOriginal === "" ? i18n("New preset") : i18n("Change %1", root.formOriginal)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                            }

                            PlasmaComponents3.Label {
                                text: i18n("Name:")
                            }

                            PlasmaComponents3.TextField {
                                id: presetName

                                Layout.fillWidth: true
                                // Whether another preset has this name: saving under it would replace that one.
                                readonly property bool taken: root.presets.some(preset => preset.name === text.trim() && preset.name !== root.formOriginal)

                                placeholderText: i18n("Letters, digits, - and _")
                                onAccepted: {
                                    if (save.enabled)
                                        save.clicked();
                                }
                                Keys.onEscapePressed: root.editing = false
                            }

                            PlasmaComponents3.Label {
                                Layout.columnSpan: 2
                                Layout.fillWidth: true
                                visible: presetName.taken
                                text: i18n("Another preset has that name: change it there, or pick another name.")
                                wrapMode: Text.Wrap
                                color: Kirigami.Theme.negativeTextColor
                                font: Kirigami.Theme.smallFont
                            }

                            PlasmaComponents3.Label {
                                text: i18n("Output:")
                            }

                            DevicePicker {
                                id: presetOutput

                                Layout.fillWidth: true
                                model: outputs
                            }

                            PlasmaComponents3.Label {
                                text: i18n("Input:")
                            }

                            DevicePicker {
                                id: presetInput

                                Layout.fillWidth: true
                                model: inputs
                            }

                            PlasmaComponents3.Label {
                                Layout.columnSpan: 2
                                Layout.fillWidth: true
                                visible: (presetOutput.picked !== "" && !root.connected(outputs, presetOutput.picked)) || (presetInput.picked !== "" && !root.connected(inputs, presetInput.picked))
                                text: i18n("A device that is not connected takes over when it connects.")
                                wrapMode: Text.Wrap
                                opacity: 0.6
                                font: Kirigami.Theme.smallFont
                            }

                            RowLayout {
                                Layout.columnSpan: 2
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing

                                PlasmaComponents3.ToolButton {
                                    visible: root.formOriginal !== ""
                                    icon.name: "edit-delete"
                                    text: i18n("Remove")
                                    onClicked: {
                                        // Kept now: the form may show another preset by the time the command ends.
                                        const original = root.formOriginal;
                                        root.act(["preset", "rm", "--", original], code => {
                                            if (code === 0 && root.formOriginal === original)
                                                root.editing = false;
                                        });
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                PlasmaComponents3.Button {
                                    text: i18n("Cancel")
                                    onClicked: root.editing = false
                                }

                                PlasmaComponents3.Button {
                                    id: save

                                    icon.name: "document-save"
                                    text: i18n("Save")
                                    enabled: presetName.text.trim() !== "" && !presetName.taken
                                    onClicked: {
                                        const name = presetName.text.trim();
                                        const original = root.formOriginal;
                                        const words = ["preset", "save"];
                                        if (presetOutput.picked !== "")
                                            words.push("-o", presetOutput.picked);
                                        if (presetInput.picked !== "")
                                            words.push("-i", presetInput.picked);
                                        // After `--` the name is never read as an option.
                                        words.push("--", name);
                                        root.act(words, code => {
                                            if (code !== 0)
                                                return;
                                            // Saved under a new name, the preset it was is the one to drop.
                                            if (original !== "" && original !== name)
                                                root.act(["preset", "rm", "--", original]);
                                            if (root.formOriginal === original)
                                                root.editing = false;
                                        });
                                    }
                                }
                            }

                            Connections {
                                function onFormRequested(preset) {
                                    const kept = device => preset !== null && device !== null;
                                    presetName.text = preset === null ? "" : preset.name;
                                    presetOutput.pick(kept(preset?.output ?? null) ? "out:" + preset.output.name : root.startKey(outputs));
                                    presetInput.pick(kept(preset?.input ?? null) ? "in:" + preset.input.name : root.startKey(inputs));
                                    presetName.forceActiveFocus();
                                }

                                target: root
                            }
                        }
                    }

                    Divider {}

                    Section {
                        text: i18n("Outputs")
                    }

                    Repeater {
                        model: outputs

                        DeviceRow {
                            Layout.fillWidth: true
                            key: model.key
                            title: model.title
                            status: model.state
                            volume: model.volume
                            muted: model.muted
                            isDefault: model.isDefault
                            connected: model.connected
                            ceiling: root.outputCeiling
                            channelNames: model.channelNames
                            channelShares: model.channelShares
                        }
                    }

                    Divider {}

                    Section {
                        text: i18n("Inputs")
                    }

                    Repeater {
                        model: inputs

                        DeviceRow {
                            Layout.fillWidth: true
                            key: model.key
                            title: model.title
                            status: model.state
                            volume: model.volume
                            muted: model.muted
                            isDefault: model.isDefault
                            connected: model.connected
                            iconBase: "microphone-sensitivity"
                            channelNames: model.channelNames
                            channelShares: model.channelShares
                        }
                    }

                    Divider {
                        visible: root.roomy && apps.count + recorders.count > 0
                    }

                    Section {
                        text: i18n("Active Apps")
                        visible: apps.count + recorders.count > 0
                    }

                    Group {
                        text: i18n("Playing")
                        visible: apps.count > 0
                    }

                    Repeater {
                        model: apps

                        AppRow {}
                    }

                    Group {
                        text: i18n("Recording")
                        visible: recorders.count > 0
                    }

                    Repeater {
                        model: recorders

                        AppRow {}
                    }

                    Divider {
                        visible: root.roomy && silent.count + silentRecorders.count > 0
                    }

                    Section {
                        text: i18n("Silent Apps")
                        visible: silent.count + silentRecorders.count > 0
                    }

                    Fold {
                        visible: silent.count > 0
                        open: Plasmoid.configuration.showSilent
                        text: i18n("Silent outputs (%1)", silent.count)
                        onClicked: Plasmoid.configuration.showSilent = !Plasmoid.configuration.showSilent
                    }

                    Repeater {
                        model: Plasmoid.configuration.showSilent ? silent : null

                        AppRow {}
                    }

                    Fold {
                        visible: silentRecorders.count > 0
                        open: Plasmoid.configuration.showSilentRecorders
                        text: i18n("Silent inputs (%1)", silentRecorders.count)
                        onClicked: Plasmoid.configuration.showSilentRecorders = !Plasmoid.configuration.showSilentRecorders
                    }

                    Repeater {
                        model: Plasmoid.configuration.showSilentRecorders ? silentRecorders : null

                        AppRow {}
                    }
                }
            }
        }
    }
}

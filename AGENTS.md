<!-- For AI agents, not people: README is for people. Every invariant and gotcha needed to change this repo, each with its one reason, telegraphic. Never how a fact was found or what changed. One point per line, never hard-wrapped. -->
# AGENTS.md

## Hard rules
- Widget runs `soundmeister`, which acts on machine's live sound server: test with stand-in for it on `PATH`, never real one, else test moves user's volumes.
- Never start, stop or restart PipeWire, WirePlumber or plasmashell to test: user's sound and panel go with them.

## Invariants and gotchas
- `package/` is Plasma 6 applet package, id `com.github.safteinzz.soundmeister`. Does no audio work: runs `soundmeister` through `executable` data engine, command from its `command` setting, found on plasmashell's `PATH`, then in `~/.cargo/bin`: login from before cargo was installed leaves that folder off panel's `PATH`.
- What it relies on from `soundmeister`: JSON field and state names (`list --json`, `preset --json`), handles `out:<name>`, `in:<name>`, `app:<id>`, `set <handle> <N>` and `<N>,+0` with `+0` for channel left alone, `rebalance`, exit 0 from `wait` for both `changed` and `timeout`, and `error: ` opening every complaint on stderr, which `complaintOf` strips.
- Widget and command install apart, so command may be older: `list` without `channels` shows no arrow, rest works.
- Preset name goes to command after `--`: typed by hand it may start with `-`, which command line would read as option.
- Engine keys command by its text and takes second one with same text for first, so `runner` runs every line as `sh -c '…; exec "$@"' run<N> ...`: `run<N>` is only name `sh` runs it under and makes each line unlike any other.
- Loop: `wait` returns, next `wait` starts first, `list` runs 60 ms later, so no change falls between two. Failed `wait` means no sound server: retry after 3 s.
- Exit 127 from `list` is shell finding no program: `missing` shows install screen in place of mixer, and same retry brings mixer back once program is there. Screen's `install` line names crate, which is not on crates.io yet: wrong until it is.
- One listing at a time (`listing`, `listAgain`, same for presets): asked for while one runs, it runs once more when that ends, so rows are never older than last request. Listing running over 10 s counts as lost.
- One `set` per row at a time, its channels included (`sending` by row, `queued` list of slots): two for one row race, first started can land last, and channel `set` reads other channels before writing all, so it puts back what other one moved.
- Channel slider sends its level and `+0` for every other channel: command reads those fresh, widget's copy may be older.
- Only slot moved by hand is placed before command answers. Other sliders of device wait for `list`: level worked out here fights older listing and slider jumps back and forth.
- Form's Save and Remove keep `formOriginal` when clicked: by time command ends form may show another preset.
- Rows live in `ListModel`s changed in place (`sync`), never replaced: replacing rebuilds delegates and drops slider under pointer. Role holds one type, so missing volume is `-1` and missing output empty. Channels are two string roles (`channelNames`, `channelLevels`): list in role is model of its own, rebuilt with its sliders at every change.
- `pending` holds level just set, by slot (row, or one channel of it), until its command ends, because `list` prints old level meanwhile (silent store takes over a second).
- `keepBalance` runs `rebalance` when `list` says `levelled`, once per level device is found levelled at (`rebalanced`): device that cannot hold balance stays levelled and would be set without end.
- Device rows are `DeviceRow`, which names its `waiting` or `away` `status`: `state` is `Item`'s own property.
- Silent row sends level only when slider is let go (`live: false`): each change costs one silent store.
- `LevelRow.show` sets slider's end (`to`) before its `value`: slider cuts value to end it has, so level above old end, set first, shows as old end and next press sends that.
- Press on slider's handle keeps its level and moves it by pointer's travel, read from `PointHandler`: slider alone puts handle's middle under pointer, so click off middle changes level, and its position stops at both ends. Press beside handle jumps there.
- Slider ends at `ceiling`: 100, or `highest` on outputs when KDE's `RaiseMaximumVolume` (`plasmaparc`) is set, and level above it stretches slider. Widget keeps no setting of its own for that: KDE's volume keys obey only KDE's, and second switch would disagree with them. `highest` is top level `soundmeister set` takes: command refuses more.
- `Above100.qml` wraps that setting from `org.kde.plasma.private.volume`, module private to KDE's volume applet, and is reached only through `Loader` (`main.qml`, settings page): when import breaks, that file alone fails and mixer goes on ending at 100.
- Plasma's slider takes wheel through `MouseArea` of its own with no switch. `LevelRow` turns that area off so wheel scrolls list. Workaround resting on slider's internals: recheck after Plasma upgrade.
- `EnabledByDefault` with `X-Plasma-NotificationArea` makes every system tray show it on install.
- Running plasmashell keeps QML it loaded: after `kpackagetool6 -t Plasma/Applet -u package`, change shows only after plasmashell restart, which is user's call.
- Render without touching desktop: `dbus-run-session` around `kwin_wayland --virtual` and `plasmawindowed <id>`, scratch `XDG_CONFIG_HOME` and `XDG_DATA_HOME`, shot with `spectacle -b -n -f -o`. Private bus starts `kactivitymanagerd`, `xdg-desktop-portal-kde` and `ksecretd`, which outlive it: stop those carrying scratch `XDG_CONFIG_HOME`.
- Pointer without touching desktop: same session with no compositor, `QT_QPA_PLATFORM=vnc:size=<W>x<H>:port=<N> plasmawindowed <id>`. Qt's VNC display takes presses and drags over RFB, and gives picture back: no wheel, and nothing once pointer leaves window. It listens on every interface with no password, so run whole session inside `unshare --user --map-root-user --net` with `lo` up. Stand-in for `soundmeister` on `PATH` keeps test off real devices.

## Build / lint / test
- Nothing to build: `kpackagetool6 -t Plasma/Applet -i package` installs it for this user, `-u` upgrades it.
- No tests yet.

## Overview
Plasma 6 widget: volume mixer in panel, in front of `soundmeister` command. Not published.

## Self-repair
If anything here contradicts code, code wins; fix AGENTS.md in same session you notice drift.

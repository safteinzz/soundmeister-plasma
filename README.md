# soundmeister-plasma

A volume mixer for the Plasma 6 panel that also shows the apps silent right now, so the one about to ring can be turned down before it does. It is the face of the [`soundmeister`](https://crates.io/crates/soundmeister) command, which does the work.

![The widget open: two presets, the outputs and inputs with a headset that is away, a call muted while a recorder goes on, two apps playing, and the silent ones folded away](https://raw.githubusercontent.com/safteinzz/soundmeister-plasma/main/readme-assets/widget.png)

## Install

```bash
cargo install soundmeister
git clone https://github.com/safteinzz/soundmeister-plasma
kpackagetool6 -t Plasma/Applet -i soundmeister-plasma/package
```

It shows up in the system tray after the next login, or after `systemctl --user restart plasma-plasmashell.service`. No cargo yet? Rust installs the same way on every distro: [rustup.rs](https://rustup.rs).

## What it does

- Lists every output, input and app with a slider, the silent apps in a section of their own, what they play and what they record folded away until you want it.
- Shows which apps are recording, each with its own mute and slider, so a call can stop hearing you while a recording goes on.
- Sends one app to another output, or a recording one to another microphone, from the device name on its row.
- Makes a device the default with one click, one that is not connected too: it is `waiting`, and takes over when it connects.
- Keeps presets, an output and an input under one name, and switches both with one click.
- Opens a device into one slider for each channel, which sets how loud it is next to the loudest whatever the volume is, and puts a balance back when another program levels it.
- Comes in two layouts, comfortable and compact, picked in its settings.
- Lets outputs go up to 150% when KDE's own "Raise maximum volume" is on, so the volume keys and the sliders agree.

## Replace KDE's volume icon

Both icons can sit in the tray, and KDE's can be hidden: right click the tray's arrow, Configure System Tray, Entries, and set Audio Volume to Disabled.

## Update

```bash
git -C soundmeister-plasma pull
kpackagetool6 -t Plasma/Applet -u soundmeister-plasma/package
soundmeister self update
```

Plasma keeps the widget it has loaded, so the new one shows after the next login or a restart of plasmashell.

## When it fails

```
soundmeister is not installed   the command is not on the panel's PATH or in ~/.cargo/bin: the widget shows how to install it
no sound server to talk to      pipewire-pulse is not running for this user
```

## Compatibility

Plasma 6 on Linux, with what `soundmeister` needs: PipeWire, `pipewire-pulse` and WirePlumber 0.5 or newer.

## License

AGPL-3.0-only

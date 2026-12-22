# Helper Reference

What the kit has beside screens: files, time, commands, sound, chips and more. The names are those
of Zig. Each links to its source, which starts with an explanation.

## Files and the User

| Helper | What It Does |
| --- | --- |
| [`kit.paths`](../../kit/paths.zig) | Where an app keeps its files: `config`, `state` and `data`, as in [Save settings and files](04-files-hardware-and-tests.md#save-settings-and-files), `music` for the user's Music folder, and `home`. `XDG_CONFIG_HOME`, `XDG_STATE_HOME` and `XDG_DATA_HOME` move the first three. `QUBIX_HOME` wins over all of them. |
| [`kit.clipboard`](../../kit/clipboard.zig) | The text that apps copy and paste, shared by all: `write(io, environment, text)` and `read(io, environment, &buffer)`. Up to 256 KiB, and gone after a restart. |
| [`kit.time`](../../kit/time.zig) | Local time, for dates and file names. `kit.time.Zone.load(io, environment)` gives the time zone of the device, and `zone.local(seconds)` a `DateTime`. |
| [`kit.png`](../../kit/png.zig) | Reads a PNG file row by row, up to the size that the app has room for. |
| [`kit.picture`](../../kit/picture.zig) | Makes a picture 28 by 28 pixels and draws it [in the colours of the theme](../3-changing-qubix-os/3-system/19-official-apps.md#the-pictures-of-official-apps). |

## Programs and Sound

| Helper | What It Does |
| --- | --- |
| [`kit.Job`](../../kit/command.zig) | Runs a command to its end within a time limit and keeps its output, such as `iw dev wlan0 scan`. `finished` says once that it has ended. |
| [`kit.Command`](../../kit/command.zig) | Runs a program beside the app, such as `arecord`. Read and write a little on each tick. `stop` ends it. `room` says whether a write would wait, for a player that takes sound at its own speed. |
| [`kit.audio`](../../kit/audio.zig) | `Input` reads the microphone, and `Output` plays samples or a WAV file. Both use a program of the system: `parec` or `arecord`, and `pacat` or `aplay` on the device. `QUBIX_AUDIO_IN` and `QUBIX_AUDIO_OUT` choose another source or player, [for tries and tests](06-qubix-command.md#sample-hardware). |
| [`kit.wav`](../../kit/wav.zig) | Reads and writes WAV files (16-bit PCM). |
| [`kit.dbus`](../../kit/dbus.zig) | Speaks over D-Bus with the services of Linux, such as Bluetooth. It also answers calls to the app. [Music](../3-changing-qubix-os/4-apps/11-music.md#how-it-works) and [Keyboard](../3-changing-qubix-os/4-apps/05-keyboard.md#how-bluetooth-le-works) use it. |

## Steps for the Administrator

| Helper | What It Does |
| --- | --- |
| [`kit.helper`](../../kit/helper.zig) | Runs the app's own program a second time for a change of the system that must be put back later, [as root if it needs it](../3-changing-qubix-os/3-system/08-password-prompt.md#a-step-that-needs-root). |
| [`kit.Password`](../../kit/password.zig) | The sheet that asks for the user's password when such a step needs it, [and what happens to it](../3-changing-qubix-os/3-system/08-password-prompt.md#asking-for-the-password). |
| [`kit.apt`](../../kit/apt.zig) | Runs `apt-get` as root, reads its progress, and says in plain words why it failed. |
| [`kit.debian`](../../kit/debian.zig) | Compares versions and reads the list of installed packages. The Store uses both, and so does [removing an app](../3-changing-qubix-os/3-system/19-official-apps.md#how-removing-works). |

## Chips, Radio and Places

| Helper | What It Does |
| --- | --- |
| [`kit.caps`](../../kit/caps.zig) | Turns on the power and the pins that a cap needs, and puts them back when the app has gone, also after a crash. |
| [`kit.spi`](../../kit/spi.zig) | Sends and receives over SPI, the connection to the chips of the caps. Only on Linux. |
| [`kit.rtl_sdr`](../../kit/rtl_sdr.zig) | Runs a program that uses a USB receiver with an RTL2832U. It starts it again after a fault, and says what is missing. With `share`, apps [hand the receiver over](../3-changing-qubix-os/4-apps/20-radio.md#how-it-works). |
| [`kit.place`](../../kit/place.zig) | Where the user is: the last place that GPS kept, or one typed by hand, with [the screen that sets it](../3-changing-qubix-os/4-apps/18-satellites.md#the-users-place). |
| [`kit.geo`](../../kit/geo.zig) | The maths of places on the Earth: distance, direction and height in the sky, and reading a place from text. |
| [`kit.dial`](../../kit/dial.zig) | A round map with rings and compass letters, for a sky or a radar. |

## The Tour

[`kit.example`](../../kit/example.zig) is for an app that is a part of
[the tour](../3-changing-qubix-os/3-system/11-first-start.md#the-walkthrough-on-the-device). `name()` gives the
example that the app was opened for, such as `camera-zoom`, or `null`, and `done()` reports it done.

## Good to Know

- They work while your app runs its ticks, and none starts a thread. The buffers and the `Zone` are
  your app's.
- **C++, Rust and OCaml** get local time, the paths of settings and state, the clipboard, SPI and
  the tour example from the kit. For commands and files, use the library of your language. Sound
  stays in Zig until an app in another language needs it.

**Next:** [C++, Rust and OCaml](12-cpp-rust-and-ocaml.md) · **Back:** [Making Apps](README.md)

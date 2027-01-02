# Helper Reference

This page lists what the kit has beside screens: files, time, commands, sound, chips and more. The
names are those of Zig. Each links to its source, which starts with an explanation.

## Files and the User

| Helper | What It Does |
| --- | --- |
| [`kit.paths`](../../kit/paths.zig) | It says where an app keeps its files: `config`, `state` and `data`, as in [Save Settings and Files](04-files-hardware-and-tests.md#save-settings-and-files), `music` for the user's Music folder, `home`, and `installedApps` for the folder of the installed apps. `XDG_CONFIG_HOME`, `XDG_STATE_HOME` and `XDG_DATA_HOME` move the first three. `QUBIX_HOME` wins over all of them. `replaceFile` saves a file whole or not at all, and keeps a private file private. A program with a writer of its own gets the rights for the new file from `permissionsFor`. `wholeLines` leaves out the line that is cut in a text that is too long. `openFile`, `readFile` and `readFileAlloc` take only an ordinary file, and never wait for a named pipe. The last one gets the memory for a file whose size isn't known. `TestPipes` makes such pipes for a test, which then ends even if something waits for one. |
| [`kit.clipboard`](../../kit/clipboard.zig) | It has the text that apps copy and paste, shared by all. Use `write(io, environment, text)` and `read(io, environment, &buffer)`. The text can have up to 256 KiB, and is gone after a restart. |
| [`kit.time`](../../kit/time.zig) | It gives local time, for dates and file names. `kit.time.Zone.load(io, environment)` gives the time zone of the device, and `zone.local(seconds)` a `DateTime`. A `kit.Date` goes from Jan 1, 1970 to Dec 31, 9999, and what is outside counts as the nearest day. |
| [`kit.png`](../../kit/png.zig) | It reads a PNG file row by row, up to the size that the app has room for. `read` takes the whole file from memory, and `readFrom` a piece at a time. `Encoder` writes one. |
| [`kit.PictureReader`](../../kit/picture_reader.zig) | It reads a picture file beside your app and scales it to fit a box, such as `kit.PictureReader(320, 134)`. It never needs more memory for a larger picture. Keep it in static memory, and call `init(io)` once. `open(path)` starts a picture in place of the one before. Call `poll` on each tick while `isBusy`, `draw` in your view, and `close` at the end. `draw` shows the rows that are there. `problem` says why there is none. PNG works everywhere, and JPEG, GIF, WebP and BMP where ffmpeg is installed. `kit.picture_reader.kindOfFile` says by the first bytes whether a file is a picture. |
| [`kit.picture`](../../kit/picture.zig) | It makes a picture 28 by 28 pixels and draws it [in the colours of the theme](../3-changing-qubix-os/3-system/19-official-apps.md#the-pictures-of-official-apps). |

## Programs and Sound

| Helper | What It Does |
| --- | --- |
| [`kit.Job`](../../kit/command.zig) | It runs a command to its end within a time limit and keeps its output, such as `iw dev wlan0 scan`. `finished` says once that it has ended. It never waits, also when the command closes its output and goes on. |
| [`kit.Command`](../../kit/command.zig) | It runs a program beside the app, such as `arecord`. Read and write a little on each tick. `stop` asks it to end, and kills it after 700 ms. The end of its output isn't its own end: `ended` gives the exit code once it has gone, and never waits. `room` says whether a write would wait, for a player that takes sound at its own speed. |
| [`kit.audio_route`](../../kit/audio_route.zig) | It says whether the sound comes from the device's own speaker or goes to headphones, so that your app can play more quietly there. Call `tick` while you play, as it can change. When it doesn't know, as with a USB sound card, treat it like headphones. |
| [`kit.audio`](../../kit/audio.zig) | `Input` reads the microphone, and `Output` plays samples or a WAV file. Both use a program of the system: `parec` or `arecord`, and `pacat` or `aplay` on the device. `QUBIX_AUDIO_IN` and `QUBIX_AUDIO_OUT` choose another source or player, [for tries and tests](06-qubix-command.md#sample-hardware). `Input.open` takes the microphone that the user has chosen in Settings, and keeps the built-in one on when earphones are plugged in. |
| [`kit.audio_choice`](../../kit/audio_choice.zig) | It has the outputs and microphones that the user can choose, and the rules for what is used when one is away. `Input.open` and `Output` already follow the choice of the system, so most apps don't need it. |
| [`kit.audio_devices`](../../kit/audio_devices.zig) | It asks PipeWire which outputs and microphones are there. |
| [`kit.AudioPage`](../../kit/audio_page.zig) | It is the page that chooses them in Settings, Messages, Recorder and Scope. Only these have a choice of their own in `settings.conf`. |
| [`kit.wav`](../../kit/wav.zig) | It reads and writes WAV files (16-bit PCM). |
| [`kit.dbus`](../../kit/dbus.zig) | It speaks over D-Bus with the services of Linux, such as Bluetooth. It also answers calls to the app. [Music](../../apps/music/README.md#music-from-another-device) and [Keyboard](../../apps/keyboard/README.md#bluetooth-le) use it. |

## Steps for the Administrator

| Helper | What It Does |
| --- | --- |
| [`kit.hardware`](../../kit/hardware.zig) | `mayUse` says whether an app may touch the hardware and change the system: yes on the device, and no in the emulator, unless `QUBIX_HARDWARE=real` is set. `mayTurnOff` says whether it may turn the computer off, which the emulator never may. |
| [`kit.helper`](../../kit/helper.zig) | It runs the app's own program a second time for a change of the system that must be put back later, [as root if it needs it](../3-changing-qubix-os/3-system/08-password-prompt.md#a-step-that-needs-root). |
| [`kit.Password`](../../kit/password.zig) | It is the sheet that asks for the user's password when such a step needs it. [Asking for the Password](../3-changing-qubix-os/3-system/08-password-prompt.md#asking-for-the-password) says what happens to the password. |
| [`kit.apt`](../../kit/apt.zig) | It runs `apt-get` as root, reads its progress, and says in plain words why it failed. |
| [`kit.debian`](../../kit/debian.zig) | It compares versions and reads the list of installed packages. The Store uses both, and so does [removing an app](../3-changing-qubix-os/3-system/19-official-apps.md#how-removing-works). |

## Chips, Radio and Places

| Helper | What It Does |
| --- | --- |
| [`kit.cap_record`](../../kit/cap_record.zig) | `note` writes down which cap your app has found, and `read` says which one was found last. The Lock Screen shows it. |
| [`kit.caps`](../../kit/caps.zig) | It turns on the power and the pins that a cap needs, and puts them back when the app has gone, also after a crash. |
| [`kit.spi`](../../kit/spi.zig) | It sends and receives over SPI, the connection to the chips of the caps. It works only on Linux. One app at a time has a chip: for the next one, opening it fails. |
| [`kit.rtl_sdr`](../../kit/rtl_sdr.zig) | It runs a program that uses a USB receiver with an RTL2832U. It starts the program again after a fault, and says what is missing. With `share`, apps [hand the receiver over](../3-changing-qubix-os/4-apps/20-radio.md#how-it-works). |
| [`kit.place`](../../kit/place.zig) | It says where the user is: the last place that GPS kept, or one typed by hand. It also has [the screen that sets the place](../3-changing-qubix-os/4-apps/18-satellites.md#the-users-place). |
| [`kit.geo`](../../kit/geo.zig) | It has the maths of places on the Earth: distance, direction and height in the sky, and reading a place from text. |
| [`kit.dial`](../../kit/dial.zig) | It is a round map with rings and compass letters, for a sky or a radar. |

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

# Helpers for apps

What several apps need is in the kit once, tested there:

| In the kit | What it does |
| --- | --- |
| `kit.Command`, `kit.Job` ([command.zig](../../kit/command.zig)) | Runs a program beside the app. A `Command` is read and written a little on each tick, never waiting, and `stop` ends it, as arecord or rpicam-vid need. `room` says whether a write would wait, for a player that takes sound at its own pace. A `Job` runs a command to its end within a time limit and keeps its output, as `iw dev wlan0 scan` needs; `finished` says once that it has ended, and how. |
| `kit.paths` ([paths.zig](../../kit/paths.zig)) | Where an app keeps its files: `config("infrared.conf")` in `~/.config/qubix`, `state("editor")` in `~/.local/state/qubix`, `data` in `~/.local/share/qubix`, `music()` for the user's Music folder, and `home()`. `XDG_CONFIG_HOME` and `XDG_STATE_HOME` move them; `QUBIX_HOME` replaces the home folder for both, so a try with sample files never touches the real one. |
| `kit.time` ([time.zig](../../kit/time.zig)) | Local time. A `Zone` comes from `TZ` or `/etc/localtime`: a list of changes, and the POSIX rule for the years after it, such as `CET-1CEST,M3.5.0,M10.5.0/3`. `zone.local(seconds)` gives a `DateTime`, for file names and dates. The clock of the status bar uses it too. |
| `kit.audio`, `kit.wav` ([audio.zig](../../kit/audio.zig), [wav.zig](../../kit/wav.zig)) | Sound through the system's programs. `audio.Input` reads the microphone through PipeWire's parec, or else arecord, or what `QUBIX_AUDIO_IN` names; `audio.Output` streams samples, mono or stereo, to pacat, or else aplay, or sox's play, writes clips for afplay, or plays a WAV file, as `QUBIX_AUDIO_OUT` chooses. `wav` reads and writes 16-bit PCM files. |
| `kit.dbus` ([dbus.zig](../../kit/dbus.zig)) | A client for D-Bus, over which Linux's services such as Bluetooth take calls. It also answers calls to objects of the app: `answerFrom` gives their properties, and `replyWithFile` passes an open file. See how [Music](../develop/apps/music.md#how-it-works) and [Keyboard](../develop/apps/keyboard.md#how-bluetooth-le-works) use it. |
| `kit.png`, `kit.picture` ([png.zig](../../kit/png.zig), [picture.zig](../../kit/picture.zig)) | `png.Reader` reads a PNG file row by row, as pixels with their opacity, up to the size the app gives it room for. Camera, Music and the system use it. `picture` shrinks one to 28 by 28 pixels and draws it [in the colours of the theme](../develop/system/official-apps.md#how-it-works). |
| `kit.clipboard` ([clipboard.zig](../../kit/clipboard.zig)) | The text that apps copy and paste, shared by all: `write(io, environment, text)` and `read(io, environment, &buffer)`. |
| `kit.helper` ([helper.zig](../../kit/helper.zig)) | A second run of the app's own program, for a change of the system that must be put back, [as root if it needs it](../develop/system/password.md#a-step-that-needs-root). |
| `kit.Password` ([password.zig](../../kit/password.zig)) | The sheet that asks for the user's password when `sudo` wants it for such a step, [and what happens to it](../develop/system/password.md#asking-for-the-password). |
| `kit.apt`, `kit.debian` ([apt.zig](../../kit/apt.zig), [debian.zig](../../kit/debian.zig)) | Runs `apt-get` as root in a process group of its own, reads its progress, and says in plain words why it failed. `debian` compares versions and reads dpkg's list of installed packages. The Store uses both, and so does [removing an app](../develop/system/official-apps.md#how-removing-works). |
| `kit.place` ([place.zig](../../kit/place.zig)) | Where the user is: the last fix that GPS kept, or a place typed by hand, with the screen that sets it. See [below](../develop/apps/satellites.md#the-users-place). |
| `kit.geo` ([geo.zig](../../kit/geo.zig)) | The maths of places on the Earth: distance, bearing, the direction and height at which something is seen, and reading a place from text. |
| `kit.dial` ([dial.zig](../../kit/dial.zig)) | A round map with rings and compass letters, with smooth lines, for a sky or a radar. |
| `kit.rtl_sdr` ([rtl_sdr.zig](../../kit/rtl_sdr.zig)) | Runs a program that uses a USB receiver with an RTL2832U, starts it again after a fault, and says in plain words what is missing. With `share`, apps [hand the receiver over](../develop/apps/radio.md#how-it-works). |
| `kit.spi` ([spi.zig](../../kit/spi.zig)) | SPI through Linux's spidev, for the caps' radios and readers. |
| `kit.example` ([example.zig](../../kit/example.zig)) | The [tour example](../develop/system/first-start.md#the-walkthrough-on-the-device) the app was opened for: `name()` gives it, such as `camera-zoom`, or null, and `done()` reports it done. |

None of them allocates or starts a thread; a `Zone` and the buffers are the app's. Apps in
C++, Rust and OCaml get local time, the paths of files, the clipboard, SPI and the tour example
through the C interface (see below). Their own standard libraries run programs and write files, so
commands, sound and WAV stay in Zig until an app in another language needs them. When an app quits, the system
reads the installed apps again, so an app that the Store installed appears on Home at once.

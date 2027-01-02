# The Design of the Apps

These pages say what each app of Qubix OS does and why it is as it is. This one has the list of apps, and the rules that hold for all of them.

## All Apps

The apps are in the order of Home. The name leads to the page about the design, and the last column to the guide for users.

| App | What It Does | Needs | Guide |
| --- | --- | --- | --- |
| [Settings](01-settings.md) | It has the settings of the device and of Qubix OS. | | [Settings](../../1-using-qubix-os/5-settings.md) |
| [Files](02-files.md) | It browses, copies and moves files. | | [Files](../../1-using-qubix-os/6-apps/01-files.md) |
| [Terminal](03-terminal.md) | It runs the Linux shell. | | [Terminal](../../1-using-qubix-os/6-apps/21-terminal.md) |
| [Network](04-network-ssh-and-tailscale.md) | It shows the connection, addresses and Wi-Fi channels. | | [Network](../../1-using-qubix-os/6-apps/18-network.md) |
| [SSH](04-network-ssh-and-tailscale.md#ssh) | It opens a shell on another computer. | | [SSH](../../1-using-qubix-os/6-apps/19-ssh.md) |
| [Tailscale](04-network-ssh-and-tailscale.md#tailscale) | It shows the devices of your Tailscale network. | The Tailscale Client | [Tailscale](../../1-using-qubix-os/6-apps/20-tailscale.md) |
| [Keyboard](05-keyboard.md) | It types and moves the pointer on another computer. | Bluetooth LE or a USB Data Cable | [Keyboard](../../1-using-qubix-os/6-apps/09-keyboard.md) |
| [GPS](06-gps.md) | It shows position, satellites and speed, and records a track. | [LoRa Cap](../5-hardware.md) | [GPS](../../1-using-qubix-os/6-apps/11-gps.md) |
| [Messages](07-messages.md) | It sends texts and voice between devices, also in private channels and with the official chat apps. | [LoRa Cap or CC1101 Cap](../5-hardware.md) | [Messages](../../1-using-qubix-os/6-apps/15-messages.md) |
| [Listener](08-listener.md) | It compares radio channels and follows a signal. It only receives. | [CC1101 Cap](../5-hardware.md) | [Listener](../../1-using-qubix-os/6-apps/16-listener.md) |
| [NFC](09-nfc.md) | It reads tags and shares content. | [CC1101 Cap](../5-hardware.md) | [NFC](../../1-using-qubix-os/6-apps/17-nfc.md) |
| [Infrared](10-infrared.md) | It is a remote control, and learns from others. | | [Infrared](../../1-using-qubix-os/6-apps/10-infrared.md) |
| [Music](11-music.md) | It plays songs, and sound over Bluetooth. | | [Music](../../1-using-qubix-os/6-apps/04-music.md) |
| [Camera](12-camera.md) | It takes photos. | | [Camera](../../1-using-qubix-os/6-apps/05-camera.md) |
| [Recorder](13-recorder.md) | It records sound. | | [Recorder](../../1-using-qubix-os/6-apps/06-recorder.md) |
| [Scope](14-scope.md) | It shows sound as a wave and a spectrum. | | [Scope](../../1-using-qubix-os/6-apps/24-scope.md) |
| [Tracker](15-tracker.md) | It makes music from patterns. | | [Tracker](../../1-using-qubix-os/6-apps/23-tracker.md) |
| [Store](16-store.md) | It finds and installs apps. | A Network | [Store](../../1-using-qubix-os/6-apps/07-store.md) |
| [Calculator](17-calculator.md) | It calculates, draws graphs and converts units. | | [Calculator](../../1-using-qubix-os/6-apps/03-calculator.md) |
| [Satellites](18-satellites.md) | It says when satellites pass and where to look. | A Network, Only to Fetch Orbits | [Satellites](../../1-using-qubix-os/6-apps/12-satellites.md) |
| [Aircraft](19-aircraft.md) | It shows the aircraft around you. | A USB Receiver with an RTL2832U Chip, and the Package `rtl-sdr` | [Aircraft](../../1-using-qubix-os/6-apps/13-aircraft.md) |
| [Radio](20-radio.md) | It plays FM, narrow FM and AM. | The Same as Aircraft | [Radio](../../1-using-qubix-os/6-apps/14-radio.md) |
| [Editor](21-editor.md) | It edits text and code. | | [Editor](../../1-using-qubix-os/6-apps/02-editor.md) |
| [Python, OCaml, Rust, Go](22-programming-languages.md) | They run code in each language. | The Tools of the Language | [Python, OCaml, Rust and Go](../../1-using-qubix-os/6-apps/22-programming-languages.md) |
| [Trace, Bank Shot, Key Lab, Snake, Tank Battle, Road Fighter](23-games.md) | They are games. | | [Games and Demos](../../1-using-qubix-os/6-apps/25-games.md) |
| [Starwave, Brickfall, Apex, Gridlock, Overclock](23-games.md#the-arcade-games) | They are arcade games: four without an end, and Apex with races. | | [Arcade Games](../../1-using-qubix-os/6-apps/27-arcade-games.md) |
| [Tank Battle for Two](24-tank-battle-for-two.md) | Two devices play together. | A Second Device, and for the Radio [the Same Cap](../5-hardware.md) | [Tank Battle for Two](../../1-using-qubix-os/6-apps/26-tank-battle-for-two.md) |
| [Catalogue, Christmas Tree, Firework](23-games.md) | They show what the screen can do. | | [Games and Demos](../../1-using-qubix-os/6-apps/25-games.md) |

[Official Apps](../3-system/19-official-apps.md) aren't part of Qubix OS, but run on it. The guide for users is [Official Apps](../../1-using-qubix-os/6-apps/08-official-apps.md).

## Rules for All Apps

- **An app is a process of its own.** It draws frames and reads key events, in the same way on the device and in the emulator.
  [How an App Works](../../2-making-apps/07-how-an-app-works.md) explains it.
- **Each app is one folder** in `apps/`, with an `app.conf`, an icon and its source. Python, OCaml, Rust and Go share `apps/python`, and Catalogue is a template. Zig apps use the kit directly, and C++, Rust and OCaml through its C interface.
- **Esc and Tab** mean the same everywhere, as [System Keys](../3-system/05-system-keys.md) describes.
- **Colours** come from the roles of the [theme](../2-design-principles.md#themes), never as fixed values. Only artwork, such as photos, Christmas Tree and Firework, has colours of its own.
- **Every text field** takes [English and Pinyin](../3-system/10-chinese-input.md), except those for passwords and other secrets, and the name of the sender in Messages.
- **Behind another app** an app is paused, unless its `app.conf` says `background = yes`. Then it goes on without drawing and without keys.
  [How Apps Run](../3-system/15-how-apps-run.md) has the details.
- **An app keeps its own settings** in files in `~/.config/qubix`. Settings keeps lines that it doesn't know in `settings.conf`, so apps can have lines there too, such as `store-url`,
  `speech-model` and `speech-language`. The file has room for 8 KB. When it is longer or can't be read, Settings saves nothing and says so, and the file stays as it is. Of a longer one, only the lines count that are whole within the first 8,192 bytes.

## Installed Apps

![Home shows two installed apps on a page after the built-in ones.](../../pictures/home-installed.png)

- An installed app comes on Home after the built-in ones, with its own icon. Several new ones come in order of name.
- Home shows up to 96, and [no more can be installed](../3-system/15-how-apps-run.md#where-installed-apps-are). One with a name that Qubix OS uses itself isn't shown.
- It starts with the theme and the state of the device. Esc on its first screen quits it, and Home comes back with its tile selected.

[The ./qubix Command](../../2-making-apps/06-qubix-command.md) installs apps. These are its choices, from Dec 22, 2026:

| Choice | Why |
| --- | --- |
| `install --device` puts an app on the Qubix OS that runs at the moment: the [test copy](../../glossary.md), or else the installed one. | Nobody should have to know in which folder each keeps its apps. |
| `package --install` makes the package and installs it over USB, also over the same version. | One command is enough to keep Qubix OS. `apt` alone skips a package of the same version, or takes the one of the repository. |
| `push <app>` always takes the app along to the test copy. | It opens the app there next. |
| `log` shows the installed Qubix OS while that runs. | The question is what happened on the screen just now. |
| Only the user may write to what these commands copy. | ADB's shell lets everyone write to new files by default, and these are programs. |

**Tested** with stand-ins and on the device, where a new app was installed on the installed Qubix OS, opened from Search and removed.

## The Programs of the Built-in Apps

The root build makes each app in `apps/<name>` as `qubix-<name>`, beside `qubix-system`, which opens it from its tile. Each also builds on its own in its folder. A built-in tile without its program shows a placeholder.

**The Catalogue and the apps in Rust** show on Home only when their program is there. `qubix-catalogue` is the app in `templates/zig`. Christmas Tree, Firework, Snake, Tank Battle, Road Fighter and the arcade games need Rust, and a build without Rust leaves them
out and says so. For the device, Rust needs its library once: `rustup target add aarch64-unknown-linux-gnu`. A release for Windows has none of them. A package that is built without Rust has none of them either.

## Samples for Hardware That Isn't There

The emulator has no caps, and tests run **headless**, without a screen. These variables give an app a sample, or a stand-in for a program or a device.
[Sample Hardware](../../2-making-apps/06-qubix-command.md#sample-hardware) has the ones to try first, ready to copy.

| Variable | App | What It Gives |
| --- | --- | --- |
| `QUBIX_HARDWARE` | All Apps | It says whether an app may use the real hardware and change the system. `real` allows it in the emulator, except turning the computer off, and `none` forbids it on the device. Without it only the device allows it. |
| `QUBIX_LINUX_ROOT` | Apps That Read Files of Linux, Such as Network | It gives a folder that stands in for `/`, such as `apps/network/sample`. |
| `QUBIX_WIFI_SCAN` | Network | It gives a file in the format of `iw dev wlan0 scan`. |
| `QUBIX_SSH_PINS` | SSH | It gives the file of pinned hosts. |
| `QUBIX_TAILSCALE_SAMPLE` | Tailscale | It gives a folder of `tailscale` outputs, such as `apps/tailscale/sample`. Without it the app does nothing in the emulator. |
| `QUBIX_GPS` | GPS | It gives another serial port, or a file of NMEA sentences, played a second at a time. Without it GPS reads nothing in the emulator. |
| `QUBIX_MESSAGES_RADIO` | Messages | It gives the radio, `lora` or `sub-ghz`. |
| `QUBIX_LORA_SIM` | Messages, Tank Battle | It gives a simulated radio, with settings of its own. It can be `peer` for a peer that writes, talks aloud in a made-up voice and says back what you say, or a folder that two copies share. |
| `QUBIX_LORA_FAULTS` | Messages | It gives loss, late packets and a busy channel, such as `loss=20,late=500,busy=10`. |
| `QUBIX_LORA_REGION`, `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | Messages | They give the region for this run, which the user still confirms with a real radio, and where an unknown one sends nothing. They also give the settings of the simulated radio such as `sf9-125`, and the SPI device of the cap. |
| `QUBIX_RADIO` | Listener | It gives a recording of signal strengths, such as `apps/listener/src/sample.rec`. |
| `QUBIX_NFC_SIM` | NFC | It gives a folder of tag images, such as `apps/nfc/sample/tags`. `t` taps. |
| `QUBIX_IR_SIM`, `QUBIX_IR_SENT` | Infrared, Tank Battle | They give recorded timings to learn from, and a file that records what is sent. For a game between two copies, `QUBIX_IR_SIM` is a folder that they share. |
| `QUBIX_AUDIO_IN` | Recorder, Scope, Messages | It gives a WAV file, `tone:440`, `tone:440:clip`, `tone:220:bursts`, `silence`, or `none` for no microphone. Without it the emulator has no microphone. |
| `QUBIX_AUDIO_OUT` | Music, Recorder, Tracker, Messages, Radio, and the Games in Rust | It gives the player to use: `pacat`, `aplay`, `play`, `ffmpeg` or `afplay`. `none` or `off` is silent. The games in Rust know only the first three. |
| `QUBIX_MUSIC` | Music, NFC | It gives another Music folder. |
| `QUBIX_HEADPHONES` | Music | It gives a file with `1` while headphones are plugged in, and `0` when not. |
| `QUBIX_WPCTL` | Music, Settings | It gives the program that sets the volume and mutes another device, instead of `wpctl`. |
| `DBUS_SYSTEM_BUS_ADDRESS` | Music | It gives another D-Bus to look for BlueZ on. It counts only where `QUBIX_HARDWARE` allows the hardware, so in the emulator only with `real`. |
| `QUBIX_SEASONAL_DATE` | Home, Christmas Tree, Firework | It gives the date that counts for [the seasonal apps on the last page](../3-system/01-home-screen.md#the-last-page) and for the year in the greetings, such as `2026-12-26`. The clock doesn't change. |
| `QUBIX_CAMERA` | Camera | It can be `scene` for a drawn scene, a PNG file, `rpicam` or `/dev/videoN`. |
| `QUBIX_WHISPER`, `QUBIX_WHISPER_MODEL` | Recorder | They give the program that turns speech into text, and its model. |
| `QUBIX_STORE`, `QUBIX_STORE_URL` | Store | They give a folder of apps such as `apps/store/sample/store`, or its web address. |
| `QUBIX_STORE_OFFICIAL` | Store | It gives another official catalogue: a file such as `apps/store/sample/official/registry.json`, or a web address. |
| `QUBIX_ELEMENTS` | Satellites | It gives a file of orbits, or `sample` for invented satellites. |
| `QUBIX_CURL` | Satellites | It gives the program to fetch with, instead of `curl`. |
| `QUBIX_ADSB` | Aircraft | It gives a file of messages in the format of `rtl_adsb`, or `sample` for invented aircraft. |
| `QUBIX_SDR` | Radio | It can be `sample` for an invented band, which the emulator shows by itself. |
| `QUBIX_RTL_ADSB`, `QUBIX_RTL_TCP` | Aircraft, Radio | They give the program that runs the receiver, instead of `rtl_adsb` or `rtl_tcp`. |
| `QUBIX_LANGUAGE` | Python, OCaml, Rust, Go | It gives the language, which otherwise comes from the name of the program. |

**Next:** [Settings](01-settings.md) · **Back:** [Changing Qubix OS](../README.md)

# The Design of the Apps

What each app of Qubix OS does, why it is as it is, and the rules that hold for all of them.

## All Apps

In the order of Home. The name leads to the page about the design, and the last column to the guide for users.

| App | What It Does | Needs | Guide |
| --- | --- | --- | --- |
| [Settings](01-settings.md) | The settings of the device and of Qubix OS. | | [use](../../1-using-qubix-os/5-settings.md) |
| [Files](02-files.md) | Browses, copies and moves files. | | [use](../../1-using-qubix-os/6-apps/01-files.md) |
| [Terminal](03-terminal.md) | Runs the Linux shell. | | [use](../../1-using-qubix-os/6-apps/21-terminal.md) |
| [Network](04-network-ssh-and-tailscale.md) | Shows the connection, addresses and Wi-Fi channels. | | [use](../../1-using-qubix-os/6-apps/18-network.md) |
| [SSH](04-network-ssh-and-tailscale.md#ssh) | Opens a shell on another computer. | | [use](../../1-using-qubix-os/6-apps/19-ssh.md) |
| [Tailscale](04-network-ssh-and-tailscale.md#tailscale) | Shows the devices of your Tailscale network. | The Tailscale client. | [use](../../1-using-qubix-os/6-apps/20-tailscale.md) |
| [Keyboard](05-keyboard.md) | Types and moves the pointer on another computer. | Bluetooth LE, or a USB data cable. | [use](../../1-using-qubix-os/6-apps/09-keyboard.md) |
| [GPS](06-gps.md) | Shows position, satellites and speed, and records a track. | [LoRa cap](../5-hardware.md) | [use](../../1-using-qubix-os/6-apps/11-gps.md) |
| [Messages](07-messages.md) | Sends texts and voice between two devices. | [LoRa cap](../5-hardware.md) | [use](../../1-using-qubix-os/6-apps/15-messages.md) |
| [Listener](08-listener.md) | Compares radio channels and follows a signal. It only receives. | [CC1101 cap](../5-hardware.md) | [use](../../1-using-qubix-os/6-apps/16-listener.md) |
| [NFC](09-nfc.md) | Reads tags and shares content. | [CC1101 cap](../5-hardware.md) | [use](../../1-using-qubix-os/6-apps/17-nfc.md) |
| [Infrared](10-infrared.md) | Is a remote control, and learns from others. | | [use](../../1-using-qubix-os/6-apps/10-infrared.md) |
| [Music](11-music.md) | Plays songs, and sound over Bluetooth. | | [use](../../1-using-qubix-os/6-apps/04-music.md) |
| [Camera](12-camera.md) | Takes Photos | | [use](../../1-using-qubix-os/6-apps/05-camera.md) |
| [Recorder](13-recorder.md) | Records Sound | | [use](../../1-using-qubix-os/6-apps/06-recorder.md) |
| [Scope](14-scope.md) | Shows sound as a wave and a spectrum. | | [use](../../1-using-qubix-os/6-apps/24-scope.md) |
| [Tracker](15-tracker.md) | Makes music from patterns. | | [use](../../1-using-qubix-os/6-apps/23-tracker.md) |
| [Store](16-store.md) | Finds and installs apps. | A Network | [use](../../1-using-qubix-os/6-apps/07-store.md) |
| [Calculator](17-calculator.md) | Calculates, draws graphs and converts units. | | [use](../../1-using-qubix-os/6-apps/03-calculator.md) |
| [Satellites](18-satellites.md) | Says when satellites pass and where to look. | A network, only to fetch orbits. | [use](../../1-using-qubix-os/6-apps/12-satellites.md) |
| [Aircraft](19-aircraft.md) | Shows the aircraft around you. | A USB receiver with an RTL2832U chip, and the package `rtl-sdr`. | [use](../../1-using-qubix-os/6-apps/13-aircraft.md) |
| [Radio](20-radio.md) | Plays FM, narrow FM and AM. | The same as Aircraft. | [use](../../1-using-qubix-os/6-apps/14-radio.md) |
| [Editor](21-editor.md) | Edits text and code. | | [use](../../1-using-qubix-os/6-apps/02-editor.md) |
| [Python, OCaml, Rust, Go](22-programming-languages.md) | Run code in each language. | The tools of the language. | [use](../../1-using-qubix-os/6-apps/22-programming-languages.md) |
| [Trace, Bank Shot, Key Lab](23-games.md) | Three Games | | [use](../../1-using-qubix-os/6-apps/25-games.md) |
| [Catalogue, Christmas Tree](23-games.md) | Demos | | [use](../../1-using-qubix-os/6-apps/25-games.md) |

[Official Apps](../3-system/19-official-apps.md) aren't part of Qubix OS, but run on it: [use](../../1-using-qubix-os/6-apps/08-official-apps.md).

## Rules for All Apps

- **An app is a process of its own.** It draws frames and reads key events, in the same way on the device and in the emulator:
  [How an App Works](../../2-making-apps/07-how-an-app-works.md).
- **Each app is one folder** in `apps/`, with an `app.conf`, an icon and its source. Zig apps use the kit directly, and C++, Rust and OCaml through its C interface.
- **Esc and Tab** mean the same everywhere: [System Keys](../3-system/05-system-keys.md).
- **Colours** come from the roles of the [theme](../2-design-principles.md#themes), never as fixed values. Only artwork, such as photos and Christmas Tree, has colours of its own.
- **Every text field** takes [English and Pinyin](../3-system/10-chinese-input.md).
- **Behind another app** an app is paused, unless its `app.conf` says `background = yes`. Then it goes on without drawing and without keys:
  [How Apps Run](../3-system/15-how-apps-run.md).
- **An app keeps its own settings** in files in `~/.config/qubix`. Settings keeps lines that it doesn't know in `settings.conf`, so apps can have lines there too, such as `store-url` and
  `speech-model`.

## Installed Apps

![Home with two installed apps on a page after the built-in ones](../../pictures/home-installed.png)

- An installed app comes on Home after the built-in ones, with its own icon. Several new ones come in order of name.
- Home shows up to 96. One with the name of a built-in app isn't shown twice.
- It starts with the theme and the state of the device. Esc on its first screen quits it, and Home comes back with its tile selected.

[The ./qubix Command](../../2-making-apps/06-qubix-command.md) installs apps. Its choices, from Dec 22, 2026:

| Choice | Why |
| --- | --- |
| `install --device` puts an app on the Qubix OS that runs at the moment: the [test copy](../../glossary.md), or else the installed one. | Nobody should have to know in which folder each keeps its apps. |
| `package --install` makes the package and installs it over USB, also over the same version. | One command is enough to keep Qubix OS. `apt` alone skips a package of the same version. |
| `push <app>` always takes the app along to the test copy. | It opens the app there next. |
| `log` shows the installed Qubix OS while that runs. | The question is what happened on the screen just now. |
| Only the user may write to what these commands copy. | ADB's shell lets everyone write to new files by default, and these are programs. |

**Tested** with stand-ins and on the device, where a new app was installed on the installed Qubix OS, opened from Search and removed.

## The Programs of the Built-in Apps

The root build makes each app in `apps/<name>` as `qubix-<name>`, beside `qubix-system`, which opens it from its tile. Each also builds on its own in its folder. A built-in tile without its program shows a placeholder.

**The demos** show on Home only when their program is there. `qubix-catalogue` is the app in `templates/zig`. `qubix-christmas-tree` needs Rust, and a build without Rust leaves it out and says so. For the
device, Rust needs its library once: `rustup target add aarch64-unknown-linux-gnu`. A release for Windows has no Christmas Tree.

## Samples for Hardware That Isn't There

The emulator has no caps, and tests run **headless**, without a screen. These variables give an app a sample, or a stand-in for a program or a device.
[Sample hardware](../../2-making-apps/06-qubix-command.md#sample-hardware) has the ones to try first, ready to copy.

| Variable | App | What It Gives |
| --- | --- | --- |
| `QUBIX_LINUX_ROOT` | Those that read files of Linux, such as Network. | A folder that stands in for `/`, such as `apps/network/sample`. |
| `QUBIX_WIFI_SCAN` | Network | A file in the format of `iw dev wlan0 scan`. |
| `QUBIX_SSH_PINS` | SSH | The file of pinned hosts. |
| `QUBIX_TAILSCALE_SAMPLE` | Tailscale | A folder of `tailscale` outputs, such as `apps/tailscale/sample`. |
| `QUBIX_GPS` | GPS | Another serial port, or a file of NMEA sentences, played a second at a time. |
| `QUBIX_LORA_SIM` | Messages | `peer` for a peer that writes, talks and says back what you say, or a folder that two copies share. |
| `QUBIX_LORA_FAULTS` | Messages | Loss, late packets and a busy channel, such as `loss=20,late=500,busy=10`. |
| `QUBIX_LORA_REGION`, `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | Messages | The region, the radio settings such as `sf9-125`, and the SPI device of the cap. |
| `QUBIX_RADIO` | Listener | A recording of signal strengths, such as `apps/listener/src/sample.rec`. |
| `QUBIX_NFC_SIM` | NFC | A folder of tag images, such as `apps/nfc/sample/tags`. `t` taps. |
| `QUBIX_IR_SIM`, `QUBIX_IR_SENT` | Infrared | Recorded timings to learn from, and a file that records what is sent. |
| `QUBIX_AUDIO_IN` | Recorder, Scope, Messages. | A WAV file, `tone:440`, `tone:440:clip`, `tone:220:bursts` or `silence`. |
| `QUBIX_AUDIO_OUT` | Music, Recorder, Tracker, Messages, Radio. | The player to use: `pacat`, `aplay`, `play` or `afplay`. `none` or `off` is silent. |
| `QUBIX_MUSIC` | Music, NFC | Another Music folder. |
| `QUBIX_HEADPHONES` | Music | A file with `1` while headphones are plugged in, and `0` when not. |
| `QUBIX_WPCTL` | Music | The program that mutes another device, instead of `wpctl`. |
| `DBUS_SYSTEM_BUS_ADDRESS` | Music | A D-Bus to look for BlueZ on, instead of the invented device. |
| `QUBIX_CAMERA` | Camera | `scene` for a drawn scene, a PNG file, `rpicam` or `/dev/videoN`. |
| `QUBIX_WHISPER`, `QUBIX_WHISPER_MODEL` | Recorder | The program that turns speech into text, and its model. |
| `QUBIX_STORE`, `QUBIX_STORE_URL` | Store | A folder of apps such as `apps/store/sample/store`, or its web address. |
| `QUBIX_STORE_OFFICIAL` | Store | Another official catalogue: a file such as `apps/store/sample/official/registry.json`, or a web address. |
| `QUBIX_ELEMENTS` | Satellites | A file of orbits, or `sample` for invented satellites. |
| `QUBIX_CURL` | Satellites | The program to fetch with, instead of `curl`. |
| `QUBIX_ADSB` | Aircraft | A file of messages in the format of `rtl_adsb`, or `sample` for invented aircraft. |
| `QUBIX_SDR` | Radio | `sample` for an invented band, which the emulator shows by itself. |
| `QUBIX_RTL_ADSB`, `QUBIX_RTL_TCP` | Aircraft, Radio | The program that runs the receiver, instead of `rtl_adsb` or `rtl_tcp`. |
| `QUBIX_LANGUAGE` | Python, OCaml, Rust, Go. | The language, which otherwise comes from the name of the program. |

**Next:** [Settings](01-settings.md) · **Back:** [Changing Qubix OS](../README.md)

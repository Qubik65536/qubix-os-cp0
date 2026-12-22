# The design of the apps

What each app of Qubix OS does, why it is as it is, and the rules that hold for all of them.

## All apps

In the order of Home. The name leads to the page about the design, and the last column to the guide for users.

| App | What it does | Needs | Guide |
| --- | --- | --- | --- |
| [Settings](settings.md) | the settings of the device and of Qubix OS | | [use](../../use/settings.md) |
| [Files](files.md) | browses, copies and moves files | | [use](../../use/apps/files.md) |
| [Terminal](terminal.md) | runs the Linux shell | | [use](../../use/apps/terminal.md) |
| [Network](network.md) | shows the connection, addresses and Wi-Fi channels | | [use](../../use/apps/network.md) |
| [SSH](network.md#ssh) | opens a shell on another computer | | [use](../../use/apps/ssh.md) |
| [Tailscale](network.md#tailscale) | shows the devices of your Tailscale network | the Tailscale client | [use](../../use/apps/tailscale.md) |
| [Keyboard](keyboard.md) | types and moves the pointer on another computer | Bluetooth LE, or a USB data cable | [use](../../use/apps/keyboard.md) |
| [GPS](gps.md) | shows position, satellites and speed, and records a track | [LoRa cap](../hardware.md) | [use](../../use/apps/gps.md) |
| [Messages](messages.md) | sends texts and voice between two devices | [LoRa cap](../hardware.md) | [use](../../use/apps/messages.md) |
| [Listener](listener.md) | compares radio channels and follows a signal. It only receives | [CC1101 cap](../hardware.md) | [use](../../use/apps/listener.md) |
| [NFC](nfc.md) | reads tags and shares content | [CC1101 cap](../hardware.md) | [use](../../use/apps/nfc.md) |
| [Infrared](infrared.md) | is a remote control, and learns from others | | [use](../../use/apps/infrared.md) |
| [Music](music.md) | plays songs, and sound over Bluetooth | | [use](../../use/apps/music.md) |
| [Camera](camera.md) | takes photos | | [use](../../use/apps/camera.md) |
| [Recorder](recorder.md) | records sound | | [use](../../use/apps/recorder.md) |
| [Scope](scope.md) | shows sound as a wave and a spectrum | | [use](../../use/apps/scope.md) |
| [Tracker](tracker.md) | makes music from patterns | | [use](../../use/apps/tracker.md) |
| [Store](store.md) | finds and installs apps | a network | [use](../../use/apps/store.md) |
| [Calculator](calculator.md) | calculates, draws graphs and converts units | | [use](../../use/apps/calculator.md) |
| [Satellites](satellites.md) | says when satellites pass and where to look | a network, only to fetch orbits | [use](../../use/apps/satellites.md) |
| [Aircraft](aircraft.md) | shows the aircraft around you | a USB receiver with an RTL2832U chip, and the package `rtl-sdr` | [use](../../use/apps/aircraft.md) |
| [Radio](radio.md) | plays FM, narrow FM and AM | the same as Aircraft | [use](../../use/apps/radio.md) |
| [Editor](editor.md) | edits text and code | | [use](../../use/apps/editor.md) |
| [Python, OCaml, Rust, Go](code.md) | run code in each language | the tools of the language | [use](../../use/apps/code.md) |
| [Trace, Bank Shot, Key Lab](games.md) | three games | | [use](../../use/apps/games.md) |
| [Catalogue, Christmas Tree](games.md) | demos | | [use](../../use/apps/games.md) |

[Official apps](../system/official-apps.md) aren't part of Qubix OS, but run on it: [use](../../use/apps/official-apps.md).

## Rules for all apps

- **An app is a process of its own.** It draws frames and reads key events, in the same way on the device and in the emulator:
  [how an app works](../../make/how-an-app-works.md).
- **Each app is one folder** in `apps/`, with an `app.conf`, an icon and its source. Zig apps use the kit directly, and C++, Rust and OCaml through its C interface.
- **Esc and Tab** mean the same everywhere: [keys of the system](../system/keys.md).
- **Colours** come from the roles of the [theme](../principles.md#themes), never as fixed values. Only artwork, such as photos and Christmas Tree, has colours of its own.
- **Every text field** takes [English and Pinyin](../system/chinese-input.md).
- **Behind another app** an app is paused, unless its `app.conf` says `background = yes`. Then it goes on without drawing and without keys:
  [how apps run](../system/running-apps.md).
- **An app keeps its own settings** in files in `~/.config/qubix`. Settings keeps lines that it doesn't know in `settings.conf`, so apps can have lines there too, such as `store-url` and
  `speech-model`.

## Installed apps

![Home with two installed apps on a page after the built-in ones](../../pictures/home-installed.png)

- An installed app comes on Home after the built-in ones, with its own icon. Several new ones come in order of name.
- Home shows up to 96. One with the name of a built-in app isn't shown twice.
- It starts with the theme and the state of the device. Esc on its first screen quits it, and Home comes back with its tile selected.

[The ./qubix command](../../make/commands.md) installs apps. Its choices, from Dec 22, 2026:

| Choice | Why |
| --- | --- |
| `install --device` puts an app on the Qubix OS that runs at the moment: the [test copy](../../words.md), or else the installed one | Nobody should have to know in which folder each keeps its apps |
| `package --install` makes the package and installs it over USB, also over the same version | One command is enough to keep Qubix OS. `apt` alone skips a package of the same version |
| `push <app>` always takes the app along to the test copy | It opens the app there next |
| `log` shows the installed Qubix OS while that runs | The question is what happened on the screen just now |
| Only the user may write to what these commands copy | ADB's shell lets everyone write to new files by default, and these are programs |

**Tested** with stand-ins and on the device, where a new app was installed on the installed Qubix OS, opened from Search and removed.

## The programs of the built-in apps

The root build makes each app in `apps/<name>` as `qubix-<name>`, beside `qubix-system`, which opens it from its tile. Each also builds on its own in its folder. A built-in tile without its program shows a placeholder.

**The demos** show on Home only when their program is there. `qubix-catalogue` is the app in `templates/zig`. `qubix-christmas-tree` needs Rust, and a build without Rust leaves it out and says so. For the
device, Rust needs its library once: `rustup target add aarch64-unknown-linux-gnu`. A release for Windows has no Christmas Tree.

## Samples for hardware that isn't there

The emulator has no caps, and tests run **headless**, without a screen. These variables give an app a sample, or a stand-in for a program or a device.
[Sample hardware](../../make/commands.md#sample-hardware) has the ones to try first, ready to copy.

| Variable | App | What it gives |
| --- | --- | --- |
| `QUBIX_LINUX_ROOT` | those that read files of Linux, such as Network | a folder that stands in for `/`, such as `apps/network/sample` |
| `QUBIX_WIFI_SCAN` | Network | a file in the format of `iw dev wlan0 scan` |
| `QUBIX_SSH_PINS` | SSH | the file of pinned hosts |
| `QUBIX_TAILSCALE_SAMPLE` | Tailscale | a folder of `tailscale` outputs, such as `apps/tailscale/sample` |
| `QUBIX_GPS` | GPS | another serial port, or a file of NMEA sentences, played a second at a time |
| `QUBIX_LORA_SIM` | Messages | `peer` for a peer that writes, talks and says back what you say, or a folder that two copies share |
| `QUBIX_LORA_FAULTS` | Messages | loss, late packets and a busy channel, such as `loss=20,late=500,busy=10` |
| `QUBIX_LORA_REGION`, `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | Messages | the region, the radio settings such as `sf9-125`, and the SPI device of the cap |
| `QUBIX_RADIO` | Listener | a recording of signal strengths, such as `apps/listener/src/sample.rec` |
| `QUBIX_NFC_SIM` | NFC | a folder of tag images, such as `apps/nfc/sample/tags`. `t` taps |
| `QUBIX_IR_SIM`, `QUBIX_IR_SENT` | Infrared | recorded timings to learn from, and a file that records what is sent |
| `QUBIX_AUDIO_IN` | Recorder, Scope, Messages | a WAV file, `tone:440`, `tone:440:clip`, `tone:220:bursts` or `silence` |
| `QUBIX_AUDIO_OUT` | Music, Recorder, Tracker, Messages, Radio | the player to use: `pacat`, `aplay`, `play` or `afplay`. `none` or `off` is silent |
| `QUBIX_MUSIC` | Music, NFC | another Music folder |
| `QUBIX_HEADPHONES` | Music | a file with `1` while headphones are plugged in, and `0` when not |
| `QUBIX_WPCTL` | Music | the program that mutes another device, instead of `wpctl` |
| `DBUS_SYSTEM_BUS_ADDRESS` | Music | a D-Bus to look for BlueZ on, instead of the invented device |
| `QUBIX_CAMERA` | Camera | `scene` for a drawn scene, a PNG file, `rpicam` or `/dev/videoN` |
| `QUBIX_WHISPER`, `QUBIX_WHISPER_MODEL` | Recorder | the program that turns speech into text, and its model |
| `QUBIX_STORE`, `QUBIX_STORE_URL` | Store | a folder of apps such as `apps/store/sample/store`, or its web address |
| `QUBIX_STORE_OFFICIAL` | Store | another official catalogue: a file such as `apps/store/sample/official/registry.json`, or a web address |
| `QUBIX_ELEMENTS` | Satellites | a file of orbits, or `sample` for invented satellites |
| `QUBIX_CURL` | Satellites | the program to fetch with, instead of `curl` |
| `QUBIX_ADSB` | Aircraft | a file of messages in the format of `rtl_adsb`, or `sample` for invented aircraft |
| `QUBIX_SDR` | Radio | `sample` for an invented band, which the emulator shows by itself |
| `QUBIX_RTL_ADSB`, `QUBIX_RTL_TCP` | Aircraft, Radio | the program that runs the receiver, instead of `rtl_adsb` or `rtl_tcp` |
| `QUBIX_LANGUAGE` | Python, OCaml, Rust, Go | the language, which otherwise comes from the name of the program |

Next: [Settings](settings.md) · Back to [How Qubix OS works](../README.md)

# The design of the apps

## Apps

An app is a process that writes frames into a framebuffer and reads input events. The device and the
emulator provide the same two interfaces. [How it works](../../make/how-an-app-works.md) shows the
details.

The kit provides the canvas, text, widgets, themes and events. It also tells an app which
[tour example](../system/first-start.md#first-boot-and-keyboard-guide) it was opened for, and lets it report that example done. It is
written in Zig; C++, Rust and OCaml use it through bindings to its C interface. An app may skip the kit. Command-line programs run in
[Terminal](terminal.md#design).

**Built.** All Qubix text inputs share [English and Pinyin input](../system/chinese-input.md#simplified-chinese-input),
through the kit's text field and its language bindings.

Each app is one folder with an `app.conf`, an icon and the source. The commands work for
Zig, C++, Rust and OCaml. OCaml apps have no device build yet. `new` creates a small Counter
app, or with `--catalogue` the catalogue of demos ([App templates](../system/templates.md#app-templates)).

```
./qubix new rust pixel-pet     create apps/pixel-pet, a Counter app with a test
./qubix run pixel-pet          install it and open it from Home in the emulator
./qubix install pixel-pet      build it and put it on Home
./qubix uninstall pixel-pet    take it off Home
./qubix test pixel-pet         run its tests
./qubix push pixel-pet         build Qubix OS and the app for the device, send them, open the app
```

`push` reaches the device over ADB, through USB-C. It puts Qubix OS in `~/qubix-dev` on the
device, stops the stock launcher, opens Qubix OS with the app in front and the greeting
skipped, and starts the stock launcher again when Qubix OS quits, also after a crash. Without
an app, it opens Home, with the greeting the first time. Everything Qubix OS writes there
stays in `~/qubix-dev/home`, so deleting `~/qubix-dev` removes every trace. Four more
commands help with checks on the device:

```
./qubix stop                   quit Qubix OS on the device; the stock launcher comes back
./qubix log                    show what Qubix OS wrote to its standard error
./qubix screenshot             save the screen as a PNG in the temporary folder
./qubix key h i enter          press keys on the device: ctrl+c, or esc:3200 to hold Esc
```

**Built on Dec 22, 2026; tested with stand-ins and on the device,** where a new app was installed on the installed Qubix OS,
opened from Search and removed.

| Choice | Why |
| --- | --- |
| `install --device` puts an app on the Qubix OS that you use at the moment: the [test copy](../../words.md) while it runs, or else the installed one | Nobody should have to know in which folder each keeps its apps. Before, an app always went to the test copy, where the installed Qubix OS never looks |
| `package --install` makes the package and installs it over USB, also over the same version | To keep Qubix OS took three commands, and `push`, the only short one, sent a test copy. `apt` alone skips a package of the same version |
| `push <app>` always takes the app along to the test copy | It opens the app there next |
| `log` shows the installed Qubix OS while that runs | The question is what happened on the screen just now |
| Only the user may write to what these commands copy | ADB's shell lets everyone write to new files by default, and these are programs |

### Installed apps

![Home with two installed apps on a page after the built-in ones](../../pictures/home-installed.png)

**Built.** An installed app appears on Home after the pages of the built-in apps, at the end.
Several new ones come in order of name. [Move](../system/home.md#the-menu-of-a-tile) puts them where you like,
and a removed app leaves its place. Home shows up to 96. An app with the name of a built-in one
isn't shown twice. Its tile shows the app's own icon, and a [long name](../system/home.md#long-names) scrolls
while it is selected. Enter opens the app, and it
gets the screen and the keys. Esc on its first screen quits it, and Home comes back with
its tile selected. Holding Esc from anywhere goes Home and keeps it paused for the
[app switcher](../system/app-switcher.md). The app starts with the theme and
the device state of the system.

An app that works in the background has a line `background = yes` in its `app.conf`.
It keeps running when it leaves the front, but draws nothing and gets no keys until it
comes back. Every other app is paused. Of the built-in apps, GPS keeps recording,
Messages keeps receiving, Files finishes a copy, Terminal keeps its jobs running, the recorder keeps recording,
and Music, Radio and the tracker keep playing. Camera finishes saving a photo and frees the camera for other
programs. A Zig app can have `focused` to know when it leaves the
front and comes back ([how it works](../../make/how-an-app-works.md)).

`./qubix run` installs the app, starts Qubix OS in the emulator and opens the app at
once, so trying a change takes one command. The emulator shows `… has quit` over the
last frame when a program it runs on its own ends, and a key starts it again. Tested in
the emulator, headless and on the device. Holding Tab locks while an app
runs, and the app waits, paused, behind the lock screen.

Underneath it uses `zig build`, `cargo`, `dune`, and Zig's compiler for C++. Demos and small apps
live in `apps/`; the command also takes a path to a folder anywhere else.

### Sample apps

**Christmas tree** (`apps/christmas-tree`, Rust). A turning tree of about 7,000 glowing
particles around a spiral ribbon, with fairy lights in Christmas colours, sparkles, falling
snow and shooting stars. Every pixel is computed by the app and drawn by the kit as an image.
The scene is artwork, like a photo, so its palettes have colours of their own: **Dusk**, from
#56728B at the ground to #FF7E30 at the top, then Lavender, Gold, Ice, Rose and Mint on a black
sky, and **Theme**, which takes main, highlight and the background from the theme. Enter goes
to the next palette, and 1 to 7 choose one. Z/C spin the tree, Space pauses it, F/X loosen or
tighten the cloud, S changes the snow and L turns the lights off. Each change shows its new
value at the bottom for a moment, such as `Snow Heavy`. Fn+H opens a card with every key and
its value; Esc closes it, and Esc again quits. Text over the scene uses the theme's colour
roles. The palette and the other choices, except a pause, are kept in
`~/.config/qubix/christmas-tree.conf`. Tested headless, and opened on the device on Dec 21, 2026. It comes
with the system, on the page of [demos](../system/home.md#pages), when Rust is there to build it. `./qubix run
christmas-tree` builds and opens it alone.

## Tools in the first version

Each tool has a first version; its section says what works and what is still planned. The
[design review](../plan.md#design-review) tracks other candidates. The sketches show the design
from before. The list follows the
[core apps in step 6](../plan.md#6-core-apps), then the
[network and hardware tools in step 7](../plan.md#7-network-and-hardware-tools).

| Tool | What it does | Needs |
| --- | --- | --- |
| [Settings](settings.md#design) | browse categories and choose the six [Quick Controls](../system/quick-controls.md#quick-access-to-settings) | |
| [Terminal](terminal.md#design) | open the local interactive Linux shell | |
| [Calculator](calculator.md#design) | scientific calculations, graphs, programmer tools and unit conversions | |
| [Files](files.md#design) | browse, copy and move files, and open them in Editor | |
| [Text Editor](editor.md#design) | edit several files, with syntax highlighting and crash recovery | |
| [App switcher](../system/app-switcher.md) | browse saved screens and resume an open app | |
| [Network](network.md#network) | local connection details, addresses and nearby Wi-Fi channels | |
| [SSH](network.md#ssh) | open a terminal session on another computer from a saved connection | |
| [Tailscale](network.md#tailscale) | browse devices on the active network and switch between saved networks | Tailscale client |
| [Keyboard and mouse](keyboard.md#design) | type and move the pointer on another computer | USB data cable or Bluetooth LE |
| [GPS](gps.md#design) | position, satellites, speed, and a saved track | [LoRa cap](../hardware.md#caps) |
| [Satellites](satellites.md#design) | the next passes, a live sky, what can be seen by eye, frequencies | a network, only to fetch orbits |
| [Aircraft](aircraft.md#design) | aircraft nearby on a radar and in a list | USB receiver with an RTL2832U, `rtl-sdr` |
| [Radio](radio.md#design) | FM broadcast, narrow FM and AM, with a spectrum | the same receiver and package |
| [LoRa messages](messages.md#design) | short texts and push-to-talk voice between two devices | [LoRa cap](../hardware.md#caps) |
| [Sub-GHz listener](listener.md#design) | compare channels, follow a signal and save readings | [CC1101 cap](../hardware.md#caps) |
| [NFC](nfc.md#design) | read tags, share content and play local albums with music cards | [CC1101 cap](../hardware.md#caps) |

The Sub-GHz listener receives only. NFC sharing uses the cap's separate
[NFC chip](../hardware.md#caps).

## Additional designs

The [design review](../plan.md#design-review) tracks which designs are agreed and which
are still proposals. None has been tested on the device.

## The programs of the built-in apps

The apps that come with the system live in `apps/<name>`, such as
[Calculator](../../../apps/calculator), and build on their own there. The root build also makes
each one as `qubix-<name>` beside `qubix-system`, which runs it from its Home tile in the
same way. A built-in tile without its program still shows a placeholder.

The demos come along the same way: `qubix-catalogue` is the app in `templates/zig`, and
`qubix-christmas-tree` is built by cargo. Home shows a demo only when its program is there, so
a build without Rust leaves the tree out and says so. For the device Rust needs its library
once: `rustup target add aarch64-unknown-linux-gnu`. A release for Windows has no tree. Without the
demo's program, an app of the same name that you installed shows with the installed apps.

Apps that read Linux
files, such as [Network](../../../apps/network), take `QUBIX_LINUX_ROOT`: a folder that stands in for
`/`, so the emulator can show simulated files such as `apps/network/sample`. [GPS](../../../apps/gps)
reads the cap's receiver, or with `QUBIX_GPS` another serial port, or a file of NMEA sentences
that it plays back a second at a time. The apps for hardware the emulator doesn't have use samples, chosen by variables:

| Variable | App | What it gives |
| --- | --- | --- |
| `QUBIX_WIFI_SCAN` | Network | a file in the format of `iw dev wlan0 scan` |
| `QUBIX_TAILSCALE_SAMPLE` | Tailscale | a folder of `tailscale` outputs, such as `apps/tailscale/sample` |
| `QUBIX_LORA_SIM` | Messages | `peer` for a peer in the app that texts, talks and says back what you say, or a folder that two copies share |
| `QUBIX_LORA_FAULTS`, `QUBIX_LORA_REGION` | Messages | loss, late packets and a busy channel, such as `loss=20,late=500,busy=10`; the region |
| `QUBIX_NFC_SIM` | NFC | a folder of tag images, such as `apps/nfc/sample/tags`; `t` taps |
| `QUBIX_RADIO` | Listener | a recording of signal strengths, such as `apps/listener/src/sample.rec` |
| `QUBIX_SSH_PINS` | SSH | the file of pinned hosts |
| `QUBIX_LANGUAGE` | Python, OCaml, Rust, Go | the language, which otherwise comes from the program's name |
| `QUBIX_IR_SIM`, `QUBIX_IR_SENT` | Infrared | recorded timings to learn from; a file that records what is sent |
| `QUBIX_AUDIO_IN` | Recorder, Scope, Messages | a WAV file, `tone:440`, `tone:440:clip`, `tone:220:bursts` or `silence` |
| `QUBIX_AUDIO_OUT` | Music, Recorder, Tracker, Messages, Radio | the player to use, `pacat`, `aplay`, `play` or `afplay`, or `none`/`off` for silence |
| `QUBIX_WHISPER`, `QUBIX_WHISPER_MODEL` | Recorder | the speech-to-text program and its model |
| `QUBIX_MUSIC` | Music, NFC | another Music folder |
| `QUBIX_HEADPHONES` | Music | a file that says `1` while headphones are plugged in, and `0` when not |
| `QUBIX_WPCTL` | Music | the program that mutes another device, instead of `wpctl` |
| `DBUS_SYSTEM_BUS_ADDRESS` | Music | a D-Bus to look for BlueZ on, instead of the invented device |
| `QUBIX_ELEMENTS` | Satellites | a file of elements to use instead of the fetched ones, or `sample` for invented satellites |
| `QUBIX_CURL` | Satellites | the program to fetch with, instead of `curl` |
| `QUBIX_ADSB` | Aircraft | a file of messages in the format of `rtl_adsb`, or `sample` for invented aircraft |
| `QUBIX_RTL_ADSB` | Aircraft | the program that runs the receiver, instead of `rtl_adsb` |
| `QUBIX_SDR` | Radio | `sample` for an invented band, which the emulator shows by itself |
| `QUBIX_RTL_TCP` | Radio | the program that runs the receiver, instead of `rtl_tcp` |
| `QUBIX_CAMERA` | Camera | `scene` for a drawn test scene, a PNG file, `rpicam` or `/dev/videoN` |
| `QUBIX_STORE`, `QUBIX_STORE_URL` | Store | a catalogue folder such as `apps/store/sample/store`, or its web address |
| `QUBIX_STORE_OFFICIAL` | Store | another official catalogue: a file such as `apps/store/sample/official/registry.json`, or a web address |

The settings file keeps lines it doesn't know, such as `store-url` or `speech-model`, when
Settings saves it, so apps can keep their own settings there.

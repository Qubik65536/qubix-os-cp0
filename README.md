# Qubix OS

![The emulator: a CardputerZero that shows the Qubix OS home screen](docs/pictures/banner.png)

**A pocket terminal for the [M5Stack CardputerZero](https://docs.m5stack.com/en/CardputerZero), and an emulator to try it on your desk.**

The CardputerZero is a Linux computer about the size of a credit card, with a keyboard and a tiny
screen. Qubix OS gives it one clear look, made for that keyboard and that screen: a home
screen like a terminal, a few good tools, and an easy way to add your own apps in Zig, C++,
Rust or OCaml.

## What works today

- **Home, All apps, Search, Quick Controls, the lock screen, the app switcher and help on Fn+H**,
  in two themes, with English and Pinyin typing.
- **A first version of every app:** Settings, Files, Terminal, Network, SSH, Tailscale, Keyboard,
  GPS, Messages, the Sub-GHz listener, NFC, Infrared, Calculator, Editor, Music, Recorder,
  Scope, Tracker, Camera, Satellites, Aircraft, Radio, Python, OCaml, Rust, Go, Store, and three games.
- **An emulator** with all 46 keys of the device, for macOS, Linux and Windows. It is built and
  tested on all three, but has only been used on macOS.
- **`./qubix`**, a command that creates apps, installs them in the emulator and on a device, and
  installs Qubix OS on the device.

> [!IMPORTANT]
> **Qubix OS first ran on a CardputerZero on Dec 21, 2026.** The apps that need no extra hardware
> were tried there. GPS, Messages, the listener, NFC and Infrared have only run with
> simulated hardware. Keyboard has typed on one iPhone over Bluetooth. Aircraft and Radio still need a test with a USB
> receiver. The volume and the brightness change the device. Settings also switches Wi-Fi
> and Bluetooth, which is still to try there. There is no published release.

| | |
| --- | --- |
| ![Home screen in the default theme](docs/pictures/home.png) | ![Second page in the orange theme](docs/pictures/home-second-page-orange.png) |
| The default theme | The orange theme, second page |
| ![Search](docs/pictures/search.png) | ![Lock screen](docs/pictures/lock.png) |
| Search | The lock screen |

## Try it on your computer

You need [Zig](https://ziglang.org/download/) 0.17 and Rust through
[rustup](https://rustup.rs). [Building](docs/make/set-up.md) has the commands to install them, and the
libraries that Linux needs. The first build takes a few minutes.

```sh
zig build
cd emulator
cargo run
```

| To | Do this |
| --- | --- |
| move | F X Z C, or the arrow keys |
| open, and go back | Enter, and Esc |
| search | Space, then type |
| move or hide a tile, give it a key | tap Tab on it |
| see all keys of a screen | click **fn** on the device, then **H** |
| open the side panel, with the skin, theme and simulated battery | right-click the device, or Cmd and . (Ctrl and . on Linux and Windows) |
| quit | Cmd Q (Ctrl Q on Linux and Windows) |

[Using Qubix OS](docs/use/README.md) explains the rest.

**In a browser, without building anything:** download [First-time setup](docs/walkthrough.html) or
the [UI kit catalogue](docs/catalogue.html) with **Download raw file** on GitHub and open it.

## Use it on a device

You also need OCaml 5 with dune for `./qubix`, and `adb`. Switch ADB on in the stock Settings, set the side switch to
**Slave** and connect the right USB-C port. Then, on the computer:

```sh
./qubix package --install    # installs Qubix OS on the device. The same command updates it
```

Qubix OS is then a tile in the stock launcher. Either one can start with the device, and removing Qubix OS brings everything
back. It has been tried on one device: see [Installing Qubix OS](docs/use/install.md).

**To change Qubix OS itself,** try your change with a [test copy](docs/make/commands.md#send-a-test-copy) first: `./qubix push`
sends it beside the Qubix OS that you use, and `./qubix stop` ends it.

## Make an app

```sh
./qubix new rust my-app            # or zig, cpp, ocaml; the app goes into apps/my-app
./qubix run my-app                 # builds it and opens it from Home in the emulator
./qubix install --device my-app    # puts it on Home on the device, after a push
```

The app starts as a small counter with a test. Add `--catalogue` to `new` for 72 demos to copy
from instead. OCaml apps run in the emulator only so far. [Making apps](docs/make/README.md) goes from
here to a finished app. Apps made with the official template run in Qubix OS too.

## Documentation

| I want to | Read | What is in it |
| --- | --- | --- |
| **use it** | [Using Qubix OS](docs/use/README.md) | the keys, the screens, and each app: what it does and what doesn't work yet |
| **install it** | [Installing Qubix OS](docs/use/install.md) | the Debian package, which launcher starts, updating, removing |
| **make an app** | [Building](docs/make/set-up.md) | what to install, builds for a computer and for the CardputerZero, troubleshooting |
| | [Making apps](docs/make/README.md) | from the first app to one that others can use |
| | [The ./qubix command](docs/make/commands.md) | every command with its output, and where files go |
| **build or change Qubix OS** | [Building](docs/make/set-up.md) | the same guide: the system, the emulator and their tests |
| | [How it works](docs/develop/README.md) | the kit, the emulator, the app interface and tests |
| | [Design](docs/develop/README.md) | what each screen should do, and why |
| | [Plan](docs/develop/plan.md) | the current step, what is next and what is done |
| **test hardware** | [Hardware tests](docs/develop/hardware-tests.md) | what to try with a cap, a tag or a remote, and what should happen |
| | [Device](docs/develop/hardware.md) | chips, caps, and what is checked or still to check |

## Build and test

```sh
zig build test                              # unit and snapshot tests of the kit, the system and the apps
zig build && cd emulator && cargo test      # the emulator, including the real system
cd scripts/qubix && dune test               # the ./qubix command
```

Start each line in the folder of the repository. [Building](docs/make/set-up.md) explains more.

The snapshot tests compare every screen with a saved image. If a screen changes on purpose,
`zig build snapshots` accepts the new images. Look at them first. `cargo run --example
documentation_images`, in `emulator/`, renders the images of the emulator in these documents.

| Folder | What is in it |
| --- | --- |
| `kit/` | the library for apps: canvas, text, widgets, themes, events (Zig) |
| `system/` | Home, Search, the lock screen, the app switcher, the tour and the program for Chinese input (Zig) |
| `apps/` | the apps |
| `templates/` | what `./qubix new` copies |
| `emulator/` | the emulator (Rust) |
| `packaging/` | what the Debian package adds: services, the `qubix` command, rules |
| `catalogue/` | the browser preview and its checks |
| `scripts/` | the `./qubix` command (OCaml), and the scripts that make the font and the Pinyin dictionary |

Every change is built and tested on macOS, Linux and Windows, and the system is built for the
device. No release has been published yet. Every automatic build keeps the emulator with Qubix OS and its
apps, and the Debian package for the device, as downloads: see [ready-made programs](docs/develop/build.md#ready-made-programs).

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| the bitmap fonts in `kit/assets/fonts` | glyphs of Monaspace Krypton, by GitHub | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| the Chinese pixel font `kit/assets/fonts/qubix-han-12.font` | glyphs of Fusion Pixel Font 12 px, by TakWolf, which combines Ark Pixel Font, Cubic 11 and Galmuri | [OFL 1.1](kit/assets/fonts/LICENSE-fusion-pixel.txt) |
| the Pinyin dictionary in `kit/assets/pinyin` | the dictionary of the Pinyin input method of the Android Open Source Project | [Apache-2.0](kit/assets/pinyin/LICENSE.txt) |
| Rime, which better Chinese input uses when it is installed. It isn't part of Qubix: Debian packages it, and `qubix-pinyin` opens it while it runs | [librime](https://github.com/rime/librime), by the Rime developers | BSD-3-Clause; Debian's package states GPL-3 |
| Luna Pinyin, the data for it, also only from Debian's package | [rime-luna-pinyin](https://github.com/rime/rime-luna-pinyin), by the Rime developers | LGPL-3 |
| the font of the side panel in `emulator/assets/fonts` | Monaspace Krypton, by GitHub | [OFL 1.1](emulator/assets/fonts/LICENSE.txt) |
| the key legends in `emulator/assets` | glyphs of Montserrat, by the Montserrat project | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |
| `yaegi-linux-arm64.tar.gz` in the release downloads, Go's prompt in the language apps | yaegi v2, an interpreter of Go, built unchanged; the archive holds its licences | Apache-2.0 and the licences in its `LICENSES` folder |
| the Christmas tree app in `apps/christmas-tree` | © 2026 Qian Qian "Qubik", the author of Qubix OS, also under MIT | [MIT](apps/christmas-tree/LICENSE) |

Data and publications that Qubix OS uses:

| Source | What for |
| --- | --- |
| [CelesTrak](https://celestrak.org) | the orbits of satellites. Satellites fetches them when you ask for it; none are in this repository, except the test cases below |
| Vallado, Crawford, Hujsak and Kelso, *Revisiting Spacetrack Report #3* (AIAA 2006-6753) | the equations of SGP4, and its published test cases in `apps/satellites/src/vectors.txt` |
| [AMSAT](https://www.amsat.org) and [ARISS](https://www.ariss.org) | the frequencies in `apps/satellites/src/radios.txt` |
| Junzi Sun, [*The 1090 Megahertz Riddle*](https://mode-s.org/1090mhz/) | how aircraft messages are built, and the example messages in the tests |
| [rtl-sdr](https://osmocom.org/projects/rtl-sdr/wiki), by Osmocom. It isn't part of Qubix: Debian packages it, Aircraft starts its `rtl_adsb`, and Radio its `rtl_tcp` | receiving with a USB receiver (GPL-2) |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack are
names of their owner.

# Qubix OS

![The emulator: a CardputerZero that shows the Qubix OS home screen](docs/pictures/banner.png)

**A pocket terminal for the [M5Stack CardputerZero](https://docs.m5stack.com/en/CardputerZero), and an emulator to try it on your desk.**

The CardputerZero is a Linux computer about the size of a credit card, with a keyboard and a tiny
screen. Qubix OS gives it one clear look, made for that keyboard and that screen: a home
screen like a terminal, a few good tools, and an easy way to add your own apps in Zig, C++,
Rust or OCaml.

## What Works Today

- **On the device:** Qubix OS installs beside the home screen that it came with, and either can start with it.
- **Home and what is around it:** search, all apps, quick controls, a lock screen, an app switcher and help on every screen. Two
  themes, and typing in English and Chinese.
- **A first version of about 30 apps:** Settings, Files, Terminal, Music, Camera, Keyboard for your computer, GPS, Messages, Store, Python and more.
  [All of them](docs/1-using-qubix-os/6-apps/README.md).
- **An emulator** with all 46 keys, for macOS, Linux and Windows. It is built and tested on all three, but has only been used on macOS.
- **`./qubix`**, one command to make apps and to put them and Qubix OS on the device.

> [!IMPORTANT]
> **Qubix OS is young, and there is no published release.** It first ran on a CardputerZero on Dec 21, 2026, and has been used on one device.
> The apps for caps, tags and remotes have only run with simulated hardware. The page of each app says what was tried and what
> doesn't work yet.

|  |  |
| --- | --- |
| ![Home screen in the default theme](docs/pictures/home.png) | ![Second page in the orange theme](docs/pictures/home-second-page-orange.png) |
| The Default Theme | The orange theme, second page. |
| ![Search](docs/pictures/search.png) | ![Lock screen](docs/pictures/lock.png) |
| Search | The lock screen. |

## Try It on Your Computer

You need [Zig](https://ziglang.org/download/) 0.17 and Rust through
[rustup](https://rustup.rs). [Set up your computer](docs/2-making-apps/01-set-up-your-computer.md) has the commands to install them, and
the libraries that Linux needs. The first build takes a few minutes.

```sh
zig build
cd emulator
cargo run
```

| To | Do This |
| --- | --- |
| Move. | F X Z C, or the arrow keys. |
| Open, and go back. | Enter, and Esc. |
| Search. | Space, then type. |
| Move or hide a tile, give it a key. | Tap Tab on it. |
| See all keys of a screen. | Click **fn** on the device, then **H**. |
| Open the side panel, with the skin, theme and simulated battery. | Right-click the device, or Cmd and . (Ctrl and . on Linux and Windows). |
| Quit. | Cmd Q (Ctrl Q on Linux and Windows). |

[First steps](docs/1-using-qubix-os/2-first-steps.md) explains the rest.

**In a browser, without building anything:** download [First-time setup](docs/walkthrough.html) or
the [UI kit catalogue](docs/catalogue.html) with **Download raw file** on GitHub and open it.

## Put It on a Device

You also need OCaml 5 with dune for `./qubix`, and `adb`: see [Set up your computer](docs/2-making-apps/01-set-up-your-computer.md). Switch ADB on in the
Settings of the device, set the side switch to **Slave** and connect the right USB-C port. Then, on the computer:

```sh
./qubix package --install    # builds Qubix OS and installs it. The same command updates it
```

Qubix OS is then a tile in the stock launcher, the home screen that the device came with. Removing it brings everything back.
[Installing Qubix OS](docs/1-using-qubix-os/1-install.md) goes through it step by step.

## Make an App

```sh
./qubix new rust my-app            # or zig, cpp, ocaml. The app goes into apps/my-app
./qubix run my-app                 # builds it and opens it in the emulator
./qubix install --device my-app    # puts it on Home on your device
```

The app starts as a small counter with a test. [Your first app](docs/2-making-apps/02-your-first-app.md) goes on from there. Apps in OCaml run only in the
emulator so far. Apps made with the official template run in Qubix OS too.

## Documentation

| I Want To | Read |
| --- | --- |
| **Use Qubix OS** | [Use Qubix OS](docs/1-using-qubix-os/README.md): installing, the keys, each app, and what to do when something goes wrong. |
| **Make an App** | [Make apps](docs/2-making-apps/README.md): from the first app to one that others can install. |
| **Change Qubix OS** | [Develop Qubix OS](docs/3-changing-qubix-os/README.md): how it works, why it is so, and the [plan](docs/3-changing-qubix-os/7-plan.md). |
| **Test it with real hardware**. | [Hardware tests](docs/3-changing-qubix-os/6-hardware-tests.md) |
| **Know what a word means**. | [Words we use](docs/glossary.md) |

## Build and Test

```sh
zig build test                              # unit and snapshot tests of the kit, the system and the apps
zig build && cd emulator && cargo test      # the emulator, including the real system
cd scripts/qubix && dune test               # the ./qubix command
```

Start each line in the folder of the repository. [Build and test](docs/3-changing-qubix-os/1-build-and-test.md) explains more.

The snapshot tests compare every screen with a saved image. If a screen changes on purpose,
`zig build snapshots` accepts the new images. Look at them first. `cargo run --example
documentation_images`, in `emulator/`, renders the images of the emulator in these documents.

| Folder | What Is in It |
| --- | --- |
| `kit/` | The library for apps: canvas, text, widgets, themes, events (Zig). |
| `system/` | Home, Search, the lock screen, the app switcher, the tour and the program for Chinese input (Zig). |
| `apps/` | The apps. |
| `templates/` | What `./qubix new` copies. |
| `emulator/` | The emulator (Rust). |
| `packaging/` | What the Debian package adds: services, the `qubix` command, rules. |
| `catalogue/` | The browser preview and its checks. |
| `scripts/` | The `./qubix` command (OCaml), and the scripts that make the font and the Pinyin dictionary. |

Every change is built and tested on macOS, Linux and Windows, and the system is built for the
device. No release has been published yet. Every automatic build keeps the emulator with Qubix OS and its
apps, and the Debian package for the device, as downloads: see [ready-made programs](docs/3-changing-qubix-os/1-build-and-test.md#ready-made-programs).

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| The bitmap fonts in `kit/assets/fonts`. | Glyphs of Monaspace Krypton, by GitHub. | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| The Chinese pixel font `kit/assets/fonts/qubix-han-12.font`. | Glyphs of Fusion Pixel Font 12 px, by TakWolf, which combines Ark Pixel Font, Cubic 11 and Galmuri. | [OFL 1.1](kit/assets/fonts/LICENSE-fusion-pixel.txt) |
| The Pinyin dictionary in `kit/assets/pinyin`. | The dictionary of the Pinyin input method of the Android Open Source Project. | [Apache-2.0](kit/assets/pinyin/LICENSE.txt) |
| Rime, which better Chinese input uses when it is installed. It isn't part of Qubix: Debian packages it, and `qubix-pinyin` opens it while it runs. | [Librime](https://github.com/rime/librime), by the Rime developers. | BSD-3-Clause; Debian's package states GPL-3. |
| Luna Pinyin, the data for it, also only from Debian's package. | [Rime-luna-pinyin](https://github.com/rime/rime-luna-pinyin), by the Rime developers. | LGPL-3. |
| The font of the side panel in `emulator/assets/fonts`. | Monaspace Krypton, by GitHub. | [OFL 1.1](emulator/assets/fonts/LICENSE.txt) |
| The key legends in `emulator/assets`. | Glyphs of Montserrat, by the Montserrat project. | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |
| `yaegi-linux-arm64.tar.gz` in the release downloads, Go's prompt in the language apps. | Yaegi v2, an interpreter of Go, built unchanged; the archive holds its licences. | Apache-2.0 and the licences in its `LICENSES` folder. |
| The Christmas tree app in `apps/christmas-tree`. | © 2026 Qian Qian "Qubik", the author of Qubix OS, also under MIT. | [MIT](apps/christmas-tree/LICENSE) |

Data and publications that Qubix OS uses:

| Source | What For |
| --- | --- |
| [CelesTrak](https://celestrak.org) | The orbits of satellites. Satellites fetches them when you ask for it; none are in this repository, except the test cases below. |
| Vallado, Crawford, Hujsak and Kelso, *Revisiting Spacetrack Report #3* (AIAA 2006-6753). | The equations of SGP4, and its published test cases in `apps/satellites/src/vectors.txt`. |
| [AMSAT](https://www.amsat.org) and [ARISS](https://www.ariss.org). | The frequencies in `apps/satellites/src/radios.txt`. |
| Junzi Sun, [*The 1090 Megahertz Riddle*](https://mode-s.org/1090mhz/). | How aircraft messages are built, and the example messages in the tests. |
| [Rtl-sdr](https://osmocom.org/projects/rtl-sdr/wiki), by Osmocom. It isn't part of Qubix: Debian packages it, Aircraft starts its `rtl_adsb`, and Radio its `rtl_tcp`. | Receiving with a USB receiver (GPL-2). |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack are
names of their owner.

# Qubix OS

![The emulator shows a CardputerZero with the home screen of Qubix OS.](docs/pictures/banner.png)

**Qubix OS makes a pocket terminal of the [M5Stack CardputerZero](https://docs.m5stack.com/en/CardputerZero), and has an emulator to try it on your desk.**

The CardputerZero is a Linux computer about the size of a credit card, with a keyboard and a tiny
screen. Qubix OS gives it one clear look, made for that keyboard and that screen: a home
screen like a terminal, a few good tools, and an easy way to add your own apps in Zig, C++,
Rust or OCaml.

## What Works Today

- **On the device:** Qubix OS is installed beside the home screen that the device came with, and either one can start with it.
- **Home and what is around it:** There are Search, All Apps, Quick Controls, the Lock Screen, the App Switcher and help on every
  screen. You can choose between two themes, and type in English and Chinese.
- **A first version of about 30 apps:** They include Settings, Files, Terminal, Music, Camera, Keyboard for your computer, GPS, Messages, Store, Python and more.
  [The Apps](docs/1-using-qubix-os/6-apps/README.md) lists them all.
- **An emulator** has all 46 keys, and is for macOS, Linux and Windows. It is built and tested on all three, but has only been used on macOS.
- **`./qubix`** is one command to make apps and to put them and Qubix OS on the device.

> [!IMPORTANT]
> **Qubix OS is young. [Version 0.1.3](https://github.com/Qubik65536/qubix-os-cp0/releases/latest) is its fourth release.** It first ran on a CardputerZero on Dec 21, 2026, and has been used on one device.
> The apps for caps, tags and remotes ran mostly with simulated hardware. With real caps, a tag was read, and texts in Public of Messages
> arrived between it and the official chat apps. Private channels and voice weren't tried between two devices. The page of each app says what was tried and what
> doesn't work yet.

|  |  |
| --- | --- |
| ![Home Screen in the Default Theme](docs/pictures/home.png) | ![Second Page in the Orange Theme](docs/pictures/home-second-page-orange.png) |
| The Default Theme | The Orange Theme, Second Page |
| ![Search](docs/pictures/search.png) | ![Lock Screen](docs/pictures/lock.png) |
| Search | The Lock Screen |

## Try It on Your Computer

**Without building anything:** take the file for macOS, Linux or Windows from the [newest release](https://github.com/Qubik65536/qubix-os-cp0/releases/latest), unpack it, and start
`qubix-emulator`. The one for macOS needs a Mac with Apple silicon, and the others a 64-bit PC. The README in it helps if your system blocks it.

**From the source:** You need [Zig](https://ziglang.org/download/) 0.17 and Rust through
[rustup](https://rustup.rs). [Set Up Your Computer](docs/2-making-apps/01-set-up-your-computer.md) has the commands to install them, and
the libraries that Linux needs. The first build takes a few minutes.

```sh
mkdir -p ~/qubix-try
export QUBIX_HOME=~/qubix-try QUBIX_APPS=~/qubix-try/apps
zig build
cd emulator
cargo run
```

**The first two lines keep your own files out of it.** The apps are normal programs on your computer. Without these lines Files and Editor work with
your real home folder, and can change and delete what is in it. With them they use `~/qubix-try`. This is no lock: commands in Terminal, scripts in
the language apps and the apps of others still run as you, with all your files.
[Your Real Files](docs/2-making-apps/06-qubix-command.md#your-real-files) has more. For the downloaded emulator, its README says how.

| To | Do This |
| --- | --- |
| Move | Press F X Z C or the arrow keys. |
| Open, and Go Back | Press Enter, and Esc. |
| Search | Press Space, then type. |
| Move or Hide a Tile, or Give It a Key | Tap Tab on it. |
| See All Keys of a Screen | Click **fn** on the device, then **H**. |
| Open the Side Panel, with the Skin, Theme and Simulated Battery | Right-click the device, or press Cmd and . (Ctrl and . on Linux and Windows). |
| Quit | Press Cmd Q (Ctrl Q on Linux and Windows). |

[First Steps](docs/1-using-qubix-os/2-first-steps.md) explains the rest.

**In a browser, without building anything:** download [First-Time Setup](docs/walkthrough.html) or
the [UI Kit Catalogue](docs/catalogue.html) with **Download raw file** on GitHub and open it.

## Put It on a Device

Download `qubix-os_0.1.3_arm64.deb` from the [newest release](https://github.com/Qubik65536/qubix-os-cp0/releases/latest), copy it to the device, and type this there:

```sh
sudo apt update
sudo apt install ./qubix-os_0.1.3_arm64.deb
```

**From the source:** You also need OCaml 5 with dune for `./qubix`, `xz` for the package, and `adb`: see [Set Up Your Computer](docs/2-making-apps/01-set-up-your-computer.md). Switch ADB on in the
Settings of the device, set the side switch to **Slave** and connect the right USB-C port. Then, on the computer:

```sh
./qubix package --install    # builds Qubix OS and installs it. The same command updates it
```

Qubix OS is then a tile in the stock launcher, the home screen that the device came with. Removing it brings everything back.
[Install Qubix OS](docs/1-using-qubix-os/1-install.md) goes through it step by step. [Update, Back Up and Recover](docs/1-using-qubix-os/8-update-back-up-and-recover.md) says how to get a newer version and
save your files, and the [Changelog](CHANGELOG.md) what is new.

## Make an App

```sh
./qubix new rust my-app            # or zig, cpp, ocaml. The app goes into apps/my-app
./qubix run my-app                 # builds it and opens it in the emulator
./qubix install --device my-app    # puts it on Home on your device
```

For the device, an app in Rust also needs `rustup target add aarch64-unknown-linux-gnu`, once.

The app starts as a small counter with a test. [Your First App](docs/2-making-apps/02-your-first-app.md) goes on from there. Apps in OCaml run only in the
emulator so far. Apps made with the official template run in Qubix OS too.

## Documentation

| I Want To | Read |
| --- | --- |
| **Use Qubix OS** | [Using Qubix OS](docs/1-using-qubix-os/README.md) is about installing, the keys, each app, and what to do when something goes wrong. |
| **Make an App** | [Making Apps](docs/2-making-apps/README.md) goes from the first app to one that others can install. |
| **Change Qubix OS** | [Changing Qubix OS](docs/3-changing-qubix-os/README.md) says how it works and why it is so. The [Plan](docs/3-changing-qubix-os/7-plan.md) says what comes next. |
| **Test It with Real Hardware** | [Hardware Tests](docs/3-changing-qubix-os/6-hardware-tests.md) lists the tests on a device. |
| **Know What a Word Means** | The [Glossary](docs/glossary.md) explains the words. |

## Build and Test

```sh
zig build test                              # unit and snapshot tests of the kit, the system and the apps
zig build && cd emulator && cargo test      # the emulator, including the real system
cd scripts/qubix && dune test               # the ./qubix command
python3 scripts/test_updates.py             # updates, backups and the APT repository
```

Start each line in the folder of the repository. [Build and Test](docs/3-changing-qubix-os/1-build-and-test.md) explains more.

The snapshot tests compare every screen with a saved image. If a screen changes on purpose,
`zig build snapshots` accepts the new images. Look at them first. `cargo run --example
documentation_images`, in `emulator/`, renders the images of the emulator in these documents.

| Folder | What Is in It |
| --- | --- |
| `kit/` | This is the library for apps, in Zig: canvas, text, widgets, themes and events. |
| `system/` | It has Home, Search, the Lock Screen, the App Switcher, the tour and the program for Chinese input, in Zig. |
| `apps/` | It has the apps. |
| `templates/` | `./qubix new` copies these. |
| `emulator/` | This is the emulator, in Rust. |
| `packaging/` | It has what the Debian package adds: services, commands and rules. It also has the settings of the APT repository. |
| `image/` | It has the plan of an SD card image, which isn't built yet. |
| `catalogue/` | It has the browser preview and its checks. |
| `scripts/` | It has the `./qubix` command, in OCaml, and the scripts for releases, the font and the Pinyin dictionary. |

Every change is built and tested on macOS, Linux and Windows, and the system is built for the
device. The [releases](https://github.com/Qubik65536/qubix-os-cp0/releases/latest) have the emulator with Qubix OS and its apps, and the Debian package for the device. Every
automatic build keeps them too: see [ready-made programs](docs/3-changing-qubix-os/1-build-and-test.md#ready-made-programs).

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| The Bitmap Fonts in `kit/assets/fonts` | They have glyphs of Monaspace Krypton, by GitHub. | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| The Chinese Pixel Font `kit/assets/fonts/qubix-han-12.font` | It has glyphs of Fusion Pixel Font 12 px, by TakWolf, which combines Ark Pixel Font, Cubic 11 and Galmuri. | [OFL 1.1](kit/assets/fonts/LICENSE-fusion-pixel.txt) |
| The Pinyin Dictionary in `kit/assets/pinyin` | It is the dictionary of the Pinyin input method of the Android Open Source Project. | [Apache-2.0](kit/assets/pinyin/LICENSE.txt) |
| Rime | It is [librime](https://github.com/rime/librime), by the Rime developers. It makes whole Chinese sentences. It isn't in the package of Qubix OS, which asks `apt` to install Debian's package of it. `qubix-pinyin` opens it while it runs. | BSD-3-Clause, or GPL-3 by Debian's Package |
| Luna Pinyin, the Data for Rime | It is [rime-luna-pinyin](https://github.com/rime/rime-luna-pinyin), by the Rime developers. It also comes from Debian's package. | LGPL-3 |
| Rime-ice, a Larger Dictionary for Rime | It is [rime-ice](https://github.com/iDvel/rime-ice), by iDvel and others. It is in no file of Qubix OS: `qubix rime-ice install` downloads it from its makers when you ask for it. | GPL-3 |
| The Standard Library of Zig, in Every Program and in the Browser Pages | It is by the Zig contributors. | [MIT](packaging/licences/zig.txt) |
| The Libraries of C++ and Rust, in Apps in These Languages | They are musl, the C++ library of LLVM, and the standard library of Rust. | [MIT and Others](packaging/licences/musl.txt), [Apache-2.0 with LLVM's Exception](packaging/licences/llvm.txt), [MIT](packaging/licences/rust.txt) |
| The Rust Libraries in the Emulator | They are listed in [Cargo.lock](emulator/Cargo.lock). Their licences are in `LICENSES.txt` in the download. | MIT, Apache-2.0 and Others |
| The Font of the Side Panel in `emulator/assets/fonts` | It is Monaspace Krypton, by GitHub. | [OFL 1.1](emulator/assets/fonts/LICENSE.txt) |
| The Key Legends in `emulator/assets` | They have glyphs of Montserrat, by the Montserrat project. | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |
| `yaegi-linux-arm64.tar.gz` in the Release Downloads | It is Yaegi v2, an interpreter of Go, built unchanged. The language apps use it for Go's prompt. The archive holds its licences. | Apache-2.0, and More in Its `LICENSES` Folder |
| The Christmas Tree App in `apps/christmas-tree` | It is © 2026 Qian Qian "Qubik", the author of Qubix OS, and is also under MIT. | [MIT](apps/christmas-tree/LICENSE) |

Qubix OS also uses these data and publications:

| Source | What For |
| --- | --- |
| [CelesTrak](https://celestrak.org) | It has the orbits of satellites. Satellites fetches them when you ask for it. None are in this repository, except the test cases below. |
| Vallado, Crawford, Hujsak and Kelso, *Revisiting Spacetrack Report #3* (AIAA 2006-6753) | It has the equations of SGP4, and the published test cases in `apps/satellites/src/vectors.txt`. |
| [AMSAT](https://www.amsat.org), [ARISS](https://www.ariss.org) and [WMO OSCAR](https://space.oscar.wmo.int) | They publish the frequencies in `apps/satellites/src/radios.txt`. |
| Junzi Sun, [*The 1090 Megahertz Riddle*](https://mode-s.org/1090mhz/) | It explains how aircraft messages are built, and has the example messages in the tests. |
| The official chat apps for the caps, LoRa ([Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262)) and SubG Chat ([Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat)) | They have the message format and the radio settings that the public channel of Messages uses. Their licence is MIT, and none of their code is here. |
| [rtl-sdr](https://osmocom.org/projects/rtl-sdr/wiki), by Osmocom | It receives with a USB receiver, and its licence is GPL-2. It isn't part of Qubix: Debian packages it, Aircraft starts its `rtl_adsb`, and Radio its `rtl_tcp`. |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack are
names of their owner.

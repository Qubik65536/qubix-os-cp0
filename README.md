# Qubix OS

![The emulator: a CardputerZero that shows the Qubix OS home screen](docs/pictures/banner.png)

**A pocket terminal for the [M5Stack CardputerZero](https://docs.m5stack.com/en/CardputerZero), and an emulator to try it on your desk.**

## Goal

The CardputerZero is a Linux computer about the size of a credit card, with a keyboard and a tiny
screen. Qubix OS gives it one clear look, made for that keyboard and that screen: a home
screen like a terminal, a few good tools, and an easy way to add your own apps in Zig, C++,
Rust or OCaml.

## Current status

These parts are built: **the home screen, search, the lock screen, a first version of every app,
and the emulator that runs them.**

- Five pages of tiles that you move through with the keyboard, in two themes.
- Search, and a lock screen with a cube that solves itself.
- A device skin with all 46 keys, including the Fn and Sym layers.
- A side panel to change the skin, the theme and the simulated device state, with a live view of events
  and latency.
- Text rendered at the resolution of your monitor, or the exact pixels of the device.
- On macOS and Linux, run a [compatible framebuffer app](docs/how-it-works.md)
  with `cargo run -- path/to/app`.
- `./qubix new <language> <app>` creates a small Counter app with a test in Zig, C++, Rust or
  OCaml, and with `--catalogue` the native demo catalogue: 72 demos that look the same in every
  language.
  `./qubix run <app>` installs it and opens it from Home in the emulator. The command
  needs OCaml 5 with dune.

> [!IMPORTANT]
> **Qubix OS first ran on a CardputerZero on Dec 21, 2026.** `./qubix push` opens it there.
> Most apps have only been tested with the emulator and simulated Linux files.

Every Home tile opens a first version of its app: Settings, Files, Terminal, Network, SSH,
Keyboard and mouse, GPS, Messages, the Sub-GHz listener, NFC, Calculator, Editor,
Tailscale, Python, OCaml, Rust, Go, Infrared, Store, Recorder, Scope, Tracker, Camera, Trace,
Bank Shot and Key Lab. Text fields take Pinyin with Ctrl+Space, starting with Search. Apps for the caps and the
radios have only run on simulated hardware. Settings only stores its values so far.
The emulator is built and tested on macOS, Linux and Windows, but used only on macOS so far.

### Offline demos

Download either HTML file from GitHub with **Download raw file** and open it in a browser.

- [First-time setup](docs/walkthrough.html) starts with a greeting. Type `hi` to light
  the first face of the cube. Press Enter for five keyboard lessons. A fresh image
  continues to simulated Linux setup. Home then offers the launcher tour.
- [UI Kit catalogue](docs/catalogue.html) runs the Zig launcher and widgets alongside
  interactive component sketches. Press Space to search for a component.

To [rebuild both demos](docs/how-it-works.md#browser-catalogue), run
`zig build catalogue` with Zig and Python 3 installed.

| | |
| --- | --- |
| ![Home screen in the default theme](docs/pictures/home.png) | ![Second page in the orange theme](docs/pictures/home-second-page-orange.png) |
| The default theme | The orange theme, second page |
| ![Search](docs/pictures/search.png) | ![Lock screen](docs/pictures/lock.png) |
| Search | The lock screen |

## Where it's going

The [plan](docs/plan.md) tracks each step. [Steps 1–5 are complete](docs/plan.md#done).
Steps 6 and 7 have first versions of every app. The apps are being checked on the device now.

1. [Emulator](docs/design.md#the-emulator) and [home screen](docs/design.md#home).
2. [The connection to Linux](docs/how-it-works.md#the-two-hosts), tested with simulated files.
3. [Automatic builds](#build-and-test) for macOS, Linux and Windows.
4. [Search](docs/design.md#search) and the [lock screen](docs/design.md#lock-screen).
5. [The `./qubix` command](docs/design.md#apps) to create, install, run and compare apps, with an
   [interactive demo catalogue](docs/design.md#app-templates) in four languages.
6. **Now** · [Settings](docs/design.md#settings) and [Quick Controls](docs/design.md#quick-access-to-settings), [Terminal](docs/design.md#terminal),
   [Calculator](docs/design.md#calculator), Files, [Text Editor](docs/design.md#text-editor) and the [app switcher](docs/design.md#app-switcher).
7. [Network](docs/design.md#network), [SSH](docs/design.md#ssh), [Tailscale](docs/design.md#tailscale),
   [Keyboard and mouse](docs/design.md#keyboard-and-mouse), [GPS](docs/design.md#gps-track-logging), [LoRa messages](docs/design.md#lora-text-and-voice),
   the [Sub-GHz listener](docs/design.md#sub-ghz-listener) and [NFC](docs/design.md#nfc).
8. [Install alongside your current launcher](docs/plan.md#8-on-the-device).
   [Switch the default](docs/design.md#switching-the-default-launcher) in either
   direction on the next boot or immediately with `--now`. Not built yet.
9. [An SD card image](docs/plan.md#9-sd-card-image) built from the same package.

## Try it

You need [Zig](https://ziglang.org/download/) 0.17 and Rust through
[rustup](https://rustup.rs). The emulator asks rustup for the exact Rust version by itself.

1. Build the system, then start the emulator. The first time takes a few minutes, because the
   window library is large.

   ```sh
   zig build
   cd emulator
   cargo run
   ```

2. Press **C** to move right, until you reach the second page.
3. Press **Enter** to open a tile, and **Esc** to go back.
4. Press **X** to move down. Then click **fn** on the device and after it **F**: the selection
   moves up, as on the real keyboard.
5. Right-click the device. In the panel, choose **gray** and **orange**.

| To | Do this |
| --- | --- |
| move | F X Z C, or the arrow keys |
| search | Space, then type |
| lock | hold Tab; then Tab and Enter to unlock |
| go back, or go home | tap Esc, or hold it |
| open or close the side panel | right-click the device, or Cmd and . (Ctrl and . on Linux and Windows) |
| move the window | drag the skin |
| see the real pixels of the display | choose **device** under **resolution** in the side panel |
| quit | Cmd Q (Ctrl Q on Linux and Windows) |

![The emulator with its side panel open](docs/pictures/panel.png)

### Your own app

```sh
./qubix new rust my-app    # or zig, cpp, ocaml; the app goes into apps/my-app
./qubix run my-app         # builds it, installs it and opens it from Home
```

The app starts as Counter: `src/counter.rs` (or `.zig`, `.cpp`, `.ml`) has its keys, its view
and its tests, and `./qubix test my-app` runs them. Add `--catalogue` to `new` for the
catalogue of 72 demos to copy from instead. Esc on the app's first screen quits it, and Home
shows it on a page of its own. Holding Esc goes Home from anywhere,
and Fn+Tab switches back to it.
`./qubix` without arguments lists every command. See
[apps from a template](docs/how-it-works.md#apps-from-a-template).

### Ready-made downloads

The [release workflow](.github/workflows/release.yml) builds the emulator and the system
for macOS, Linux and Windows and attaches them to each GitHub release. No release has
been published yet. Every automatic build also keeps its programs as a download on its
run page. On macOS, the downloaded programs aren't signed; allow them under Privacy &
Security, or remove the quarantine with `xattr -dr com.apple.quarantine` on the folder.

## How it works

The emulator runs an app as a child process. It sends input events to the app and displays the frames
that the app writes into a [framebuffer](docs/how-it-works.md#the-framebuffer).

## Documentation

| To read about | Go to |
| --- | --- |
| screens, keyboard controls and [planned tools](docs/design.md#tools-in-the-first-version) | [Design](docs/design.md) |
| completed work, the current step and [design review order](docs/plan.md#design-review) | [Plan](docs/plan.md) |
| the emulator, the app interface and tests | [How it works](docs/how-it-works.md) |
| hardware, caps and [checks still needed](docs/device.md#to-check) | [Device](docs/device.md) |

## Build and test

```sh
zig build test                              # unit and snapshot tests of the kit and the system
zig build && cd emulator && cargo test      # the emulator, including the real system
```

The snapshot tests compare every screen with a saved image. If a screen changes on purpose,
`zig build snapshots` accepts the new images. Look at them first. `cargo run --example
documentation_images`, in `emulator/`, renders the images of the emulator in these documents.

| Folder | What is in it |
| --- | --- |
| `kit/` | the library for apps: canvas, text, widgets, themes, events (Zig) |
| `system/` | the home screen (Zig) |
| `emulator/` | the emulator (Rust) |
| `catalogue/` | the browser preview, Zig adapter and browser checks |
| `scripts/` | `font.py`, which rasterises the font |

Tested on macOS with Zig 0.17.0 and Rust 1.100.1. Every change is also built and
tested on Linux and Windows, and the system is built for the device.

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| the bitmap fonts in `kit/assets/fonts` | glyphs of Monaspace Krypton, by GitHub | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| the Chinese pixel font `kit/assets/fonts/qubix-han-12.font` | glyphs of Fusion Pixel Font 12 px, by TakWolf, which combines Ark Pixel Font, Cubic 11 and Galmuri | [OFL 1.1](kit/assets/fonts/LICENSE-fusion-pixel.txt) |
| the Pinyin dictionary in `kit/assets/pinyin` | the dictionary of the Pinyin input method of the Android Open Source Project | [Apache-2.0](kit/assets/pinyin/LICENSE.txt) |
| the font of the side panel in `emulator/assets/fonts` | Monaspace Krypton, by GitHub | [OFL 1.1](emulator/assets/fonts/LICENSE.txt) |
| the key legends in `emulator/assets` | glyphs of Montserrat, by the Montserrat project | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |
| `yaegi-linux-arm64.tar.gz` in the release downloads, Go's prompt in the language apps | yaegi v2, an interpreter of Go, built unchanged; the archive holds its licences | Apache-2.0 and the licences in its `LICENSES` folder |
| the Christmas tree app in `apps/christmas-tree` | © 2026 Qian Qian "Qubik", the author of Qubix OS, also under MIT | [MIT](apps/christmas-tree/LICENSE) |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack are
names of their owner.

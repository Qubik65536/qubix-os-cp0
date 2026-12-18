# Qubix OS

![The emulator: a CardputerZero that shows the Qubix OS home screen](docs/pictures/banner.png)

**A pocket terminal for the [M5Stack CardputerZero](https://docs.m5stack.com/en/CardputerZero), and an emulator to try it on your desk.**

## Goal

The CardputerZero is a Linux computer about the size of a credit card, with a keyboard and a tiny
screen. Qubix OS gives it one clear look, made for that keyboard and that screen: a home
screen like a terminal, a few good tools, and an easy way to add your own apps in Zig, C++,
Rust or OCaml.

## Current status

These parts are built: **the home screen, search, the lock screen, and the emulator that runs them.**

- Two pages of tiles that you move through with the keyboard, in two themes.
- Search, and a lock screen with a cube that solves itself.
- A device skin with all 46 keys, including the Fn and Sym layers.
- A side panel to change the skin, the theme and the simulated device state, with a live view of events
  and latency.
- Text rendered at the resolution of your monitor, or the exact pixels of the device.
- The emulator also runs apps made for the stock system, if they draw into its framebuffer (macOS and
  Linux): `cargo run -- path/to/app`.

> [!IMPORTANT]
> **Qubix OS has not been tested on a physical CardputerZero yet.**
> Tests so far use the emulator and simulated Linux files.

The apps behind the tiles are placeholders.
The emulator is built and tested on macOS, Linux and Windows, but used only on macOS so far.

| | |
| --- | --- |
| ![Home screen in the default theme](docs/pictures/home.png) | ![Second page in the orange theme](docs/pictures/home-second-page-orange.png) |
| The default theme | The orange theme, second page |
| ![Search](docs/pictures/search.png) | ![Lock screen](docs/pictures/lock.png) |
| Search | The lock screen |

## Where it's going

1. **Emulator and home screen** (built)
2. **The connection to Linux,** which the device needs (built, not tried on a device)
3. **Automatic builds** for macOS, Linux and Windows (built)
4. **Search and lock screen** (built)
5. **One command to make, run and send apps**, with a starter app in four languages (next)
6. **On the device:** keep both launchers installed and make either one the default with one command
7. **Settings, Terminal, Calculator, Files, Text Editor and the app switcher**
8. **Tools:** Network, SSH, Tailscale, GPS, LoRa messages, radio listener, NFC reader, and the device as a
   keyboard for your computer

[The plan](docs/plan.md) has the details.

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

## How it works

The emulator runs an app as a child process. It sends input events to the app and displays the frames
that the app writes into a framebuffer. [How it works](docs/how-it-works.md) describes the framebuffer,
the event protocol, the render scale and the font rendering.

| To read about | Go to |
| --- | --- |
| how the parts work together | [docs/how-it-works.md](docs/how-it-works.md) |
| what it looks like, and why | [docs/design.md](docs/design.md) |
| what is built and what comes next | [docs/plan.md](docs/plan.md) |
| the device and its caps | [docs/device.md](docs/device.md) |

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
| `scripts/` | `font.py`, which rasterises the font |

Tested on macOS with Zig 0.17.0 and Rust 1.100.1. Every change is also built and
tested on Linux and Windows, and the system is built for the device.

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| the bitmap fonts in `kit/assets/fonts` | glyphs of Monaspace Krypton, by GitHub | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| the font of the side panel in `emulator/assets/fonts` | Monaspace Krypton, by GitHub | [OFL 1.1](emulator/assets/fonts/LICENSE.txt) |
| the key legends in `emulator/assets` | glyphs of Montserrat, by the Montserrat project | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack are
names of their owner.

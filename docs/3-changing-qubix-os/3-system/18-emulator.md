# Emulator

A window on your computer that shows the device and runs Qubix OS or one app in it.
Source: [emulator](../../../emulator/src).

![The emulator with the home screen](../../pictures/emulator.png)

## What It Does Now

- It shows the device alone, without a window frame. Click its keys, or use the keys of your computer.
- Everything else is in the [side panel](#the-side-panel).
- It runs on macOS, Linux and Windows. [Commands](../../2-making-apps/06-qubix-command.md#try-qubix-os-in-the-emulator) says how to start it, and
  [Build and test](../1-build-and-test.md#desktop-builds) how to build it by hand.
- [The browser catalogue](#browser-catalogue) shows the same screens without any program.

### The Side Panel

![The side panel next to the device](../../pictures/panel.png)

Right-click the device to open it, or press Cmd and `.` (Ctrl and `.` on Linux and Windows). `cargo run -- --panel` starts with it open.

| Part | What It Shows |
| --- | --- |
| **app** | Qubix OS and every built app in `apps/`. Choosing one restarts the emulator with it and keeps the simulated state. |
| **appearance** | The skin, the theme, the zoom and the resolution. |
| **device state** | The simulated battery, Wi-Fi and cap. Every change goes to the app as an event. |
| **events** | What was sent to the app, and what the app wrote into its log. |
| **frame** | The size of the last frame in pixels. |
| **latency** | The time from an event until the emulator has the new frame, with the last 40 as a graph. |

A frame that comes more than half a second after the last event doesn't count, because it belongs to an animation. The latency includes up to 16 ms of
waiting, because the emulator looks for a new frame about 60 times a second. It is measured on your computer and says nothing about the speed of the
device.

### What Is Emulated

**The emulator replaces the hardware at the point where an app meets it.** It doesn't imitate the chips. On the device Linux drives the chips and gives
programs two simple interfaces: a **framebuffer** to write frames into, and **input events** to read. The emulator has its own version of these two.
An app that uses the kit can't tell the difference.

| Hardware | On the Device | In the Emulator |
| --- | --- | --- |
| Display | The ST7789v3 shows the framebuffer of Linux. | A file with the same size and pixel format, shown in a window. |
| Keyboard | The TCA8418 reports keys to Linux. | Clicks on the skin and keys of your keyboard, sent as events. |
| Fn and Sym | Layers of the keyboard. | The same layers, from a table made after the printed legends. |
| Battery | The BQ27220 measures it. | A value that you set in the side panel. |
| Wi-Fi | The radio reports the signal strength. | A value that you set. |
| Caps | Chips on the cap connector. | Only the name of the cap. Simulated radio, GPS and NFC data comes from [variables](../4-apps/README.md#the-programs-of-the-built-in-apps). |
| Processor and Memory | Four Cortex-A53 cores, 512 MB. | **Not emulated**: the app is compiled for your computer and runs on it directly. |
| Linux and Its Drivers | A full Linux system. | **not emulated** |

It shows you whether an app looks right and behaves right. It **can't** show you:

- Whether the app is fast enough on the device, or uses too much memory;
- How colours and text look on the real display;
- Mistakes that only exist in the build for the device, or in its drivers.

## Decisions

| Choice | Why |
| --- | --- |
| It looks like the device alone, with no window frame. | That is the best way to judge how something will feel. |
| The panel has the font, the brackets and the colours of the system. | It reads the theme files of the kit, so it always matches the display. |
| The skins are vector graphics. | They are sharp at any zoom. |
| The Qubix cube takes the place of the maker's logo. | Stickers, key legends and the Fn and Sym layers match the real device. |
| It is made for macOS and Linux first, and for Windows too. | |

![The gray skin with the orange theme, and the side panel in the same colours](../../pictures/panel-orange.png)

The gray case is opaque. The translucent black case shows a circuit board around the display. The green and red lights near Esc are a part of the drawing
and never change.

## How It Works

[From a key to a frame](14-kit.md#from-a-key-to-a-frame) follows one key through the emulator and an app. [app_process.rs](../../../emulator/src/app_process.rs) starts the app and
reads its frames, [keyboard.rs](../../../emulator/src/keyboard.rs) has the keys and their layers, and [panel.rs](../../../emulator/src/panel.rs) draws the
side panel.

### Browser Catalogue

Two pages show Qubix OS in a browser. Each is one HTML file that needs no server and no network. Download the raw file, or run `zig build catalogue`, which needs
Python 3 as `python3`.

| Page | Build Output | What to Try |
| --- | --- | --- |
| [First-time setup](../../walkthrough.html) | `zig-out/setup.html` | Type `hi`, press Enter and follow the highlighted keys. [First start in the browser](13-first-start-in-the-browser.md) explains it. |
| [The catalogue of the kit](../../catalogue.html) | `zig-out/catalogue.html` | Open `#command` and type `op`. F1 opens its guide, where Z and C pick Disabled, and F1 closes it. |

To refresh the saved pages after a change, copy the two build outputs to `docs/walkthrough.html` and `docs/catalogue.html`.

The build compiles the [system](../../../system/system.zig), the [kit](../../../kit/kit.zig) and the [catalogue](../../../templates/zig/src/catalogue.zig) to
WebAssembly, code that browsers run.

- [bridge.zig](../../../catalogue/bridge.zig) runs the catalogue app itself. The page sends it keys, ticks and the state of the device, and draws its frames.
  So every demo is the one that the app runs.
- It also gives the page the list of demos: each one's kind, names, keys, expected result and source in Zig, C++, Rust and OCaml. In OCaml the demo of
  List is `list_screen.ml`.
- [components.js](../../../catalogue/components.js) draws the panel beside the screen: links to the kit and to the example, a stable link such as
  `#slider`, and a reset. The list below it uses the catalogue's own search.
- [bundle.py](../../../catalogue/bundle.py) puts code, font, licence and themes into the HTML file.

## Tested

The automatic build runs the emulator's tests on macOS, Linux and Windows. The window itself was seen on macOS only.
[What is tested where](../1-build-and-test.md#what-is-tested-where) has the list.

## Ideas

- Run the real Linux program of the device, to find its own mistakes, see [the plan](../7-plan.md#ideas).
- Choose recorded files for GPS and radio in the side panel.

**Next:** [Official Apps](19-official-apps.md) · **Back:** [Changing Qubix OS](../README.md)

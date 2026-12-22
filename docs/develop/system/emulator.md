# Emulator

## Design

![The gray skin with the orange theme, and the side panel in the same colours](../../pictures/panel-orange.png)

It looks like the device alone, with no window frame, because that is the best way to judge how
something will feel. Everything else is in a side panel that you open when you need it: skin, theme,
zoom, resolution, the simulated state of the device, the events, the latency and screenshots.

- The panel looks like the system: the same font, the same brackets, and the colours of the theme that is
  selected.
- The skins are vector graphics, so they are sharp at any zoom. The gray case is opaque.
  The translucent black case shows a faint circuit board around the display and between the keys.
- Stickers, key legends and the Fn and Sym layers match the real device, with the Qubix cube in place
  of the maker's logo.
- It is made for macOS and Linux first, and for Windows too.
- The panel lists Qubix OS and every app in `apps/` that has been built. Choosing one restarts
  the emulator with it and keeps the simulated device state.
- Recorded files for GPS and radio come later.

[What is emulated](#what-is-emulated) explains how it works inside.

## What is emulated

![The emulator with the home screen](../../pictures/emulator.png)

The black skin illustrates the circuit board under the case. The green and red lights near Esc
are part of the drawing and stay the same when the device state changes.

**The emulator replaces the hardware at the point where an app meets it.** It doesn't imitate the chips.

On the device, an app never talks to a chip. The chips are driven by Linux, and Linux gives programs two
simple interfaces: a **framebuffer** to write frames into, and **input events** to read. The emulator
provides its own version of these two. An app that uses the kit can't tell the difference.

| Hardware | On the device | In the emulator |
| --- | --- | --- |
| Display | the ST7789v3 shows the framebuffer of Linux | a file with the same size and pixel format, shown in a window |
| Keyboard | the TCA8418 reports keys to Linux | clicks on the skin and keys of your keyboard, sent as events |
| Fn and Sym | layers of the keyboard | the same layers, from a table made after the printed legends |
| Battery | the BQ27220 measures it | a value that you set in the side panel |
| Wi-Fi | the radio reports the signal strength | a value that you set |
| Caps | chips on the cap connector | only the name of the cap. Simulated radio, GPS and NFC data comes from [variables](../apps/README.md#the-programs-of-the-built-in-apps) |
| Processor and memory | four Cortex-A53 cores, 512 MB | **not emulated**: the app is compiled for your computer and runs natively |
| Linux and its drivers | a full Linux system | **not emulated** |

The kit can already use the Linux side, see [the two hosts](kit.md#the-two-hosts). We have tested that only with
simulated files. See the [remaining hardware checks](../hardware.md#to-check).

This is the approach of most mobile simulators. It shows you whether an app looks right and behaves right.
It **can't** show you:

- whether it is fast enough on the device, or uses too much memory;
- how colours and text look on the real display;
- bugs that only exist in the build for the device, or in its drivers.

To find more of these, the emulator would have to run the real Linux binary of the device.
[The plan](../plan.md#ideas) has that as an idea.

## The side panel

![The side panel next to the device](../../pictures/panel.png)

Right-click the device to open it, or press Cmd and `.` (Ctrl and `.` on Linux and Windows). `cargo run -- --panel` starts
with it open.

| Part | What it shows |
| --- | --- |
| **app** | Qubix OS and every built app in `apps/`; choosing one restarts the emulator with it |
| **appearance** | the skin, the theme, the zoom and the resolution |
| **device state** | the simulated battery, Wi-Fi and cap; every change is sent to the app as an event |
| **events** | what was sent to the app, and what the app wrote into its log |
| **frame** | the size of the last frame in pixels |
| **latency** | the time from an event until the emulator has the new frame, with the last 40 as a graph |

A frame that comes more than half a second after the last event doesn't count, because it belongs to an
animation. The latency includes up to 16 ms of waiting, because the emulator looks for a new frame about 60 times a
second. It is measured on your computer and says nothing about the speed of the device.

The panel reads its colours from the theme files of the kit, so it always matches the theme on the display.

## Browser catalogue

Download the raw HTML files to run the demos offline, or run `zig build catalogue`
with Python 3 available as `python3`. No server is needed.

| Offline demo | Build output | What to try |
| --- | --- | --- |
| [First-time setup](../../walkthrough.html) | `zig-out/setup.html` | Type `hi`, press Enter and follow the highlighted keys in the keyboard guide. |
| [UI Kit catalogue](../../catalogue.html) | `zig-out/catalogue.html` | Open `#command` and type `op`. Press F1 for its guide, where `Z/C` picks Disabled, and F1 again. |

To refresh the saved demos after a change, copy the two build outputs to
`docs/walkthrough.html` and `docs/catalogue.html` respectively.

The build compiles the [launcher](../../../system/system.zig), the
[kit](../../../kit/kit.zig) and the Zig template's [catalogue](../../../templates/zig/src/catalogue.zig)
to WebAssembly. The [adapter](../../../catalogue/bridge.zig) runs the catalogue app itself: the page
sends it key events, ticks while it asks for them and device events, and draws its frames, so
every demo is the one the app runs. The adapter also gives the page the index of demos: each
entry's kind, public names, keys, expected result and its source in Zig, C++, Rust and OCaml,
where OCaml's List is `list_screen.ml`. The [panel](../../../catalogue/components.js) beside the screen
shows the entry in front with links to the kit and to the example in the chosen language, a
stable link such as `#slider` and a reset; the list below searches with the catalogue's own
search. The [bundler](../../../catalogue/bundle.py) includes the code, font, licence and themes in the
HTML file.

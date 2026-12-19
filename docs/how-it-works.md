# How Qubix OS works

Qubix OS has three parts:

| Part | What it does | Language |
| --- | --- | --- |
| **The kit** | the library that apps are built with: canvas, text, widgets, themes, events | Zig |
| **The apps** | the home screen is one; each app is a process of its own | Zig today |
| **The emulator** | shows the device on your desktop and runs an app in it | Rust |

**On this page:** [what is emulated](#what-is-emulated) · [the two hosts](#the-two-hosts) ·
[from a key to a frame](#from-a-key-to-a-frame) ·
[the framebuffer](#the-framebuffer) · [the event protocol](#the-event-protocol) ·
[the render scale](#the-render-scale) · [font rendering](#font-rendering-at-this-size) ·
[how an app works](#how-an-app-works) · [the side panel](#the-side-panel) ·
[browser catalogue](#browser-catalogue) · [tests](#tests)

## What is emulated

![The emulator with the home screen](pictures/emulator.png)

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
| Caps | chips on the cap connector | only the name of the cap; no radio, GPS or NFC data yet |
| Processor and memory | four Cortex-A53 cores, 512 MB | **not emulated**: the app is compiled for your computer and runs natively |
| Linux and its drivers | a full Linux system | **not emulated** |

The kit can already use the Linux side, see [the two hosts](#the-two-hosts). We have tested that only with
simulated files. See the [remaining hardware checks](device.md#to-check).

This is the approach of most mobile simulators. It shows you whether an app looks right and behaves right.
It **can't** show you:

- whether it is fast enough on the device, or uses too much memory;
- how colours and text look on the real display;
- bugs that only exist in the build for the device, or in its drivers.

To find more of these, the emulator would have to run the real Linux binary of the device.
[The plan](plan.md#ideas) has that as an idea.

## The two hosts

The **host** is what gives an app its events and shows its frames. The kit knows two, and picks one when an
app starts:

| | Our emulator | Linux |
| --- | --- | --- |
| Used when | `QUBIX_FRAMEBUFFER` is set | it isn't set |
| Frames go into | the file of that name | `/dev/fb_lcd`, the display of the device |
| Keys come from | lines of text on standard input | the event file of the keyboard, in the binary format of Linux |
| Battery, Wi-Fi, time | events | files of Linux, read every 5 seconds |
| Render scale | 1 to 4 | 1 |

The code of the app is the same for both. [host.zig](../kit/host.zig) makes the choice,
[linux.zig](../kit/linux.zig) talks to Linux, and [keyboard.zig](../kit/keyboard.zig) translates its key
codes.

**Compatible framebuffer apps.** On macOS and Linux, the emulator sets
`CARDPUTER_FB` to the framebuffer path and `CARDPUTER_INPUT` to the pipe
that carries key events. The kit can also read these variables when another
program starts a Qubix app. This interface always uses the device resolution.

## From a key to a frame

![The emulator sends key events to the app on standard input. The app renders a frame into the framebuffer file, and the emulator displays it.](pictures/how-it-works.svg)

Say you click **fn** and then **F** on the device skin.

1. The emulator finds the key under the pointer.
2. Fn is a sticky modifier: it applies to the next key only. On the Fn layer, F is "up".
3. The emulator writes `key down up` to the standard input of the app. When you release the mouse
   button, it writes `key up up`.
4. The app handles the event and moves the selection.
5. It renders a new frame and writes it into the framebuffer file.
6. The emulator polls that file about 60 times a second and finds the new frame.
7. It enlarges the frame to the pixels of your monitor.
8. It displays the frame on the skin.

## The framebuffer

A framebuffer is memory that holds one frame: the colour of every pixel on the display. On the device,
Linux provides it as a device file. In the emulator it is a regular file, and the environment variable
`QUBIX_FRAMEBUFFER` has its path.

The format is **RGB565**, as on the device: 16 bits per pixel, little-endian, with 5 bits for red, 6 for
green and 5 for blue. A frame at the resolution of the device has 320 x 170 x 2 = 108,800 bytes.

## The event protocol

Events are lines of text on standard input. The protocol is text because it works the same on macOS,
Linux and Windows, it shows up readable in a log, and you can type it.

| Event | Meaning |
| --- | --- |
| `key down enter`, `key up enter` | a key is pressed and released |
| `key down ctrl+c` | a key with a modifier |
| `battery 82`, `charging on` | the battery |
| `wifi 3` | signal strength, 0 to 4; 0 is off |
| `clock 14:07`, `date 2026-12-18` | the time and the date, sent every minute |
| `uptime 192` | minutes since the start of the device |
| `cap lora` | the cap that is plugged in |
| `theme orange` | the theme |
| `scale 2` | the [render scale](#the-render-scale) |

[event.zig](../kit/event.zig) is the reference. This opens the first tile without the emulator:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

`frame.rgb565` then contains the last frame.

## The render scale

| ![Part of the home screen with smooth text](pictures/resolution-monitor.png) | ![The same part with visible pixels](pictures/resolution-device.png) |
| --- | --- |
| **monitor:** rendered at the resolution of your monitor | **device:** the 320 x 170 pixels of the real display, enlarged |

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many
real pixels one logical pixel covers in each direction. On the device it is 1.

The emulator asks for a larger scale, so that text is rendered at the resolution of your monitor
instead of being enlarged afterwards. At scale 2 a frame has 640 x 340 pixels, and the emulator
recognises the scale by the size of the file.

You choose between the two in the [side panel](#the-side-panel), under **resolution**. **device** sets the scale back to 1
and enlarges the frame instead. This shows
every pixel that the device has. Use it to check a layout before you trust it.

In both modes the emulator enlarges by whole numbers only. Any other factor would blur the frame, which
is why the zoom levels depend on the pixel density of the monitor.

## Font rendering at this size

A font stores glyphs as outlines. To display one, the outline is *rasterised*: each pixel gets a value
for how much of it the outline covers. At 8 x 14 pixels per glyph, strokes are 1.4 pixels wide and rarely
match the pixel grid.

![The letter a as an outline, anti-aliased, and hinted to one bit](pictures/letters.png)

- **Anti-aliasing** keeps the partial coverage as intermediate colours. The shape is right. Enlarged, the
  edges look blurry.
- **Hinting** moves the outline onto the pixel grid. With one bit per pixel the result is sharp, but the
  glyphs are distorted.

We use anti-aliasing, blended in linear light so that thin strokes keep their weight. A pixel of the device
is only about 0.13 mm wide, so the soft edges should be hard to see there. We still have to check that on
the real display.

[font.py](../scripts/font.py) rasterises the font once for every scale, so the kit needs no font library
at run time.

## How an app works

An app implements two functions:

```zig
pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
```

The runtime of the kit does the rest. It waits for an event, passes key events to the app, and then asks it
for a new frame. It is event-driven, so an idle app doesn't use the CPU.

An app that needs time, for an animation or to notice a key that is held, has two more functions:

```zig
pub fn tickInterval(self: *const App) ?u32      // milliseconds until the next tick, or none
pub fn tick(self: *App, elapsed_ms: u32) void   // the time since the last tick
```

The cube on the [lock screen](design.md#lock-screen) asks for 25 ticks a second while it turns, and for none while it rests.

`context` contains the theme and the device status. An app never uses a literal colour. It uses a
[colour role](design.md#themes) such as `theme.main` or `theme.highlight`, and the theme file defines the colour. A new theme is
therefore a new text file, like [default.theme](../kit/assets/themes/default.theme).

## The side panel

![The side panel next to the device](pictures/panel.png)

| Part | What it shows |
| --- | --- |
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

Run `zig build catalogue` with Python 3 available as `python3`. Open
`zig-out/catalogue.html` in a browser. No server is needed. Add `#message`
to the URL to open the Message sketch. Press `Z/C` to select a bubble,
`F/X` to try an attachment or the disabled state, and `H` for help.

The build compiles the [launcher](../system/system.zig) and
[kit](../kit/kit.zig) to WebAssembly so the browser runs their drawing
code. The [adapter](../catalogue/bridge.zig) supplies simulated events
and frames. The [bundler](../catalogue/bundle.py) includes the code,
font, licence and themes in the HTML file. The
[proposed controls](../catalogue/components.js) are interactive sketches.
The language selector previews example paths for the
[planned templates](design.md#app-templates).

The same build writes `zig-out/setup.html` with the current [shortcuts](design.md#shortcuts).
The [saved walkthrough sketch](walkthrough.html) preserves an earlier
version with different shortcuts. Download that file to open it offline.

Open the
[full walkthrough](design.md#walkthrough-order) and compare the
[typing sketches](../catalogue/typing.js). Use `#opening`, `#middle` or
`#finale` to jump to an exercise. Pocket tune starts silent. Enable
notes for synthesised playback with the browser's Web Audio API.

Open `#messages` for Messages and Radio. Tap Tab, hold Space, then
release it to see a new text. The check mark fits beside **Esc guide**.
Tap Tab to return to the draft. **Try again** resets the exercise and
keeps your progress. **Next example** continues the tour.

Exercises [start at full size](design.md#explore-the-launcher). Use
`#settings-compare` or `#quick-compare` to compare the earlier layout
with a goal above a smaller app. In `#settings`, Display is selected. Press
Enter to open Display. Tap C once to change Screen timeout from 2 min to
5 min. Z and C step through 30 s, 1 min, 2 min and 5 min. Press Esc to see
the updated summary. Reopen Display to check that the value stayed set.
These changes last only for the exercise.

In `#quick`, press D, then Esc to
leave the six controls, then Space on Home. Type `quick` and press Enter
to open the eight-row list. Press `3` for Airplane, then `7` for EXT power.
Esc after `3` cancels the selection.

Open `zig-out/guide-return.html` or choose **Compare A and B** in the
walkthrough to see [two ways back to the guide](design.md#returning-to-the-guide).
The shortcut `setup.html#practice` opens the same comparison. Each screen
runs its own copy of the exercise. **Replay both** sends three C presses
to each one. After the third press, A shows the recap and B stays on page
two. Press Z to step back or C to step forward. Esc under one screen
leaves the other unchanged.

Choose **Full walkthrough A** or **Full walkthrough B** to start a new tour
at the greeting. **Try page turn** jumps straight to the first exercise.
**Resume walkthrough** returns to the session you left to compare the two.

The A/B buttons above the typing styles set the return behaviour for all 24
exercises. Changing the mode during an exercise restarts that exercise.
Switching typing styles, resetting or changing installation type keeps the
mode. Opening `setup.html` directly starts the preview in A.

Try [locking](design.md#esc-and-tab) immediately in `#style`, midway
through Search or in any app example. Focus the screen and hold Tab
for 0.6 seconds. Release it, tap Tab once and press Enter. The preview
uses the launcher's lock screen and keeps the current exercise underneath.
A short Tab still performs the app action. The separate keyboard guide
keeps its own practice controls.

Use `#look` for theme settings, `#pins` for
[number shortcuts](design.md#number-keys-on-home), `#switch` for the
[app switcher](design.md#app-switcher), `#quick` for Quick Controls, `#search` for the prompt,
`#input` for bilingual typing, `#pinyin` for the open
candidate list, `#store` for Store or `#guide` for keyboard practice.

Three shortcuts to try in the browser sketches

- In `#search`, press Space, then Fn+M and Fn+L. Page Down and Page Up work
  too. The browser sends three single steps to the launcher. The native
  launcher still moves one row at a time.
- In `#sound`, press Space to start and R to save, or use the same key twice.
  The example shows a sample recording. It never opens the microphone.
- In `#ir`, tap Tab for Sound and again for TV. Press N for the next page.
  Hold Tab to lock without switching remotes.

To review the steps, choose **How to** during practice or press `?` on the guide card.
The same three instructions appear beside the screen. Esc returns to
the exact step you left. In `#pins`, select Messages, tap Tab and press
7 to assign it. Try 7 on the other page.

Use the on-screen buttons if the browser reserves a shortcut.

- In `#switch`, press Fn+Tab, Z twice and Enter to resume GPS.
- In `#editor`, press Enter, Ctrl+Tab twice and Ctrl+F to find `square`.
- In `#keyboard`, press Enter to connect. Fn+Esc sends Escape to the
  simulated laptop. Fn+Space opens Modes. Press 2 for Mouse.
- In `#camera`, press C to zoom, 6 to take a sample photo and 4 to
  open it. Esc restores the viewfinder. Z zooms out.

Both pages use the [renderer](../catalogue/render.js). The
[tour](../catalogue/tour.js) runs Home, Search and Lock through Zig.
Each live example replays its own keys through the launcher so that drawing
another preview leaves its selection intact. The browser simulates number
shortcuts, the switcher and Quick Controls. In grouped examples Esc
opens a practice list. Use F/X and Enter to choose another app.
Browser code handles the sample Pinyin dictionary and the guided examples
using the same app sketches as the design document. The
[setup simulation](../catalogue/setup.js) keeps OS configuration separate
from the tour and skips it on an existing system. State lasts only in the
open page. No Linux settings or network connections change.

## Tests

- **Unit tests** cover the kit, the home screen, the keyboard layers and the protocol.
- **Snapshot tests** render each built screen and compare it pixel by pixel with a saved image.
  The [planned tool sketches](design.md#tools-in-the-first-version) are outside these tests.
- **Integration tests** start the real system as a child process, send it events and check the frames, through
  both app interfaces.
- **Window tests** click keys and panel controls in a headless window.
- **Browser checks** run when you append `?test` to the catalogue URL
  before any `#` fragment. The result appears at the top of the page
  and in the tab title. They check navigation, shared pixels and text
  inside each message bubble in both themes. Open `setup.html?test` for the
  [setup checks](../catalogue/setup-checks.js). These exercise three typing styles
  across three starting systems, both return modes for all 24 examples,
  pausing and resuming, bilingual input, 12 lessons,
  validation and failure recovery. A separate pass reads the highlighted
  action, sends browser key events or uses the on-screen control, and
  checks the visible instructions for stray design notes. It tries the
  switcher, file switching, remote Escape and the camera controls.
  For all 24 exercises, the checks compare the
  visible app area before the first key with the underlying app in both
  layouts. In both themes they check the space between the last key hint
  and the completion mark. They exercise all four screen timeouts, both Quick Controls
  starts, a misplaced number and cancelling a swap without opening help.
  The checks also compare the preview pixel by
  pixel with direct launcher input in both themes, including page turns,
  typing, locking and returning to the same query or app. A timed press
  in Messages checks that locking leaves Chat open and a tap opens Radio.

See [Build and test](../README.md#build-and-test) for the commands.

---

[README](../README.md#documentation) · [Design](design.md) · [Plan](plan.md) · **How it works** · [Device](device.md)

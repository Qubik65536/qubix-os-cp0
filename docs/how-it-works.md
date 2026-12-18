# How Qubix OS works

Qubix OS has three parts:

| Part | What it does | Language |
| --- | --- | --- |
| **The kit** | the library that apps are built with: canvas, text, widgets, themes, events | Zig |
| **The apps** | the home screen is one; each app is a process of its own | Zig today |
| **The emulator** | shows the device on your desktop and runs an app in it | Rust |

**On this page:** [what is emulated](#what-is-emulated) · [from a key to a frame](#from-a-key-to-a-frame) ·
[the framebuffer](#the-framebuffer) · [the event protocol](#the-event-protocol) ·
[the render scale](#the-render-scale) · [font rendering](#font-rendering-at-this-size) ·
[how an app works](#how-an-app-works) · [tests](#tests)

## What is emulated

An app on the CardputerZero sees two interfaces: a **framebuffer** that it writes frames into, and
**input events** that it reads. The emulator implements these two. It doesn't emulate the processor:
the app is compiled for your computer and runs natively.

| | In the emulator |
| --- | --- |
| Display | 320 x 170 pixels in RGB565, like the device |
| Keyboard | all 46 keys, with the Fn and Sym layers that are printed on them |
| Battery, charging, Wi-Fi, caps | simulated: you set them in the side panel |
| Processor, memory, speed | **not emulated**: your computer is much faster |
| Linux and the hardware drivers | **not emulated** |

This is the approach of most mobile simulators. It starts fast and is easy to debug, but it can't
find a bug that only exists in the build for the device. For that, the emulator would have to run the
real Linux binary of the device. [The plan](plan.md#ideas) has that as an idea.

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
| `clock 14:07` | the time, sent every minute |
| `cap lora` | the cap that is plugged in |
| `theme orange` | the theme |
| `scale 2` | the render scale, see below |

[event.zig](../kit/event.zig) is the reference. This opens the first tile without the emulator:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

`frame.rgb565` then contains the last frame.

## The render scale

![The same screen rendered at the resolution of the monitor, and with device pixels](pictures/render-modes.png)

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many
real pixels one logical pixel covers in each direction. On the device it is 1.

The emulator asks for a larger scale, so that text is rendered at the resolution of your monitor
instead of being enlarged afterwards. At scale 2 a frame has 640 x 340 pixels, and the emulator
recognises the scale by the size of the file.

**Device pixels** in the side panel sets the scale back to 1 and enlarges the frame instead. This shows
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

`context` contains the theme and the device status. An app never uses a literal colour. It uses a **colour
role** such as `theme.main` or `theme.highlight`, and the theme file defines the colour. A new theme is
therefore a new text file, like [default.theme](../kit/assets/themes/default.theme).

## Tests

- **Unit tests** cover the kit, the home screen, the keyboard layers and the protocol.
- **Snapshot tests** render every screen and compare it, pixel by pixel, with a saved image. The screens in
  these documents are such images.
- **Integration tests** start the real system as a child process, send it events and check the frames.
- **Window tests** click keys and panel controls in a headless window.

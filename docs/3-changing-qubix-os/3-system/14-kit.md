# The Kit

The library that every screen of Qubix OS and every app is made with: how it gets keys, draws frames and shows text.
Source: [kit](../../../kit). To write an app with it, read [Making Apps](../../2-making-apps/README.md).

## What It Does Now

| Part | Source |
| --- | --- |
| The runtime: starts an app, gives it events and ticks, shows its frames. | [app.zig](../../../kit/app.zig) |
| The host: where events come from and where frames go. | [host.zig](../../../kit/host.zig), [linux.zig](../../../kit/linux.zig), [keyboard.zig](../../../kit/keyboard.zig) |
| The event protocol. | [event.zig](../../../kit/event.zig) |
| Opening another program and coming back. | [child.zig](../../../kit/child.zig), See [How Apps Run](15-how-apps-run.md) |
| Drawing: shapes, text, pictures, icons. | [canvas.zig](../../../kit/canvas.zig), [font.zig](../../../kit/font.zig), [picture.zig](../../../kit/picture.zig), [icon.zig](../../../kit/icon.zig) |
| Themes | [theme.zig](../../../kit/theme.zig), [their files](../../../kit/assets/themes) |
| Screens, layout and components. | [Kit/ui](../../../kit/ui), See [Components](16-components.md) |
| The interface for C, and the bindings for C++, Rust and OCaml. | [qubix.h](../../../kit/include/qubix.h), [c_app.zig](../../../kit/c_app.zig), [bindings](../../../kit/bindings) |
| Helpers for sound, files, radios and more. | [kit.zig](../../../kit/kit.zig) Lists Them All, [Helpers](../../2-making-apps/11-helper-reference.md) Explains Them |

## Decisions

| Choice | Why |
| --- | --- |
| Events are lines of text. | It works the same on macOS, Linux and Windows, it is readable in a log, and you can type it. |
| Apps draw in logical pixels. | The same code gives a frame for the device and a sharp one for a monitor. |
| The emulator enlarges by whole numbers only. | Any other factor would blur the frame. |
| Text is anti-aliased, not hinted. | At this size hinting distorts the letters. |
| The font is turned into pixels before the build. | The kit needs no font library at run time. |

## How It Works

### From a Key to a Frame

![The emulator sends key events to the app on standard input. The app renders a frame into the framebuffer file, and the emulator displays it.](../../pictures/how-it-works.svg)

Say you click **fn** and then **F** in the emulator.

1. The emulator finds the key under the pointer.
2. Fn counts for the next key only. On the Fn layer, F is "up".
3. The emulator writes `key down up` to the standard input of the app. When you release the mouse button, it writes `key up up`.
4. The app handles the event and moves the selection.
5. It renders a new frame and writes it into the framebuffer file.
6. The emulator looks at that file about 60 times a second and finds the new frame.
7. It enlarges the frame to the pixels of your monitor and shows it.

### The Two Hosts

The **host** gives an app its events and shows its frames. The kit picks one when an app starts, and the code of the app is the same for both:

|  | The Emulator | Linux |
| --- | --- | --- |
| Used When | `QUBIX_FRAMEBUFFER` Is Set | It isn't set. |
| Frames Go Into | The file of that name. | `/dev/fb_lcd`, the display of the device. |
| Keys Come From | Lines of text on standard input. | The event file of the keyboard, in the binary format of Linux. |
| Battery, Wi-Fi, Time | Events | Files of Linux, read every 5 seconds. |
| Render Scale | 1 To 4 | 1 |

**Other programs for the display.** On macOS and Linux the emulator also sets `CARDPUTER_FB` to the path of the framebuffer and `CARDPUTER_INPUT` to a pipe with the key
events of Linux. The kit can read these variables too, when another program starts an app of Qubix OS. This way always uses the resolution of
the device.

### The Framebuffer

A framebuffer is memory that holds one frame: the colour of every pixel on the display. On the device Linux provides it as a device file. In the emulator
it is a regular file.

The format is **RGB565**: 16 bits per pixel, little-endian, with 5 bits for red, 6 for green and 5 for blue. A frame at the resolution of the
device has 320 x 170 x 2 = 108,800 bytes.

### The Event Protocol

One event is one line on standard input. [event.zig](../../../kit/event.zig) is the reference.

| Event | What It Says |
| --- | --- |
| `key down enter`, `key up enter` | A key is pressed and released. |
| `key down ctrl+c`, `key down ctrl+shift+tab` | A key with modifiers, in the order `ctrl+`, `alt+`, `shift+`, `sym+`, `fn+`. |
| `key down shift+a` | The app gets `A`, with Shift set. |
| `key down sym+!` | The app gets the character of the Sym layer, with Sym set. |
| `key repeat enter` | A held key that the keyboard sends again: a press with `repeat` set. |
| `battery 82`, `charging on`, `plugged on` | The battery, whether it takes current, and whether the device is on the charger. |
| `wifi 3` | Signal strength, 0 to 4. 0 is off. |
| `clock 14:07`, `date 2026-12-18` | The time and the date, sent every minute. |
| `uptime 192` | Minutes since the start of the device. |
| `cap lora` | The cap that is plugged in. |
| `theme orange` | The Theme |
| `scale 2` | The [render scale](#the-render-scale). |
| `tick 100` | 100 ms have passed. |
| `focus off`, `focus on` | The app has left the front, or is back. Out of the front it draws nothing and gets no keys, but its ticks go on. |
| `hold esc 900`, `hold tab 900`, `hold off` | Esc or Tab has been down for 900 ms. The kit draws a notice until the key acts at 3 s or comes up. |
| `modifiers shift sym`, `modifiers none` | The modifier keys that are down now. |
| `screenshot saved`, `screenshot failed` | Fn+J has saved a picture, or couldn't. The kit says so for 1.5 s. |
| `level volume 60`, `level muted 60`, `level brightness 60` | An orange key has set the level. The kit shows it for 1.5 s. |
| `sync` | A question: the app answers `sync 16` or `sync none` once its frame shows every event before it, with the tick interval it asks for. |

- **Answers.** An app writes two kinds of lines on its standard output: the answer to `sync`, and `example done` for its
  [tour example](11-first-start.md#the-walkthrough-on-the-device).
- **Modifiers.** An app that wants to show them has `pub fn modifiersChanged(self: *App, modifiers: kit.Modifiers) void`, in Zig only. Fn is the field
  `function`. Out of the front it isn't called, so set your copy to `.{}` in `focused`. A `kit.MenuApp` doesn't pass it on to its pages.
- **Tests** set `QUBIX_CLOCK=manual`. Then time passes only with `tick`, and with `sync` the frames are the same every time.

This opens the first tile without the emulator, and leaves the last frame in `frame.rgb565`:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

### The Render Scale

| ![Part of the Home Screen with Smooth Text](../../pictures/resolution-monitor.png) | ![The Same Part with Visible Pixels](../../pictures/resolution-device.png) |
| --- | --- |
| **Monitor:** rendered at the resolution of your monitor. | **Device:** the 320 x 170 pixels of the real display, enlarged. |

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many real pixels one logical pixel covers in each
direction. On the device it is 1. The emulator asks for more, so that text is rendered at the resolution of your monitor. At scale 2 a frame has
640 x 340 pixels, and the emulator knows the scale by the size of the file.

You choose between the two in the [side panel](18-emulator.md#the-side-panel), under **resolution**. **device** shows every pixel that the device has. Use it to
check a layout before you trust it.

### Font Rendering at This Size

A font stores letters as outlines. To show one, the outline is *rasterised*: each pixel gets a value for how much of it the outline covers. At
8 x 14 pixels for a letter, strokes are 1.4 pixels wide and rarely match the pixels.

![The letter a as an outline, anti-aliased, and hinted to one bit](../../pictures/letters.png)

- **Anti-aliasing** keeps the partial coverage as colours in between. The shape is right. Enlarged, the edges look blurry.
- **Hinting** moves the outline onto the pixels. With one bit for a pixel the result is sharp, but the letters are distorted.

The kit uses anti-aliasing, blended in linear light so that thin strokes keep their weight. [font.py](../../../scripts/font.py) rasterises the font once for
every scale. A Chinese character is two cells wide, from a font of 12 pixels.

## Tested

- **Headless** on macOS, Linux and Windows, with unit tests and pictures of every built screen. See [Build and test](../1-build-and-test.md#how-the-tests-work).
- **On the device:** starting, drawing, keys, and giving the display back. [The device](../5-hardware.md#checked-on-a-device) has the details.
- **To check:** a pixel of the device is only about 0.13 mm wide, so soft edges should be hard to see there. Compare the text on the
  [real display](../5-hardware.md#to-check) with the emulator.

**Next:** [How Apps Run](15-how-apps-run.md) · **Back:** [Changing Qubix OS](../README.md)

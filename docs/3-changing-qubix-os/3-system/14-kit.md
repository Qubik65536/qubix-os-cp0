# The Kit

The kit is the library that every screen of Qubix OS and every app is made with. This page says how it gets keys, draws frames and shows text.
Source: [kit](../../../kit). To write an app with it, read [Making Apps](../../2-making-apps/README.md).

## What It Does Now

| Part | Source |
| --- | --- |
| The runtime starts an app, gives it events and ticks, and shows its frames. | [app.zig](../../../kit/app.zig) |
| The host says where events come from and where frames go. | [host.zig](../../../kit/host.zig), [linux.zig](../../../kit/linux.zig), [keyboard.zig](../../../kit/keyboard.zig) |
| The event protocol says how events are written. | [event.zig](../../../kit/event.zig) |
| An app can open another program and come back, see [How Apps Run](15-how-apps-run.md). | [child.zig](../../../kit/child.zig) |
| The canvas draws shapes, text, pictures and icons. | [canvas.zig](../../../kit/canvas.zig), [font.zig](../../../kit/font.zig), [picture.zig](../../../kit/picture.zig), [icon.zig](../../../kit/icon.zig) |
| Themes give the colours. | [theme.zig](../../../kit/theme.zig), [Theme Files](../../../kit/assets/themes) |
| The Ui has screens, layout and components, see [Components](16-components.md). | [kit/ui](../../../kit/ui) |
| There is an interface for C, and bindings for C++, Rust and OCaml. | [qubix.h](../../../kit/include/qubix.h), [c_app.zig](../../../kit/c_app.zig), [bindings](../../../kit/bindings) |
| Helpers do the work for sound, files, radios and more. The source lists them all, and the [Helper Reference](../../2-making-apps/11-helper-reference.md) explains them. | [kit.zig](../../../kit/kit.zig) |

## Decisions

| Choice | Why |
| --- | --- |
| Events are lines of text. | It works the same on macOS, Linux and Windows, it is readable in a log, and you can type it. |
| Apps draw in logical pixels. | The same code gives a frame for the device and a sharp one for a monitor. |
| The emulator enlarges by whole numbers only. | Any other factor would blur the frame. |
| Text is anti-aliased, not hinted. | At this size hinting distorts the letters. |
| The font is turned into pixels before the build. | The kit needs no font library at run time. |
| The kit unpacks PNG files with [its own code](../../../kit/inflate.zig), and doesn't use the unpacker of Zig's library. | On the device it takes 0.19 s for a photo of Camera in place of 0.53 s. A test gives both the same data, whole and damaged, and compares what they say. |
| Ticks keep to a fixed schedule: the time that a frame takes isn't added to the interval. | A game that draws for 10 ms would else be slower than it asks for. |
| Late ticks become one, with all the time that has passed, and the schedule starts again from there. | Queued ticks would play an old animation while the user waits. |
| All events that wait go before the next tick, in their order, and one frame shows them all. | A key would else wait for a frame of each one before it. An app that never catches up with its ticks would never hear a key, not even Esc. |
| When events never stop, the app still gets its tick and its frame after 50 ms. | The screen would else stand still. |
| The open page of a menu gets the releases of its held keys, then `focused`. | A tone or a movement that a held key started would else go on in the background. The page needs no code of its own for the releases. |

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
| Used When | `QUBIX_FRAMEBUFFER` Is Set | `QUBIX_FRAMEBUFFER` Isn't Set |
| Frames Go Into | The File of That Name | `/dev/fb_lcd`, the Display of the Device |
| Keys Come From | Lines of Text on Standard Input | The Event File of the Keyboard, in the Binary Format of Linux |
| Battery | Events | Events of the System While in Front, Otherwise Files of Linux, Read Every 5 Seconds |
| Wi-Fi, Time | Events | Files of Linux, Read Every 5 Seconds |
| Render Scale | 1 to 4 | 1 |

**Other Programs for the Display:** On macOS and Linux the emulator also sets `CARDPUTER_FB` to the path of the framebuffer and `CARDPUTER_INPUT` to a pipe with the key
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
| `key down ctrl+c`, `key down ctrl+shift+tab` | A key is pressed with modifiers, in the order `ctrl+`, `alt+`, `shift+`, `sym+`, `fn+`. |
| `key down shift+a` | The app gets `A`, with Shift set. |
| `key down sym+!` | The app gets the character of the Sym layer, with Sym set. |
| `key repeat enter` | The keyboard sends a held key again. It is a press with `repeat` set. |
| `battery 82`, `charging on`, `plugged on` | They give the charge of the battery, whether it takes current, and whether the device is on the charger. Each line sets only its own value, so a battery that is charging needs both of the last two. Qubix OS sends `plugged on` before `charging on`, and `charging off` before `plugged off`. On the charger the charge comes after them, and without one before them. So no step looks like an empty battery, or like one that is charging without a charger. `battery unknown` says that it doesn't answer. |
| `wifi 3` | The signal strength is 3, from 0 to 4. 0 is off. |
| `clock 14:07`, `date 2026-12-18` | They give the time and the date, and are sent every minute. |
| `uptime 192` | The device started 192 minutes ago. |
| `cap lora` | The LoRa cap is plugged in. |
| `theme orange` | The theme is orange. |
| `scale 2` | The [render scale](#the-render-scale) is 2. |
| `tick 100` | 100 ms have passed. |
| `focus off`, `focus on` | The app has left the front, or is back. Out of the front it draws nothing and gets no keys, but its ticks go on. |
| `hold esc 900`, `hold tab 900`, `hold off` | Esc or Tab has been down for 900 ms. The kit draws a notice until the key acts at 3 s or comes up. |
| `modifiers shift sym`, `modifiers none` | They name the modifier keys that are down now. |
| `screenshot saved`, `screenshot failed` | Fn+J has saved a picture, or couldn't. The kit says so for 1.5 s. |
| `level volume 60`, `level muted 60`, `level brightness 60` | An orange key has set the level. The kit shows it for 1.5 s. |
| `low_battery reminder 15`, `low_battery low`, `low_battery count 12`, `low_battery none` | They say what to show about a [low battery](07-screen-lock-and-battery.md#low-battery). The kit shows it, and Enter closes the reminder. On the device the charge and the charger come right before it, in the same write. |
| `sync` | It is a question. The app answers `sync 16` or `sync none` once its frame shows every event before it, with the tick interval it asks for. |

- **Answers:** An app writes two kinds of lines on its standard output: the answer to `sync`, and `example done` for its
  [tour example](11-first-start.md#the-walkthrough-on-the-device).
- **One question at a time:** Send the next line after the answer to `sync`, and read with a time limit. An app that leaves the front with a question open answers it only when it is back.
- **The end of the input** ends the app, after a frame that shows every event before it. It saves as when it leaves the front. An app out of the front draws
  nothing then either, and a line that is cut at the end does nothing.
- **Modifiers:** An app that wants to show them has `pub fn modifiersChanged(self: *App, modifiers: kit.Modifiers) void`, in Zig only. Fn is the field
  `function`. Out of the front it isn't called, so set your copy to `.{}` in `focused`. A `kit.MenuApp` doesn't pass it on to its pages.
- **Tests** set `QUBIX_CLOCK=manual`. Then time passes only with `tick`, and with `sync` the frames are the same every time. This holds for ticks, notices, the screen timeout and the battery, on Home and with an app in front.
  Real time goes on for what belongs to a program that runs: how long Esc or Tab is held over it, and how long it may take to quit.

This opens the first tile without the emulator, and leaves the last frame in `frame.rgb565`:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

### The Render Scale

| ![Part of the Home Screen with Smooth Text](../../pictures/resolution-monitor.png) | ![The Same Part with Visible Pixels](../../pictures/resolution-device.png) |
| --- | --- |
| **Monitor:** The frame is rendered at the resolution of your monitor. | **Device:** The 320 x 170 pixels of the real display are enlarged. |

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many real pixels one logical pixel covers in each
direction. On the device it is 1. The emulator asks for more, so that text is rendered at the resolution of your monitor. At scale 2 a frame has
640 x 340 pixels, and the emulator knows the scale by the size of the file.

You choose between the two in the [side panel](18-emulator.md#the-side-panel), under `Resolution`. There `Device` shows every pixel that the device has. Use it to
check a layout before you trust it.

### Font Rendering at This Size

A font stores letters as outlines. To show one, the outline is *rasterised*: each pixel gets a value for how much of it the outline covers. At
8 x 14 pixels for a letter, strokes are 1.4 pixels wide and rarely match the pixels.

![The letter a is shown as an outline, anti-aliased, and hinted to one bit.](../../pictures/letters.png)

- **Anti-aliasing** keeps the partial coverage as colours in between. The shape is right. Enlarged, the edges look blurry.
- **Hinting** moves the outline onto the pixels. With one bit for a pixel the result is sharp, but the letters are distorted.

The kit uses anti-aliasing, blended in linear light so that thin strokes keep their weight. [font.py](../../../scripts/font.py) rasterises the font once for
every scale. A Chinese character is two cells wide, from a font of 12 pixels.

## Tested

- **Headless:** The kit is tested on macOS, Linux and Windows, with unit tests and pictures of every built screen. [Build and Test](../1-build-and-test.md#how-the-tests-work) has more.
- **On the Device:** Starting, drawing, keys, and giving the display back were tested. [The Hardware](../5-hardware.md#checked-on-a-device) has the details.
- **To Check:** A pixel of the device is only about 0.13 mm wide, so soft edges should be hard to see there. Compare the text on the
  [real display](../5-hardware.md#to-check) with the emulator.

**Next:** [How Apps Run](15-how-apps-run.md) · **Back:** [Changing Qubix OS](../README.md)

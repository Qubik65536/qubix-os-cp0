# The kit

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

The code of the app is the same for both. [host.zig](../../../kit/host.zig) makes the choice,
[linux.zig](../../../kit/linux.zig) talks to Linux, and [keyboard.zig](../../../kit/keyboard.zig) translates its key
codes.

**Compatible framebuffer apps.** On macOS and Linux, the emulator sets
`CARDPUTER_FB` to the framebuffer path and `CARDPUTER_INPUT` to the pipe
that carries key events. The kit can also read these variables when another
program starts a Qubix app. This interface always uses the device resolution.

## From a key to a frame

![The emulator sends key events to the app on standard input. The app renders a frame into the framebuffer file, and the emulator displays it.](../../pictures/how-it-works.svg)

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
| `key down ctrl+c`, `key down ctrl+shift+tab` | a key with modifiers, in the order `ctrl+`, `alt+`, `shift+`, `sym+`, `fn+` |
| `key down shift+a` | Shift with a letter: the app gets `A`, with Shift set, so a text field types the capital |
| `key down sym+!` | a key typed with Sym: the app gets the character of the Sym layer, with Sym set |
| `key repeat enter` | a held key that the keyboard sends again: a press with `repeat` set |
| `battery 82`, `charging on`, `plugged on` | the battery, whether it takes current, and whether the device is on the charger |
| `wifi 3` | signal strength, 0 to 4; 0 is off |
| `clock 14:07`, `date 2026-12-18` | the time and the date, sent every minute |
| `uptime 192` | minutes since the start of the device |
| `cap lora` | the cap that is plugged in |
| `theme orange` | the theme |
| `scale 2` | the [render scale](#the-render-scale) |
| `tick 100` | 100 ms have passed |
| `focus off`, `focus on` | the app has left the front, or is back in front. Out of the front it draws nothing and gets no keys, but its ticks go on |
| `hold esc 900`, `hold tab 900`, `hold off` | Esc or Tab has been held for 900 ms, longer than a tap: the kit draws a notice over the app until the key acts at 3 s or comes up |
| `modifiers shift sym`, `modifiers none` | the modifier keys that are down now, for a screen that shows them, such as the keyboard lessons. An app that wants them has `pub fn modifiersChanged(self: *App, modifiers: kit.Modifiers) void`, in Zig only. Fn is the field `function`. Out of the front it isn't called, so set your copy to `.{}` in `focused`. A `kit.MenuApp` doesn't pass it on to its pages |
| `screenshot saved`, `screenshot failed` | Fn+J has saved what the screen shows, or couldn't: the kit says so over the app for 1.5 s |
| `level volume 60`, `level muted 60`, `level brightness 60` | an orange key has set the volume or the brightness: the kit shows it over the app for 1.5 s |
| `sync` | the app writes `sync 16` or `sync none` to standard output once its frame shows every event before it, with the tick interval it asks for |

With `QUBIX_CLOCK=manual` time passes only with `tick` events. Tests use this and `sync`
to get the same frames every time.

An app writes two lines on its standard output: the answer to `sync`, and `example done`
when it reports its [tour example](first-start.md#the-walkthrough-on-the-device) done.

[event.zig](../../../kit/event.zig) is the reference. This opens the first tile without the emulator:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

`frame.rgb565` then contains the last frame.

## The render scale

| ![Part of the home screen with smooth text](../../pictures/resolution-monitor.png) | ![The same part with visible pixels](../../pictures/resolution-device.png) |
| --- | --- |
| **monitor:** rendered at the resolution of your monitor | **device:** the 320 x 170 pixels of the real display, enlarged |

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many
real pixels one logical pixel covers in each direction. On the device it is 1.

The emulator asks for a larger scale, so that text is rendered at the resolution of your monitor
instead of being enlarged afterwards. At scale 2 a frame has 640 x 340 pixels, and the emulator
recognises the scale by the size of the file.

You choose between the two in the [side panel](emulator.md#the-side-panel), under **resolution**. **device** sets the scale back to 1
and enlarges the frame instead. This shows
every pixel that the device has. Use it to check a layout before you trust it.

In both modes the emulator enlarges by whole numbers only. Any other factor would blur the frame, which
is why the zoom levels depend on the pixel density of the monitor.

## Font rendering at this size

A font stores glyphs as outlines. To display one, the outline is *rasterised*: each pixel gets a value
for how much of it the outline covers. At 8 x 14 pixels per glyph, strokes are 1.4 pixels wide and rarely
match the pixel grid.

![The letter a as an outline, anti-aliased, and hinted to one bit](../../pictures/letters.png)

- **Anti-aliasing** keeps the partial coverage as intermediate colours. The shape is right. Enlarged, the
  edges look blurry.
- **Hinting** moves the outline onto the pixel grid. With one bit per pixel the result is sharp, but the
  glyphs are distorted.

We use anti-aliasing, blended in linear light so that thin strokes keep their weight. A pixel of the device
is only about 0.13 mm wide, so the soft edges should be hard to see there. We still have to check that on
the real display.

[font.py](../../../scripts/font.py) rasterises the font once for every scale, so the kit needs no font library
at run time.

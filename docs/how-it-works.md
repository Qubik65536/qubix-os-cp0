# How Qubix OS works

Qubix OS has three parts. Each does one job and knows little about the others.

| Part | Its job | Language |
| --- | --- | --- |
| **The kit** | draws text, icons and tiles, and reads keys | Zig |
| **An app** | decides what is on the screen. The home screen is an app too | Zig today |
| **The emulator** | pretends to be the device | Rust |

## How the emulator works

The emulator doesn't copy the chip of the CardputerZero. It copies what an app notices of the
device: **keys come in, a picture goes out.** The app itself runs as a normal program of your
computer.

![You press a key. The emulator sends it to the app as a line of text. The app writes its picture into a file, and the emulator shows it.](pictures/how-it-works.svg)

### What happens when you press a key

Say you click **fn** and then **F** on the body.

1. The emulator looks up which key is under the mouse. It knows the place of all 46.
2. Fn is a layer: it only changes the next key. F with Fn means "up".
3. It writes one line to the app: `key down up`. When you let go, it writes `key up up`.
4. The app reads the line and moves the selection.
5. It draws the whole screen again and writes the picture into a file.
6. The emulator looks at that file about 60 times a second. The picture is different, so it
   takes it.
7. It makes every pixel larger, by a whole number that fits your display.
8. You see the selection move.

When you type on your own keyboard, the matching key on the body goes down too.

### The picture

A picture is 320 by 170 pixels. Each takes two bytes, as on the real screen: 5 bits of red, 6 of
green and 5 of blue. That makes a file of 108,800 bytes, always the same size.

The emulator shows the colours the device can really show. It only enlarges by whole numbers, so
that a pixel stays a sharp square. This is why the sizes to choose from differ between displays.

### The messages

Keys and the state of the device use the same way in, one line each:

| Message | Means |
| --- | --- |
| `key down enter`, `key up enter` | a key goes down, and comes up |
| `key down ctrl+c` | a key with Ctrl |
| `battery 82`, `charging on` | the battery |
| `wifi 3` | bars of signal, 0 to 4; 0 is off |
| `clock 14:07` | the time, sent every minute |
| `cap lora` | which cap is plugged in |
| `theme orange` | which theme to use |

They are plain words on purpose: you can read them, test with them, and write them by hand. All
of them are in [message.zig](../kit/message.zig).

### Try it without the emulator

An app doesn't notice who is talking to it. This opens the first tile with no window at all:

```sh
zig build
head -c 108800 /dev/zero > screen.bin
printf 'battery 82\nkey down enter\n' | QUBIX_SCREEN=screen.bin zig-out/bin/qubix-system
```

The picture is now in `screen.bin`. The emulator does just this, and shows it.

### What is real and what is pretend

| | In the emulator |
| --- | --- |
| The app | real: the same source code as on the device |
| Size, colours and pixels of the screen | real |
| What each key sends | taken from the labels on the device |
| Battery, charging, Wi-Fi and caps | pretend: you set them in the side panel |
| Speed | **not real**: your computer is much faster |
| How the screen looks in your hand | **not real**: a pixel on your monitor is several times larger |

## How an app works

An app is two functions. One gets a key, the other draws:

```zig
pub fn key(self: *App, press: kit.KeyPress) kit.Next
pub fn draw(self: *const App, screen: *kit.Screen, look: kit.Look) void
```

The kit does the rest: it waits for a message, hands over the key, asks for a drawing and shows
it. It draws only after something happened, so an app that waits costs almost nothing.

`look` holds the theme and the state of the device. An app never picks a colour itself. It asks
for "the main colour" or "the colour of names", and the theme file answers. A new theme is
therefore a new text file, like [default.theme](../kit/assets/themes/default.theme).

## Why letters are hard on this screen

A font is stored as outlines. To show a letter, its outline is laid over the pixels, and each
pixel has to decide: on or off?

![The letter a as an outline over a grid, then smooth with gray pixels, then fitted onto whole pixels](pictures/letters.png)

A letter here gets only 8 by 14 pixels, and a stroke should be a little wider than one pixel.
There are two ways out, and neither is perfect:

- **Smooth:** a pixel that is half covered becomes gray. The shape is right, but enlarged it
  looks blurry.
- **Fitted:** strokes move onto whole pixels. It is sharp, but curves turn into steps and the
  letters look a little crooked.

A normal computer uses the smooth way, with several times more pixels for each letter, so you
never notice. **Today Qubix OS uses fitted letters.** We will compare both on the real screen,
where a pixel is only about 0.13 mm wide, before we settle it.

## How we notice mistakes

- **Pictures:** the tests draw every screen and compare it with a saved picture, pixel by pixel.
  The screens in these documents come from the same run, so they show the real system.
- **The whole way:** one test starts the real system inside the emulator's code, presses keys and
  checks the picture that comes out.
- **The window:** other tests click keys and panel buttons in a window that exists only for the
  test.

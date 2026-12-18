# Design

What we have decided, and what is still open. Last change: Dec 18, 2026.

## The system

Qubix OS is a home screen and a set of tools for the M5Stack CardputerZero, in
the style of a terminal.

It starts as a package on the stock system. One command installs it, one command
goes back. Our own SD card image may come later, so the launcher brings its own
fonts, icons and settings and never relies on files from the stock launcher.
Linux and its drivers stay underneath; everything you see is ours.

| Part | Language |
| --- | --- |
| The system and its tools | Zig |
| The emulator | Rust, with GPUI and GPUI Kit |
| Scripts | OCaml; if that can't work, Python; if that can't work, sh |

## Home, search and lock

**Home.** Six tiles per page, one page per group. `F X Z C` move, as printed on
the keys, and Enter opens. Apps from the stock store get a group of their own.

**Search.** Space opens a prompt. Type part of a name, press Enter. Moving needs Fn
here, because plain letters are typed.

**Esc and Tab** do what the stickers on the device say:

| Key | Tap | Hold |
| --- | --- | --- |
| Esc | back | home |
| Tab | Tab | lock |

**Lock screen.** Time, date, battery, network, cap, time since start. The date takes
two lines beside the time: the day of the week, then the date. Both lines together
are centred on the height of the time. Tab, then Enter, unlocks.

Beside them a cube scrambles and solves itself, in the colours of the theme. It stops
when the screen goes dark.

Dates are written `Dec 18, 2026` everywhere.

## Look and themes

One font, square corners, thin lines, a prompt as the title, key hints at the bottom.
We draw the icons ourselves, 24 by 24 pixels each.

The font is Monaspace Krypton Medium, 8 pixels per letter, 40 letters per line. Only the
date on the lock screen is smaller, 7 pixels, so that it fits. It isn't a pixel font, so
its edges are smoothed, and each letter gets the width it was drawn for: squeezing it
makes it ugly. Judge text at the real size of the screen, 43 mm wide, not enlarged.

A theme is one small file: colours named by their job, how the selected tile is
drawn, and a wallpaper. Code asks for "main" or "highlight", never for "blue". A
new theme is a new file, with no change to the code. There are two to start with.

| Job | Used for | Default | Orange |
| --- | --- | --- | --- |
| main | lines, corners, key badges | `#56728B` | `#FF7E30` |
| text on main | text and icons on the main colour | `#FFFFFF` | `#16181A` |
| highlight | prompt, cursor, page dot | `#FF7E30` | `#8CB4D5` |
| background | behind everything | `#081018` | `#101010` |
| tile | tiles and panels | `#182029` | `#181C21` |
| icon | icons, small coloured labels | `#7490A9` | `#FF7E30` |
| name | names and titles | `#CFDAE2` | `#E6E8EA` |
| text | other text | `#94A9BA` | `#A6ABB0` |
| wallpaper | the wallpaper | `#2F4252` | `#3A3F44` |

The selected tile:

- **Default:** filled with the main colour, white icon and name, corners in the
  highlight colour.
- **Orange:** a frame in the main colour on a slightly lighter tile (`#292C31`), and
  a solid square of the main colour behind the icon.

The screen shows 32 steps of red and blue and 64 of green. That is too few for dark
shades, which can turn green, so the dark colours above are ones it shows exactly.

`#56728B` and `#FF7E30` are fixed. We never lighten, darken or tint them to solve a
problem; we use less of them. `#56728B` is too dark for small text on a dark
background, so small blue text has its own, lighter blue.

Both themes come with the Qubix cube as wallpaper. It shows where there is room for it,
and text on top of it must be easy to read. You can add your own themes in a folder on
the device.

## Apps

An app gets a screen to draw on and a stream of key presses, and exits when it is
done. The device and the emulator provide the same two things.

In the emulator the screen is a plain file, and keys arrive on standard input as lines
of text, such as `key down enter`. The state of the device comes the same way, such as
`battery 82`. This works the same on macOS, Linux and Windows, and you can try an app by
typing. `kit/message.zig` lists every message.

A small kit, written in Zig, gives apps the theme, text, lists, key hints and
input. C++, Rust and OCaml use it through thin wrappers. An app may skip the kit.
Command-line programs run in the terminal app.

Each app is one folder with an `app.conf`, an icon and the source. One command
does the rest:

```
./qubix new rust pixel-pet     make a working app
./qubix run pixel-pet          open it in the emulator
./qubix test pixel-pet         run its tests
./qubix push pixel-pet         build it, send it to the device, open it
```

Underneath it uses `zig build`, `cargo`, `dune`, and Zig's compiler for C++.
Demos and small apps live in `apps/`; the command also takes a path to a folder
anywhere else.

## Emulator

It looks like the device alone, with no window frame. A shortcut opens a side
panel: which app to run, body, theme, size, battery, charging, Wi-Fi, cap, the
app's log, screenshots.

We draw the body ourselves, as shapes and not as a photo, so it is sharp at any
size. There is a transparent black one and a gray one. Stickers, key labels and the
Fn and Sym layers match the real device, with the Qubix cube in place of the
maker's logo.

It runs on macOS and Linux first, and on Windows too. Apps run as normal programs
of the computer, so they start fast, but it doesn't show how fast they are on the
device. GPS and radio data come from recorded files.

## Tools in the first version

Settings, terminal, files, search and the lock screen are part of the system. Then:

- **SSH and network info:** saved hosts, addresses, Wi-Fi channels nearby.
- **App switcher:** jump between open apps, with the memory each one uses.
- **Keyboard mode:** the device as a keyboard and mouse for a computer.
- **GPS** (LoRa cap): position, satellites, speed, and a saved track.
- **LoRa messages** (LoRa cap): short texts between two devices. The only tool that
  sends by radio, within the rules of the region.
- **Sub-GHz listener** (CC1101 cap): signal levels, and saving what it hears.
- **NFC reader** (CC1101 cap): the type, ID and plain text of a tag.

## Open

- The colour for warnings. It must differ from orange.

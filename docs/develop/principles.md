# Principles

What it looks like, how it behaves, and why. Screenshots show the running system or emulator.
Sketches illustrate planned features. Last change: Dec 21, 2026.

**Screens** · [Home number keys](system/home.md#number-keys-on-home) · [Settings in search](system/search.md#settings-in-search) ·
[App catalogue](system/templates.md#app-templates) ·
[Settings](apps/settings.md#design) · [Quick Controls](system/quick-controls.md#quick-access-to-settings) ·
[Terminal](apps/terminal.md#design) · [Calculator](apps/calculator.md#design) · [Text Editor](apps/editor.md#design) ·
[App switcher](system/app-switcher.md) · [Network IP panel](apps/network.md#network) · [SSH](apps/network.md#ssh) · [Tailscale](apps/network.md#tailscale) ·
[Keyboard and mouse](apps/keyboard.md#design) ·
[Infrared remote](apps/infrared.md#design) · [Voice recorder](apps/recorder.md#design) ·
[Audio scope](apps/scope.md#design) · [Chiptune tracker](apps/tracker.md#design) ·
[Music](apps/music.md#design) ·
[LoRa text and voice](apps/messages.md#design) · [GPS](apps/gps.md#design) ·
[Satellites](apps/satellites.md#design) · [Aircraft](apps/aircraft.md#design) · [Radio](apps/radio.md#design) ·
[Sub-GHz listener](apps/listener.md#design) · [NFC](apps/nfc.md#design) ·
[Simplified Chinese input](system/chinese-input.md#simplified-chinese-input) · [Python](apps/code.md#design) · [Store](apps/store.md#design) · [Camera](apps/camera.md#design) ·
[Trace](apps/games.md#trace) · [Bank Shot](apps/games.md#bank-shot) · [Key Lab](apps/games.md#key-lab) ·
[First boot and keyboard guide](system/first-start.md#first-boot-and-keyboard-guide)

## The idea

**Everything within reach of the keyboard, and nothing on the screen that has no job.**

The look comes from the terminal: one font, square corners, thin lines, a prompt as the title,
and the keys you can press always at the bottom. Every screen has a plain background behind its
content.

Qubix includes its own fonts, icons and settings. It runs on Linux with the
device drivers already installed. A Qubix SD card image is planned.

## Themes

| Default | Orange |
| --- | --- |
| ![Second page in the default theme](../pictures/home-second-page.png) | ![Second page in the orange theme](../pictures/home-second-page-orange.png) |
| ![The colours of the default theme and their roles](../pictures/colours.png) | ![The colours of the orange theme and their roles](../pictures/colours-orange.png) |

A theme is one small file that gives every **colour role** a colour. Code asks for "main" or
"highlight", never for "blue". So a new theme is a new file, with no change to the code.

| Role | Used for | Default | Orange |
| --- | --- | --- | --- |
| main | lines, corners, key badges | `#56728B` | `#FF7E30` |
| text-on-main | text and icons on the main colour | `#FFFFFF` | `#16181A` |
| highlight | prompt, cursor, page dot | `#FF7E30` | `#8CB4D5` |
| background | behind everything | `#081018` | `#101010` |
| tile | tiles and panels | `#182029` | `#181C21` |
| selected-tile | the tile you are on | `#56728B` | `#292C31` |
| icon | icons, small coloured labels | `#7490A9` | `#FF7E30` |
| name | names and titles | `#CFDAE2` | `#E6E8EA` |
| text | other text | `#94A9BA` | `#A6ABB0` |
| wallpaper | the wallpaper, quiet lines | `#2F4252` | `#3A3F44` |
| disabled | text, icons and lines of a disabled control | `#647A8E` | `#70757A` |

A theme also says how the selected tile looks. In the default theme it is filled. In the orange
theme it has a frame and a solid square behind the icon, because a whole tile in bright orange
would drown everything else.

Rules that hold for both:

- **`#56728B` and `#FF7E30` are fixed.** We never lighten, darken or tint them to solve a
  problem; we use less of them. `#56728B` is too dark for small text on a dark background, so
  small blue text has its own, lighter blue.
- **Dark colours are ones the screen can show.** It has only 32 steps of red and blue and 64 of
  green, and dark shades in between turn green.
- **Text on the wallpaper must be easy to read.** Both themes come with the Qubix cube, and it
  shows only where there is room.

**Decided (Dec 22, 2026), not built:** your own themes are files in `~/.config/qubix/themes`, such as `night.theme`, and
Settings lists them after the two that come with Qubix OS. One with a mistake is listed too, and says which line is
wrong. It comes after the first release, as nothing else depends on it.

## Text and icons

The font is Monaspace Krypton Medium with an advance width of 8 pixels, so 40 characters fit on a line.
On the lock screen the clock is twice as large, and the date smaller, with 7 pixels. Glyphs are anti-aliased, which keeps their
shape; [font rendering at this size](system/kit.md#font-rendering-at-this-size) explains the choice.

We draw the icons ourselves, 24 by 24 pixels each. They are text files in which `#` is a pixel,
so you can change them in any editor.

## Which language for what

| Part | Language |
| --- | --- |
| The system and its tools | Zig |
| The emulator | Rust |
| Scripts | OCaml; if that can't work, Python; if that can't work, sh |

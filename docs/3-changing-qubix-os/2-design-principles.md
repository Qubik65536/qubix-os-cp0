# Design Principles

What Qubix OS looks like, how it behaves, and why. These rules hold for every screen.

## The Idea

**Everything within reach of the keyboard, and nothing on the screen that has no job.**

- The look comes from the terminal: one font, square corners, thin lines, and a prompt as the title.
- The keys that you can press are always at the bottom.
- Every screen has a plain background behind its content.
- Qubix OS brings its own fonts, icons and settings. It runs on Linux, with the drivers that the device already has.

## Themes

| Default | Orange |
| --- | --- |
| ![Second page in the default theme](../pictures/home-second-page.png) | ![Second page in the orange theme](../pictures/home-second-page-orange.png) |
| ![The colours of the default theme and their roles](../pictures/colours.png) | ![The colours of the orange theme and their roles](../pictures/colours-orange.png) |

A theme is one small file that gives every **colour role** a colour. Code asks for "main" or "highlight", never for "blue". So a new theme is a new text file, like
[default.theme](../../kit/assets/themes/default.theme), with no change to the code. **Never use a literal colour in an app.**

| Role | Used For | Default | Orange |
| --- | --- | --- | --- |
| Main | Lines, corners, key badges. | `#56728B` | `#FF7E30` |
| Text-on-Main | Text and icons on the main colour. | `#FFFFFF` | `#16181A` |
| Highlight | Prompt, cursor, page dot. | `#FF7E30` | `#8CB4D5` |
| Background | Behind Everything | `#081018` | `#101010` |
| Tile | Tiles and panels. | `#182029` | `#181C21` |
| Selected-Tile | The tile you are on. | `#56728B` | `#292C31` |
| Icon | Icons, small coloured labels. | `#7490A9` | `#FF7E30` |
| Name | Names and titles. | `#CFDAE2` | `#E6E8EA` |
| Text | Other Text | `#94A9BA` | `#A6ABB0` |
| Wallpaper | The wallpaper, quiet lines. | `#2F4252` | `#3A3F44` |
| Disabled | Text, icons and lines of a disabled control. | `#647A8E` | `#70757A` |

| Rule | Why |
| --- | --- |
| `#56728B` and `#FF7E30` are fixed. We never lighten, darken or tint them, we use less of them. | |
| Small blue text has its own, lighter blue. | `#56728B` is too dark for small text on a dark background. |
| Dark colours are ones that the screen can show. | It has only 32 steps of red and blue and 64 of green, and dark shades in between turn green. |
| Text on the wallpaper must be easy to read. | Both themes come with the Qubix cube, and it shows only where there is room. |
| A theme says how the selected tile looks: filled in the default theme, a frame and a solid square behind the icon in the orange one. | A whole tile in bright orange would drown everything else. |

**Decided, not built:** your own themes will be files in `~/.config/qubix/themes`, such as `night.theme`, and Settings will list them after the two that come with Qubix OS. One with a mistake will be listed too, and say which line is
wrong. This comes after the first release, as nothing else depends on it.

## Text and Icons

- **The font** is Monaspace Krypton Medium. Each letter takes 8 pixels, so 40 fit on a line. A Chinese character takes two. On the lock screen the clock is twice as large, and the date smaller, with 7 pixels.
- **Letters have soft edges**, which keeps their shape. [Font rendering at this size](3-system/14-kit.md#font-rendering-at-this-size) explains why.
- **Icons** are 24 by 24 pixels, and we draw them ourselves. They are text files in which `#` is a pixel, so you can change them in any editor.
- **Dates** are written `Dec 18, 2026`.

## Which Language for What

| Part | Language |
| --- | --- |
| The system, the kit and the apps. | Zig. One demo, the Christmas tree, is in Rust. |
| The Emulator | Rust |
| Scripts | OCaml. If that can't work, Python. If that can't work, sh. |

**Next:** [Home Screen](3-system/01-home-screen.md) · **Back:** [Changing Qubix OS](README.md)

# Design Principles

This page says what Qubix OS looks like, how it behaves, and why. The rules hold for every screen.

## The Idea

**Everything is within reach of the keyboard, and nothing on the screen is without a job.**

- The look comes from the terminal: one font, square corners, thin lines, and a prompt as the title.
- The keys that you can press are always at the bottom. They have the names that are printed on them: the arrows are `F X Z C`, `F/X` and `Z/C`, also in a game where W A S D do the same.
- Every screen has a plain background behind its content.
- Qubix OS brings its own fonts, icons and settings. It runs on Linux, with the drivers that the device already has.

## Themes

| Default | Orange |
| --- | --- |
| ![Second Page of Home in the Default Theme](../pictures/home-second-page.png) | ![Second Page of Home in the Orange Theme](../pictures/home-second-page-orange.png) |
| ![Colours of the Default Theme and Their Roles](../pictures/colours.png) | ![Colours of the Orange Theme and Their Roles](../pictures/colours-orange.png) |

A theme is one small file that gives every **colour role** a colour. Code asks for "main" or "highlight", never for "blue". So a new theme is a new text file, like
[default.theme](../../kit/assets/themes/default.theme), with no change to the code. **Never use a literal colour in an app.**

In Settings a theme has the name of its main colour, `#56728B` or `#FF7E30`. That is exact, and it is the value of `main` in its file. In the documents and in the emulator the two are Default and Orange, after their files.

In `settings.conf` the line is `theme default` or `theme orange`, in small letters. With any other word, also `Orange`, Qubix OS shows the default theme and says nothing.

| Role | Used For | Default | Orange |
| --- | --- | --- | --- |
| Main | Lines, Corners and Key Badges | `#56728B` | `#FF7E30` |
| Text-on-Main | Text and Icons on the Main Colour | `#FFFFFF` | `#16181A` |
| Highlight | Prompt, Cursor and Page Dot | `#FF7E30` | `#8CB4D5` |
| Background | Behind Everything | `#081018` | `#101010` |
| Tile | Tiles and Panels | `#182029` | `#181C21` |
| Selected-Tile | The Tile You Are On | `#56728B` | `#292C31` |
| Icon | Icons and Small Coloured Labels | `#7490A9` | `#FF7E30` |
| Name | Names and Titles | `#CFDAE2` | `#E6E8EA` |
| Text | Other Text | `#94A9BA` | `#A6ABB0` |
| Wallpaper | The Wallpaper and Quiet Lines | `#2F4252` | `#3A3F44` |
| Disabled | Text, Icons and Lines of a Disabled Control | `#647A8E` | `#70757A` |

| Rule | Why |
| --- | --- |
| `#56728B` and `#FF7E30` are fixed. We never lighten, darken or tint them. We use less of them instead. | |
| Small blue text has its own, lighter blue. | `#56728B` is too dark for small text on a dark background. |
| Dark colours are ones that the screen can show. | It has only 32 steps of red and blue and 64 of green, and dark shades in between turn green. |
| Text on the wallpaper must be easy to read. | Both themes come with the Qubix cube, and it shows only where there is room. |
| A theme says how the selected tile looks. It is filled in the default theme, and has a frame and a solid square behind the icon in the orange one. | A whole tile in bright orange would drown everything else. |

**Decided, Not Built:** Your own themes will be files in `~/.config/qubix/themes`, such as `night.theme`, and Settings will list them after the two that come with Qubix OS. One with a mistake will be listed too, and say which line is
wrong. This comes after the first release, as nothing else depends on it.

## Text and Icons

- **The font** is Monaspace Krypton Medium. Each letter takes 8 pixels, so 40 fit on a line. A Chinese character takes two. On the lock screen the clock is twice as large, and the date smaller, with 7 pixels.
- **Letters have soft edges**, which keeps their shape. [Font rendering at this size](3-system/14-kit.md#font-rendering-at-this-size) explains why.
- **Icons** are 24 by 24 pixels, and we draw them ourselves. They are text files in which `#` is a pixel, so you can change them in any editor.
- **Dates** are written `Dec 18, 2026`.

## Which Language for What

| Part | Language |
| --- | --- |
| The System, the Kit and the Apps | We use Zig. Christmas Tree, Firework, Snake, Tank Battle, Road Fighter and the arcade games are in Rust. |
| The Emulator | We use Rust. |
| Scripts | We use OCaml. If that can't work, we use Python, and if that can't work, sh. |

**Next:** [Home Screen](3-system/01-home-screen.md) · **Back:** [Changing Qubix OS](README.md)

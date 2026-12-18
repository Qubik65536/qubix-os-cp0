# Qubix OS for CardputerZero

A home screen and a set of tools for the M5Stack CardputerZero, in the style of a
terminal. It comes with an emulator that looks like the device.

![The emulator with its side panel](docs/pictures/emulator.png)

**This is an early version.** The emulator and the home screen work. The apps on it are
placeholders, and nothing runs on the real device yet. [The plan](docs/plan.md) says what
comes next.

## Try it

You need [Zig](https://ziglang.org) 0.17 and [Rust](https://rustup.rs). Rust picks the
right version for the emulator by itself.

```
zig build
cd emulator
cargo run
```

The first start takes a few minutes, because the window library is large.

| To | Do this |
| --- | --- |
| move and open | F X Z C or the arrow keys, then Enter |
| go back | Esc |
| press a key on the device | click it; Fn, Sym, Shift, Ctrl and Alt count for the next key |
| open the side panel | right-click the device, or Cmd and . (Ctrl and . on Linux and Windows) |
| move the window | drag the body |
| quit | Cmd Q (Ctrl Q on Linux and Windows) |

It is made for macOS, Linux and Windows, but has only been tried on macOS so far.

## Where things are

| Folder | What is in it |
| --- | --- |
| `kit/` | what every app is built from: screen, text, icons, themes, keys (Zig) |
| `system/` | the home screen (Zig) |
| `emulator/` | the device on your desk (Rust) |
| `scripts/` | helpers; `font.py` makes the font file |
| `docs/` | [design](docs/design.md), [plan](docs/plan.md), [the hardware](docs/device.md) |

## Tests

```
zig build test                   the kit and the home screen, pictures included
zig build && cd emulator && cargo test      the emulator, with the real system in it
```

If a screen changes on purpose, `zig build pictures` saves the new pictures. Look at them
before you keep them.

## Licence

[Apache-2.0](LICENSE). These parts have their own licence:

| Part | From | Licence |
| --- | --- | --- |
| the font file in `kit/assets/fonts` | letters of Monaspace Krypton Medium, by GitHub | [OFL 1.1](kit/assets/fonts/LICENSE.txt) |
| the labels on the device in `emulator/assets` | letters of Montserrat, by the Montserrat project | [OFL 1.1](emulator/assets/LICENSE-labels.txt) |

This is a personal project, not made or supported by M5Stack. CardputerZero and M5Stack
are names of their owner.

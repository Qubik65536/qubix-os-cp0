# Games and Demos

There are three small games and two demos of what the screen can do. [How to Use Them](../../1-using-qubix-os/6-apps/25-games.md)

| Trace | Bank Shot | Key Lab |
| --- | --- | --- |
| ![The trace is two moves from the first contact.](../../pictures/trace.png) | ![The first beam bounced into a receiver, one of two.](../../pictures/bank-shot.png) | ![QUBIX is typed, and X is lit with ASCII 88.](../../pictures/key-lab.png) |

Trace, Bank Shot and Key Lab are on the page of games on Home. The [Catalogue](../3-system/17-app-templates.md) and Christmas
Tree are on the page of demos after it.

### Trace

[Source](../../../apps/trace). You draw one line through three contacts of a circuit board. It can't cross a chip, the edge or
itself. There is one board of 15 by 7 cells. [Its README](../../../apps/trace/README.md) explains the code, and how to change the board.

### Bank Shot

[Source](../../../apps/bank-shot). You turn and drive a rover, and bounce its beam off mirrors into two receivers. Each mirror
turns the beam by a right angle. The title counts the receivers that were hit. [Its README](../../../apps/bank-shot/README.md)
explains the code, and how to change the arena.

### Key Lab

[Source](../../../apps/key-lab). It lights the key that you type and shows its ASCII code as a number and as eight bits: `X` is
88, or `01011000`. A letter counts as the capital that is printed on its key, with Shift or without, so that each key has one
number. Space replays the last eight keys. It shows only keys that are typed in Key Lab itself.
[Its README](../../../apps/key-lab/README.md) explains the code.

### Christmas Tree

[Source](../../../apps/christmas-tree). It shows a turning tree of glowing particles, with lights, snow and shooting stars.
[Its README](../../../apps/christmas-tree/README.md) explains the code, which is written in Rust, and the settings file.

| Key | What It Does |
| --- | --- |
| Enter · 1 to 7 | Show the next colours, or choose them: Dusk, Lavender, Gold, Ice, Rose, Mint or Theme. |
| Z C · Space | Spin the tree, or pause. |
| F X | Loosen or tighten the tree. |
| S · L | Change how much snow falls, or turn the lights on or off. |
| Fn+H | Show every key with its value. Esc closes the list. |

| Choice | Why |
| --- | --- |
| Its colours are its own, not the theme's. Only **Theme** and the text over the scene follow the theme. | The scene is artwork, like a photo. |
| Home shows it only where its program was built. | A build without Rust leaves it out. |

What you choose is kept for the next time, except a pause. When it can't be saved, the notice about the change says `Not Saved`.

## Tested

All five are tested headless, without a screen. The Catalogue's tests are in [its template](../3-system/17-app-templates.md). Christmas Tree was also opened on the device, on Dec 21, 2026.

**Next:** [The Hardware](../5-hardware.md) · **Back:** [The Design of the Apps](README.md)

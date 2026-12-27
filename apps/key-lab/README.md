# Key Lab

Key Lab lights the key that you type and shows its ASCII code, as a number and as eight bits.
[How to Use It](../../docs/1-using-qubix-os/6-apps/25-games.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#key-lab)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app. |
| [history.zig](src/history.zig) | It has the layout of the keys, the bits of a character, and the last eight keys. |
| [screen.zig](src/screen.zig) | It handles the keys, the replay and the drawing. |

## How It Works

1. The kit sends each key press to `handleKey`. The app counts only letters and digits, and ignores repeats and keys with Ctrl or Alt.
2. The character goes to the end of a list of eight places, `History`. When it is full, the oldest one goes.
3. The screen shows the character as a capital, its **ASCII** code, which is the number that stands for it in text, and that number in bits,
   the highest first. `X` is 88, or `01011000`.
   A small letter has another code, 32 higher, but the app is about the key and not about the case, so `x` shows 88 too.

**The Keys:** The layout is four rows of eleven characters in `history.zig`. A `_` is a key without a letter or a digit, and is only an outline.
The highlight colour marks the shown key, and the main colour the earlier ones.

**The Replay:** Space shows the kept keys again, one every 400 ms. The app asks for ticks only during a replay, so it does no work while it
waits for a key. Typing ends the replay.

**The Drawing:** The app draws the keys and the bits pixel by pixel in `render`, and the kit draws only the two bars. Most other apps have a
`view` with the kit's components instead.

It writes no files. In the background it is paused, and it sees only keys that are typed in it.

## No Levels and No Opponent

Key Lab is a tool to try things out, and no game. It has no levels, no points, no end and no computer player, and nothing in it is random. What it shows comes only from the keys that you type and from the fixed layout in `history.zig`.

## Limits

The history has eight keys, as many as fit in the line under the keyboard.

## Run and Test

```sh
./qubix run key-lab     # The emulator.
./qubix test key-lab    # The tests, and a run without a screen.
```

The tests check the layout, the bits, the list, the replay and both themes, and press random keys. The run without a screen reads its keys
from the standard input and draws into a file that `QUBIX_FRAMEBUFFER` names.

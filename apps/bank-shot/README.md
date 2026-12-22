# Bank Shot

In Bank Shot you turn and drive a rover, and bounce its beam off mirrors into two receivers.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#bank-shot)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app. |
| [arena.zig](src/arena.zig) | It has the arena and the rules, without a screen or keys. |
| [screen.zig](src/screen.zig) | It has the keys, the drawing and the travelling beam. |

## How It Works

**The arena** has 15 x 7 cells. It is text at the top of `arena.zig`, so you can change it there:

| Character | What It Is |
| --- | --- |
| `.` | Floor |
| `#` | A Wall |
| `\` `/` | A Mirror |
| `o` | A Receiver |
| `r` | The Start of the Rover |

**The beam** is worked out as a whole when Space is pressed. From the rover it goes from cell to cell. A mirror turns it by a right angle. It ends at the edge, a wall, the rover or a receiver.
The screen then shows it cell by cell, 20 ms for each. The app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time) only during that time. Any key shows the whole beam at once.

**A receiver** counts once, and stays lit until **Enter** resets the arena. The title counts them, such as `Bank Shot 1/2`.

**The rover** drives only onto free floor. Turning or driving removes the beam. Held, the keys for this repeat, but Space, Enter and Esc act once.

The app saves nothing. Behind other apps the system pauses it.

## Limits

A beam has up to 420 cells: each of the 105 cells once in each of the four directions. It cannot go through a cell twice in the same direction, so this is always enough.
A layout of another size stops the build with an error.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=bank-shot cargo run
```

`./qubix test bank-shot` runs the tests, as `zig build test` does in this folder. They check the rules without a screen, play the arena to its end, and press thousands of random keys. Then the real program runs without a
screen, with keys from its standard input.

# Trace

In Trace you draw one line through the three contacts of a circuit board.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#trace)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app. |
| [board.zig](src/board.zig) | It has the board and the rules, without a screen or keys. |
| [screen.zig](src/screen.zig) | It has the keys and the drawing. |

## How It Works

**The board** has 15 x 7 cells. It is text at the top of `board.zig`, so you can change it there: `#` is a chip, `o` a contact, `s` the start and `.` a free cell. The file also has a solution as
a list of moves. Change it with the board, because a test plays it.

**The trace** is the list of its cells in order. A second grid marks the cells that it covers, so one look tells whether a cell is free. A move is refused at the edge, at a chip and at the trace itself. Then the
end of the trace flashes for 150 ms, the only time that the app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time).

**Space** takes the last cell back, and a contact with it. **Enter** starts again. The title counts the contacts, such as `Trace  1/3`. After the third the board takes no more moves, but Space still works.

The app saves nothing. Behind other apps the system pauses it.

## Limits

The trace has up to 105 cells, as many as the board. It never covers a cell twice, so this is always enough. A layout of another size stops the build with an error.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=trace cargo run
```

`./qubix test trace` runs the tests, as `zig build test` does in this folder. They check the rules without a screen, play the solution, and press thousands of random keys. Then the real program runs without a
screen, with keys from its standard input.

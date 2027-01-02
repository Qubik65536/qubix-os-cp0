# Trace

In Trace you draw one line through all contacts of a circuit board.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#trace) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#trace)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app and names its file. |
| [levels.zig](src/levels.zig) | It has the tiers, the codes, the random numbers and the saved file. Bank Shot has the same file. |
| [board.zig](src/board.zig) | It has Classic and the rules, without a screen or keys. |
| [generator.zig](src/generator.zig) | It makes the other boards, and solves them. |
| [menu.zig](src/menu.zig) | It has the menu, the field for a code and the result. Bank Shot has the same file. |
| [guide.zig](src/guide.zig) | It has the guide: cards, and a task after each. Bank Shot has the same file. |
| [screen.zig](src/screen.zig) | It has the keys, the drawing and the texts of the guide. |

## How It Works

**A board** has 15 x 7 cells. Classic is text at the top of `board.zig`, so you can change it there: `#` is a chip, `o` a contact, `s` the start and `.` a free cell. The file also has a solution as
a list of moves. Change it with the board, because a test plays it.

**The trace** is the list of its cells in order. A second grid marks the cells that it covers, so one look tells whether a cell is free. A move is refused at the edge, at a chip and at the trace itself. Then the
end of the trace flashes for 150 ms, the only time that the app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time).

**Space** takes the last cell back, and a contact with it. The title counts the contacts, such as `Trace H-0427 1/5`. After the last one the board takes no more moves, but Space still works. The bar then shows
your steps and **par**, the steps of the shortest trace, as in `Done in 40. Par 31.`

## How the Boards Are Made

Classic is the only board made by hand. [generator.zig](src/generator.zig) makes all others when they are opened, 9,999 for each tier. Trace has no computer player. All that is random is in the making of a board, and nothing is random while you play.

### From a Code to a Board

`make` gets a `Level`, which is a tier and a number. It makes one attempt after the other, until a board is good enough for the tier. `Random.init` in [levels.zig](src/levels.zig) builds the seed of each attempt from the letter of the tier,
the number of the board and the number of the attempt, and takes nothing from the clock. One attempt, `attemptAt`, has these steps:

1. `placeChips` lays chips in groups of up to three, in eight shapes, at random places.
2. `placeContacts` chooses free cells for the start and the contacts. Up to 3 free cells that the start can't reach become chips too. With more of them the attempt fails.
3. `greedy` draws a trace that always goes to the nearest contact. If that works too well for the tier, the attempt fails.
4. **The solver**, `Search`, looks for the shortest trace. Its length is **par**.
5. The board is measured, and compared with the `Recipe` of its tier.

### The Solver

It looks for the shortest trace that touches all contacts and never crosses itself, a chip or the edge. It tries every trace of the least possible length, then those that are a step longer, and so on. This is called iterative deepening. The first
trace that it finds is a shortest one, so par is exact. **Only a board with such a trace is used, so each one can be solved.**

`Field` keeps the search short. It knows the way from each cell to each contact around the chips, and the shortest tour through each set of contacts, as if the trace could cross itself. The real trace is never shorter.
So the solver leaves a cell at once when even this tour would be too long from there.

### What Makes a Board Hard

| What a Board Must Have | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Contacts | 3 | 4 | 5 | 6 |
| Chips, and up to 3 More | 16 | 22 | 27 | 28 |
| Par | 12 to 24 | 20 to 34 | 28 to 46 | 34 to 60 |
| Corners of That Trace | 4 | 7 | 11 | 15 |
| Steps That It Loses by Not Crossing Itself | 0 | 0 | 2 | 3 |
| Steps Lost by Going to the Nearest Contact | It must work. | 2, or it gets stuck. | 6, or it gets stuck. | 12, or it gets stuck. |

In every tier the start and the contacts are at least 3 cells apart, the contacts aren't in one line, and no free cell is closed off. The numbers of a tier aren't sorted: `H-0006` has a par of 41, and `H-0008` one of 30.
These are the averages of all 9999 boards of each tier (Dec 27, 2026):

| Measured | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Par | 18.6 | 26.3 | 33.5 | 38.6 |
| Corners | 6.7 | 10.4 | 14.3 | 17.4 |
| Steps Lost by Not Crossing Itself | 0.2 | 0.7 | 2.9 | 4.6 |
| Boards Where the Nearest Contact Leads Nowhere | 0% | 68% | 97% | 99.9% |
| Attempts for One Board | 1.7 | 3.3 | 22 | 116 |

**An example** is `H-0427`. Its first attempt was good. `s` is the start:

```text
##........s....
...#...#....##.
.o.##..#.......
.....o.#o......
...o..##..###o.
......#######..
.#...#######...
```

The solver needed 194 cells for it. Par is 31, with 15 corners, and 2 of the steps are lost by not crossing itself. Who always goes to the nearest contact gets stuck. This is the solution:
`↓↓→→→→↓↓←↑←←←←←↑↑↑←←↓↓↓←↓←←↑←↑←`

### When the Work Reaches Its Limit

The solver tries at most 1,500 cells in one attempt and 400,000 for one board, in at most 900 attempts. A board that needs more in one attempt is given up, and the next attempt makes another one. The work is counted and not timed, so
a slow device stops at the same place as a fast computer, and a code means the same board on both.

When all of this isn't enough, `fallback` takes one of 16 boards of the tier, which are listed in `good_numbers` and good at the first attempt. The number of the board chooses it. That happens to 8 of the 9999 Expert boards, and to none of the
others. So `X-0831` is the same board as `X-1471`. Whoever changes a recipe must find new good numbers. A test makes them all, and fails if one isn't good.

| Time for One Board on a Mac | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Average | 0.003 ms | 0.02 ms | 0.25 ms | 1.8 ms |
| Slowest of 9999 | 0.04 ms | 0.2 ms | 2.3 ms | 12.5 ms |

This is a release build with safety checks. On the device 60 boards of the tier Expert took 40 ms on average and 0.2 s at most, with the menu and the drawing (Dec 26, 2026). So the slowest of all 9999 should take less than half a second there. That is an estimate.

## Codes, the Menu and the File

A code such as `H-0427` is a tier and a number from 1 to 9999: `E` is Easy, `N` Normal, `H` Hard and `X` Expert. A board comes from its code alone, with random numbers of our own (SplitMix64), as those of a
standard library may change. So it is the same on every computer. **Whoever changes the generator changes what all codes mean.** A test with known codes says so.

**Enter** goes on to the next number of the tier when a board is done, and after 9999 comes 1. Everyone begins a tier with number 1. Classic leads to Easy. **Esc** or **M** opens the menu, which is made from parts of the kit, and closes it again. It opens another board, starts over, takes a code, opens the guide, or leaves the game.

**The guide** opens by itself when the file has no line `guide-seen on`. It plays on a board of its own, so the one behind it stays as it is.

`~/.config/qubix/trace.conf` keeps the board that opens, the fewest steps for it, and for each tier how many are done and where it goes on. It is written only when one of these changes.
A line that nobody understands stays out. When saving fails, the menu and the end of the board say `Not Saved`, and the next key tries again. When the file is there but can't be read, the game starts anew, says `Not Saved` too and leaves the file alone. Behind other apps the system pauses the game.

## Limits

The trace has up to 105 cells, as many as the board. It never covers a cell twice, so this is always enough. A board has up to 6 contacts. If the text of Classic has another size, the build stops with an error.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=trace cargo run
```

`./qubix test trace` runs the tests, as `zig build test` does in this folder. They play Classic, and the solver's moves on 400 boards of each tier with the rules of the game. They check that no shorter trace exists, by trying
them all on small boards. They also check the limits of the work, known codes, saving and broken files, the menu, and thousands of random keys. Then the real program runs without a screen, with keys from its standard input.

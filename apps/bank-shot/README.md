# Bank Shot

In Bank Shot you turn and drive a rover, and bounce its beam off mirrors into all receivers.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#bank-shot) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#bank-shot)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app and names its file. |
| [levels.zig](src/levels.zig) | It has the tiers, the codes, the random numbers and the saved file. Trace has the same file. |
| [arena.zig](src/arena.zig) | It has Classic and the rules, without a screen or keys. |
| [generator.zig](src/generator.zig) | It makes the other arenas, and solves them. |
| [menu.zig](src/menu.zig) | It has the menu, the field for a code and the result. Trace has the same file. |
| [guide.zig](src/guide.zig) | It has the guide: cards, and a task after each. Trace has the same file. |
| [screen.zig](src/screen.zig) | It has the keys, the drawing, the travelling beam and the texts of the guide. |

## How It Works

**An arena** has 15 x 7 cells. Classic is text at the top of `arena.zig`, so you can change it there:

| Character | What It Is |
| --- | --- |
| `.` | Floor |
| `#` | A Wall |
| `\` `/` | A Mirror |
| `o` | A Receiver |
| `r` | The Start of the Rover |

**The beam** is worked out as a whole when Space is pressed. From the rover it goes from cell to cell. A mirror turns it by a right angle. It ends at the edge, a wall, the rover or a receiver.
The screen then shows it cell by cell, 20 ms for each. The app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time) only during that time. Any key shows the whole beam at once.

**A receiver** counts once, and stays lit until the arena starts over. The title counts them, such as `Bank Shot H-0427 1/3`.

**The rover** drives only onto free floor. Turning or driving removes the beam. Held, the keys for this repeat, but the others act once.

**Each turn, each cell driven and each shot is a step.** At the end the bar shows your steps and **par**, the fewest that are possible, as in `Done in 28. Par 22.`

## How the Arenas Are Made

Classic is the only arena made by hand. [generator.zig](src/generator.zig) makes all others when they are opened, 9,999 for each tier. Bank Shot has no computer player. All that is random is in the making of an arena, and nothing is random while you play.

### From a Code to an Arena

`make` gets a `Level`, which is a tier and a number. It makes one attempt after the other, until an arena is good enough for the tier. `Random.init` in [levels.zig](src/levels.zig) builds the seed of each attempt from the letter of the tier,
the number of the arena and the number of the attempt, and takes nothing from the clock. One attempt, `attemptAt`, has these steps:

1. `placeReceivers` chooses cells for the receivers, at least 4 steps apart. For each of them `layBeam` lays the way of a beam backwards, with a mirror at each corner. So a beam can come to every receiver.
2. The other sides of the receivers get walls. On Easy and Normal each side stays open in one of three cases.
3. `scatter` adds two mirrors and some walls at random places, but never on the way of a beam that was laid.
4. The rover gets a random place and direction. It must reach at least 45 cells, and its start may not hit a receiver without a mirror. Each receiver must be hit from somewhere in reach.
5. **The solver**, `Search`, looks for the shortest solution. The number of its steps is **par**.
6. The arena is measured, and compared with the `Recipe` of its tier. If it is good enough, mirrors that the solution doesn't touch and floor that nothing reaches become walls.

| What the Generator Lays | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Mirrors for Each Beam | 1 | 1 or 2 | 2 or 3 | 2 to 4 |
| Cells from a Receiver to the First Mirror, at Most | 3 | 2 | 1 | 1 |
| Walls Anywhere | 7 | 8 | 10 | 10 |

### The Solver

It looks through the states of the game: the place of the rover, its direction and the receivers that are lit. There are at most 105 x 4 x 16 = 6,720. It goes by the number of steps, which is called breadth-first search, so the first solution is a
shortest one, and par is exact. **Only an arena with a solution is used, so each one can be solved.** The walls of the last step don't change that. They stand where neither the rover nor a beam of the solution goes, so they only take other shots away.

### What Makes an Arena Hard

| What an Arena Must Have | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Receivers | 2 | 3 | 3 | 4 |
| Par | 6 to 14 | 14 to 26 | 22 to 40 | 30 to 60 |
| Mirrors That the Beams of the Solution Touch | 2 | 5 | 7 | 10 |
| Receivers That No Place Can Hit Without a Mirror | 0 | 1 | 3 | 4 |

In every tier each beam of the solution touches a mirror. A mirror counts once for each beam that touches it. The numbers of a tier aren't sorted: `H-0006` has a par of 39, and `H-0007` one of 24.
These are the averages of all 9999 arenas of each tier (Dec 27, 2026):

| Measured | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Par | 10.4 | 19.6 | 26.9 | 34.9 |
| Mirrors That the Beams Touch | 2.1 | 5.2 | 7.4 | 10.9 |
| Receivers That Need a Mirror from Everywhere | 0.4 | 1.4 | 3 | 4 |
| Attempts for One Arena | 5.3 | 27 | 29 | 230 |

**An example** is `H-0427`. Its attempt number 112 was good. `r` is the start of the rover, which faces right:

```text
/...\.....#....
o#../......##.#
###............
.#o#.../...#...
..\..../#....r.
..#.....##.#...
....##.###\o#..
```

Par is 22: three shots, six turns and thirteen cells driven. The beams touch seven mirrors, and no place hits a receiver without one. The solver looked at 22,604 states in all attempts together.

### When the Work Reaches Its Limit

The solver looks at no more than 100,000 states for one arena, in at most 1,200 attempts. The work is counted and not timed, so a slow device stops at the same place as a fast computer, and a code means the same arena on both.

When that isn't enough, `fallback` takes one of 16 arenas of the tier, which are listed in `good_numbers` and good at the first attempt. The number of the arena chooses it, so two codes can have the same one. That
happens to 71 of the 9999 Expert arenas, to 2 of Normal, and to none of the others. Whoever changes a recipe must find new good numbers. A test makes them all, and fails if one isn't good.

| Time for One Arena on a Mac | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Average | 0.13 ms | 0.75 ms | 0.5 ms | 1.9 ms |
| Slowest of 9999 | 1.1 ms | 6.6 ms | 4.1 ms | 9.9 ms |

This is a release build with safety checks. On the device 60 arenas of the tier Expert took 46 ms on average and 0.17 s at most, with the menu and the drawing (Dec 26, 2026). So the slowest of all 9999 should take less than half a second there. That is an estimate.

## Codes, the Menu and the File

A code such as `H-0427` is a tier and a number from 1 to 9999: `E` is Easy, `N` Normal, `H` Hard and `X` Expert. An arena comes from its code alone, with random numbers of our own (SplitMix64), as those of a
standard library may change. So it is the same on every computer. **Whoever changes the generator changes what all codes mean.** A test with known codes says so.

**Enter** goes on to the next number of the tier when an arena is done, and after 9999 comes 1. Everyone begins a tier with number 1. Classic leads to Easy. **Esc** or **M** opens the menu, which is made from parts of the kit, and closes it again. It opens another board, starts over, takes a code, opens the guide, or leaves the game.

**The guide** opens by itself when the file has no line `guide-seen on`. It plays on a arena of its own, so the one behind it stays as it is.

`~/.config/qubix/bank-shot.conf` keeps the arena that opens, the fewest steps for it, and for each tier how many are done and where it goes on. It is written only when one of these changes.
A line that nobody understands stays out. When saving fails, the menu and the end of the board say `Not Saved`, and the next key tries again. When the file is there but can't be read, the game starts anew, says `Not Saved` too and leaves the file alone. Behind other apps the system pauses the game.

## Limits

A beam has up to 420 cells: each of the 105 cells once in each of the four directions. It cannot go through a cell twice in the same direction, so this is always enough.
An arena has up to 4 receivers. If the text of Classic has another size, the build stops with an error. The steps stop at 999.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=bank-shot cargo run
```

`./qubix test bank-shot` runs the tests, as `zig build test` does in this folder. They play Classic, and the solver's keys on 400 arenas of each tier with the rules of the game. A second search with nothing but these rules checks par, and the
solver's beam is compared with the real one from every cell. The tests also check the limits of the work, known codes, saving and broken files, the menu, and thousands of random keys. Then the real program runs without a
screen, with keys from its standard input.

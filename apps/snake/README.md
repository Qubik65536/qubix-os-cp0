# Snake

In Snake you steer a snake to its food. It grows with each meal, and must hit neither a wall nor itself. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#snake) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#snake)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the texts and the sounds. |
| [field.rs](src/field.rs) | It has the tiles and the walls, and knows which tile is beside which. |
| [rules.rs](src/rules.rs) | It has the snake, its turns, the food and the points, one step at a time. |
| [choices.rs](src/choices.rs) | It has the speed, the edge and the field that the player chooses, and names each best score. |
| [play.rs](src/play.rs) | It has the time: when the next step comes, and what moves between two steps. |
| [scene.rs](src/scene.rs) | It draws the field and the snake. |
| [sprites.rs](src/sprites.rs) | It has the drawings of the head, the food and the star, as text. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade), with the parts that the games in Rust share. |

## How It Works

**A step** moves the snake by one tile. The rules know no time and no screen. Turns wait in a short queue of two, and each step takes one. A turn straight back doesn't get
into the queue. The tail leaves its tile in the same step in which the head comes, so the snake may follow its own tail.

**Between two steps** the picture slides. The snake is a line through the middles of its tiles, and each pixel near the line gets its colour from two numbers: how far it is
from the line, and how far behind the head. From them come the pattern, the thin tail, and the meal that moves down the snake. So the pattern moves along with the snake, and
nothing jumps in a turn.

**Before a crash** the snake stops for 80 ms, and a turn still saves it.

**The guide** is `LESSONS` in [lib.rs](src/lib.rs), and runs in a game of its own, which saves nothing. The guide and the menu of the pause come from [arcade](../arcade). When the guide was there, the file has the line `guide-seen on`.

**Ticks** come every 33 ms while the snake moves and until the end has come to rest. The menu, a pause, the keys and the result ask for none.

## How a Game Is Made

Snake has no computer player. Its three fields are made by hand. Only the places of the food and the stars, and the look of the food, are random.

### The Fields

A field has 26 x 11 tiles of 12 pixels. Pillars and Rooms are text at the top of [field.rs](src/field.rs), so you can change them there: `#` is a wall and `.` a free tile.

| Field | What Stands in It | Free Tiles |
| --- | --- | --- |
| Open | Nothing | 286 |
| Pillars | Six Blocks of 2 x 2 Tiles | 262 |
| Rooms | Two Walls, Each with a Door of Five Tiles | 274 |

A test checks that every free tile can be reached, and that two ways or more lead from it. So food never lies in a dead end of the walls. The other choice, Edge, decides what `Field::beside` finds behind the last tile: nothing, or the tile on the
other side.

### The Food and the Stars

`Game::free_cell` in [rules.rs](src/rules.rs) counts the tiles without a wall, the snake, food or a star, and chooses one of them. Each has the same chance, also one just in front of the snake. It doesn't look for a way there, so
a long snake may have to make room first.

- **Food** comes back as soon as it is eaten. It gives 10 points and makes the snake one tile longer. The snake starts with four tiles.
- **A star**, called `Bonus` in the code, comes with every fifth meal, unless one is still there. It stays for 45 steps, and gives 15 points and one more for each step that is left: 60 at first, and 16 at last. From one corner of the open field to
  the other it takes 35 steps.
- **The last tile:** When a star has the only free tile, the next food waits until the star is gone.

### The Speed

`Speed::step_ms` in [choices.rs](src/choices.rs) gives the time of a step. It gets shorter with each meal, by 4 percent of what is left to the limit. So the first meals change the most:

| Speed | At First | After 10 Meals | After 25 | After 50 | After 100 | Limit |
| --- | --- | --- | --- | --- | --- | --- |
| Slow | 230 ms | 200 ms | 172 ms | 152 ms | 142 ms | 140 ms |
| Normal | 170 ms | 147 ms | 125 ms | 109 ms | 101 ms | 100 ms |
| Fast | 125 ms | 108 ms | 93 ms | 81 ms | 76 ms | 75 ms |

The speed doesn't change the points. Who holds the direction in which the snake goes for 260 ms halves the time of a step, down to 55 ms.

### Rounds Without an End

A round ends when the snake fills the field. On the open one that takes 282 meals. After 1.5 s `Game::next_round` begins the next one on the same field, with a short snake at the start. The points and the number of meals go on, and
so does the speed. A new round has no other rules, so from the limit of the speed on nothing gets harder. Only a wall or the snake itself ends a game.

### Chance

The random numbers are those of [Arcade](../arcade/README.md). They begin from the clock when the app starts, so nobody can choose a game or play it again, and there is no code for one. The crumbs that fly at a meal have
numbers of their own, so what is only for show never moves the food.

Each new game takes a seed from this sequence and has a sequence of its own, so it doesn't repeat the food of an earlier one.

## Files and Settings

`~/.config/qubix/snake.conf` is written after each change, through a temporary file. `QUBIX_HOME` gives another home folder.

```text
# What Snake keeps.
best-normal-walls-open 240
edge walls
field open
sound on
speed normal
```

- **`speed`** is `slow`, `normal` or `fast`.
- **`edge`** is `walls` or `wrap`.
- **`field`** is `open`, `pillars` or `rooms`.
- **`best-`** with these three words is the best score of that mode. There can be 18 of them.

A value that the game does not understand counts as missing. If the file cannot be read or written, the game says `Not Saved`. A file that cannot be read stays as it is.

## Run and Test

```sh
zig build                             # In the repository. It needs Rust for this app.
cd emulator
QUBIX_OPEN=snake cargo run
```

`./qubix test snake` runs the tests, as `zig build test` does in this folder. They play thousands of random steps with a seed and check the rules after each one, fill the whole
field, press random keys, and draw every state in both themes. Then the real program runs without a screen, with keys from its standard input.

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

**The field** has 26 x 11 tiles of 12 pixels. The layouts Pillars and Rooms are text at the top of `field.rs`, so you can change them there: `#` is a wall and `.` a free tile. A
test checks that every free tile can be reached and left again.

**A step** moves the snake by one tile. The rules know no time and no screen. Turns wait in a short queue of two, and each step takes one. A turn straight back doesn't get
into the queue. The tail leaves its tile in the same step in which the head comes, so the snake may follow its own tail.

**Between two steps** the picture slides. The snake is a line through the middles of its tiles, and each pixel near the line gets its colour from two numbers: how far it is
from the line, and how far behind the head. From them come the pattern, the thin tail, and the meal that moves down the snake. So the pattern moves along with the snake, and
nothing jumps in a turn.

**A round** ends when the snake fills the field. After 1.5 s the next one begins with a short snake at the start. The points, the number of meals and so the speed go on.

**The time of a step** gets shorter with each food, by 4 percent of what is left to the limit.

| Speed | First Step | Limit |
| --- | --- | --- |
| Slow | 230 ms | 140 ms |
| Normal | 170 ms | 100 ms |
| Fast | 125 ms | 75 ms |

Holding the direction in which the snake goes halves that time, down to 55 ms. Before a crash the snake stops for 80 ms, and a turn still saves it.

**Ticks** come every 33 ms while the snake moves and until the end has come to rest. The menu, a pause, the keys and the result ask for none.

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

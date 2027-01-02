# Brickfall

In Brickfall pieces fall into a well. A line without a gap goes away and makes room. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/27-arcade-games.md#brickfall) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#brickfall)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds. |
| [piece.rs](src/piece.rs) | It has the seven pieces, how they turn, and the bag that gives them. |
| [rules.rs](src/rules.rs) | It has the well: how a piece falls, moves, waits and locks, and the points. |
| [scene.rs](src/scene.rs) | It draws the well, the pieces and what is beside them. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

**The bag** holds each of the seven pieces once. When it is empty, all seven come back in a new order. So at most twelve others come between two pieces of one kind.

**A turn** first tries the same place, and then four places beside it. So a piece at a wall or in a narrow gap still turns.

**A held key** moves the piece again after 176 ms, and then each 40 ms. The keyboard of the device doesn't repeat keys, so the game does that itself. This time also counts while lines go, so a key that was held for long enough moves the next piece at once.

**On the ground** a piece waits 500 ms before it locks. Each move and each turn starts this time again, up to 15 times, and so does each row that it falls lower than before. A turn that lifts it gives it no more. After Level 20 the wait gets shorter, down to 280 ms.

**Hold** exchanges the piece for the one that you kept. It works once until a piece locks. The kept piece is only an outline as long as you can't take it.

**Keys pressed while lines go** wait for the next piece, up to four of them. They follow the same rules as later ones, so Hold works once here too. A pause forgets them.

| What You Do | Points |
| --- | --- |
| One, Two, Three or Four Lines at Once | 100, 300, 500 or 800, times the Level |
| A Line with Each of Several Pieces in a Row | 50 more for Each Piece Before, times the Level |
| Hold X | 1 for Each Row That Is New for the Piece |
| Drop with F, W or Space | 2 for Each Row |

**The speed** begins with 800 ms for a row. Each level takes 16% off, down to 20 ms. A level has ten lines, and there is no last one.

**The patterns.** Each kind of piece has its own pattern on its cells, so nobody has to know them by colour.

## Files and Settings

`~/.config/qubix/brickfall.conf` keeps `level`, `sound`, `guide-seen`, and the best score for each first level: `best-1`, `best-5` and `best-10`.

## Run and Test

`./qubix run brickfall` starts it, and `./qubix test brickfall` runs its tests. They check the bag, every turn at the walls, the waits, Hold and all points. Then random keys go through every page, and each picture is drawn in both themes.

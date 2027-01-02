# Starwave

In Starwave a formation of ships comes down, and you stop it with one ship. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/27-arcade-games.md#starwave) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#starwave)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds. |
| [rules.rs](src/rules.rs) | It has the formation, the dives, the shots, the gifts and the waves. |
| [shield.rs](src/shield.rs) | It has the shields, one bit for each pixel. |
| [scene.rs](src/scene.rs) | It draws the battle and the panel. |
| [art.rs](src/art.rs) | It has the drawings of the ships and the gifts, as text. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

**The formation** has 4 rows of 8 ships. It marches to an edge, comes 5 pixels lower and turns around. The fewer ships are left, the faster it marches. When one of them is at the ground, the game is over.

**A dive** is a curve that takes 3.4 s down through the field. The ship that dives has an arrow over it, drops up to two shots on its way down, and three from the fifth wave on. Then it comes back from the top to its place. It gives three times the points.

**The shields** stop every shot, also yours. Each hit takes up to 14 pixels. A new wave brings whole ones.

**Your ship** can be hit only in the 6 by 6 pixels in its middle, and it is safe for 2.2 s after it comes back. Shots reach their targets a pixel further than they look.

| What You Hit | Points |
| --- | --- |
| A Ship of the First, Second or Another Row | 30, 20 or 10, and 2 more for Each Wave after the First, up to 40 |
| A Ship That Dives | Three Times as Much |
| The Saucer | 100 to 300 |
| The Last Ship of a Wave | 100 times the Wave, up to 2,000 |

**The gifts** come from each saucer, and from some of the ships that dive. Two lines are Twin Shots, an arrow with two heads is Quick Shots, and a ship is an extra ship. The first two last for 12 s. Every 4,000 points give an extra ship too, up to five. With five of them the gift gives 500 points instead.

**The waves** have no end. The formation starts lower up to the fifth wave. From the third wave on the first row takes two hits, and from the eighth the second one too. Shots and dives come more often, by less and less, so that no wave is impossible.

## Files and Settings

`~/.config/qubix/starwave.conf` keeps `auto-fire`, `sound`, `guide-seen`, and the best scores: `best` for the fire key and `best-auto` for a ship that fires by itself.

## Run and Test

`./qubix run starwave` starts it, and `./qubix test starwave` runs its tests. They check the shields, the march, the dives, the hits and the waves. A simple player runs whole games. Then random keys go through every page, and each picture is drawn in both themes.

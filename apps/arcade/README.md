# Arcade

This crate has what the games in Rust share. It is no app: Firework, Snake, Tank Battle and Road Fighter are built with it.
[Making Apps in Rust](../../docs/2-making-apps/12-cpp-rust-and-ocaml.md) · [The Games](../../docs/3-changing-qubix-os/4-apps/23-games.md)

## Parts

| File | What It Does |
| --- | --- |
| [picture.rs](src/picture.rs) | It has a picture of the size of the screen, and sprites written as text. |
| [held.rs](src/held.rs) | It knows which direction keys are down. |
| [sound.rs](src/sound.rs) | It makes short sounds and hands them to the player of the system. |
| [store.rs](src/store.rs) | It keeps choices and best scores in a small file. |
| [replace.rs](src/replace.rs) | It writes a file in one step, and keeps a private one private. Christmas Tree uses this file too. |
| [season.rs](src/season.rs) | It knows the day for a greeting, from the device or from `QUBIX_SEASONAL_DATE`. Christmas Tree uses this file too. |
| [random.rs](src/random.rs) | It makes random numbers that are the same everywhere for the same seed. |
| [place.rs](src/place.rs) | It knows where files go, and whether the hardware may be used. |
| [build.zig](build.zig) | It builds a game: the `build.zig` of each one calls `addGame`. |

## How It Works

**One workspace.** `Cargo.toml` here names all four games. So Cargo compiles the shared code once, and everything it builds is in the folder `target` here.

**Sound.** The [kit](../../docs/glossary.md#making-apps) gives sound only to apps in Zig, so this crate starts a player itself: `pacat` or else `aplay` on Linux, and `play` on macOS.
What the player has can't be changed any more, so it gets the sound in pieces of 10 ms and is never more than about 20 ms ahead. A new sound is in the next piece. When six sounds play already, it takes the place of the one that is nearest to its end.
The player starts with the first sound or key, as a game calls `Sound::wake` with each key, and ends after 20 s of silence. `QUBIX_AUDIO_OUT=none` turns it off. A game calls `Sound::stop` before it quits. That ends the player at once, also one that hangs, and then the thread that writes to it. When the device ends the game, the kit [drops it](../../docs/2-making-apps/12-cpp-rust-and-ocaml.md#rust), and the same happens.

**Files.** A game keeps a file such as `~/.config/qubix/snake.conf`, with a key and a value on each line. It is written under a temporary name and then renamed. A file that is there but can't be read is never replaced: `Store::save` returns false, and the game says `Not Saved`. A game tries a failed save again with the next score, and before it quits.

## Test

`zig build test` in this folder runs the tests of the shared parts. `./qubix test snake` runs those of a game.

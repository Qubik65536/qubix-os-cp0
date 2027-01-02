# Arcade

This crate has what the games in Rust share. It is no app: Firework, Snake, Tank Battle, Road Fighter, Starwave, Brickfall, Apex, Gridlock and Overclock are built with it.
[Making Apps in Rust](../../docs/2-making-apps/12-cpp-rust-and-ocaml.md) · [The Games](../../docs/3-changing-qubix-os/4-apps/23-games.md)

## Parts

| File | What It Does |
| --- | --- |
| [picture.rs](src/picture.rs) | It has a picture of the size of the screen, and sprites written as text. |
| [held.rs](src/held.rs) | It knows which direction keys are down. |
| [pad.rs](src/pad.rs) | It knows which keys of a game are down and which were pressed, and repeats a held one. |
| [shell.rs](src/shell.rs) | It has the pages around a game: the menu, the keys and the result. |
| [pause.rs](src/pause.rs) | It has the menu of a pause. Snake and Road Fighter use it too. |
| [guide.rs](src/guide.rs) | It has the guide: cards, and a task after each that the player tries. All games in Rust but Firework use it. |
| [ui.rs](src/ui.rs) | It draws the key badges, gauges, hatching and cards that the games share. |
| [bounded.rs](src/bounded.rs) | It has lists and rings of a fixed size, which take no memory while a game runs. |
| [testing.rs](src/testing.rs) | It has the test that every game with these pages has to pass. |
| [sound.rs](src/sound.rs) | It makes short sounds and hands them to the player of the system. |
| [store.rs](src/store.rs) | It keeps choices and best scores in a small file. |
| [replace.rs](src/replace.rs) | It reads a small file, and writes it in one step. A private one stays private. Christmas Tree uses this file too. |
| [season.rs](src/season.rs) | It knows the day for a greeting, from the device or from `QUBIX_SEASONAL_DATE`. Christmas Tree uses this file too. |
| [random.rs](src/random.rs) | It makes random numbers that are the same everywhere for the same seed. |
| [place.rs](src/place.rs) | It knows where files go, and whether the hardware may be used. |
| [build.zig](build.zig) | It builds a game: the `build.zig` of each one calls `addGame`. |

## How It Works

**One workspace.** `Cargo.toml` here names all nine. So Cargo compiles the shared code once, and everything it builds is in the folder `target` here.

**The pages.** Starwave, Brickfall, Apex, Gridlock and Overclock implement `Game` and are run by `Shell`. So the same keys start, pause, restart and leave each of them. The shell calls `Game::step` each 16 ms of time that has passed, and draws each 32 ms. That is always two steps, so everything moves evenly.
After a long gap it goes on without making up for the time. At each pause, each end and each change of the app it forgets all keys that were down, and `Game::let_go` forgets what they asked for and hasn't happened yet. A message such as `Ready` takes the place of the key hints for a moment, so it covers nothing of the game. `Game::message` puts one of the game there, after those of the shell. `put_score` shortens a score that has no room, such as `4.294B`, and never rounds it up.
`Game::ENDS` has every sentence for the end of a game, and the shared test checks that each fits the card. The older games have pages of their own, with the same keys.

**The pause.** Esc and P open `PauseMenu`, and close it again. Its `press` returns a `Wish` for the game to carry out: to go on, to start over, to open the guide or to leave.

**The guide.** `Game::LESSONS` has the cards of a game. Each `Lesson` has lines of text, and may have a task. `Game::begin_lesson` prepares a practice game for it, and `Game::has_learned` says when the task is done. The shell runs it in a game of its own, which saves no score. It opens by itself once, and then the file of the game has `guide-seen on`. `testing::check_guide` goes through all cards without a key and with random ones, and checks that each line fits.

**Sound.** The [kit](../../docs/glossary.md#making-apps) gives sound only to apps in Zig, so this crate starts a player itself: `pacat` or else `aplay` on Linux, and `play` on macOS.
What the player has can't be changed any more, so it gets the sound in pieces of 10 ms and is never more than about 20 ms ahead. A new sound is in the next piece. When six sounds play already, it takes the place of the one that is nearest to its end. A game never waits for the thread that makes the sounds: at most seven requests wait for it, only one of them to wake the player, and more are left out.
The player starts with the first sound or key, as a game calls `Sound::wake` with each key, and ends after 20 s of silence. `QUBIX_AUDIO_OUT=none` turns it off. A game calls `Sound::stop` before it quits. That ends the player at once, also one that hangs, and then the thread that writes to it. When the device ends the game, the kit [drops it](../../docs/2-making-apps/12-cpp-rust-and-ocaml.md#rust), and the same happens.

**Files.** A game keeps a file such as `~/.config/qubix/snake.conf`, with a key and a value on each line. It is written under a temporary name and then renamed. A file that is there but can't be read, or that has more than 64 KiB, is never replaced: `Store::save` returns false, and the game says `Not Saved`. A game tries a failed save again with the next score, and before it quits.

## Test

`zig build test` in this folder runs the tests of the shared parts. `./qubix test snake` runs those of a game.

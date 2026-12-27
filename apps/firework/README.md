# Firework

Firework shows fireworks over a city by the water. A show runs by itself, and you launch rockets of your own. It is written in Rust, and draws every pixel itself.
[How to Use It](../../docs/1-using-qubix-os/6-apps/25-games.md#firework) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#firework)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the texts and the keys card. |
| [show.rs](src/show.rs) | It has the rockets, the rhythm of the automatic show, and the finales. It knows no screen. |
| [patterns.rs](src/patterns.rs) | It has the ten patterns, and the year that is written in the sky. |
| [particles.rs](src/particles.rs) | It moves the stars and sparks, and has the pool that holds them. |
| [paint.rs](src/paint.rs) | It draws the show and the boat, in the right order. |
| [light.rs](src/light.rs) | It has the picture: trails, glow, stars and the reflection in the water. |
| [scene.rs](src/scene.rs) | It has the sky, the hills, the city and the water. |
| [palette.rs](src/palette.rs) | It has the colours. |
| [midnight.rs](src/midnight.rs) | It knows which year the greeting names, and counts the last seconds of the old one. |
| [sounds.rs](src/sounds.rs) | It has the sounds. |
| [settings.rs](src/settings.rs) | It keeps your choices. |

The picture size, the random numbers, the player of the sounds and the file come from [Arcade](../arcade/README.md).

## How It Works

The app asks for a [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) every 33 ms, and every 100 ms while the sky is empty. In a pause, with the keys card open, or behind another app it asks for none. Everything moves in steps of
1/60 s. A tick makes as many steps as time has passed, and at most six, so nothing jumps after a delay.

### Particles

A star has a place, a speed, a life and a colour. In each step the air slows it down and gravity pulls it. A pattern only chooses the directions, the speeds and what happens at the end of a life: a star can split into four, break into sparks, or
burst into a whole new ball. A star that falls into the water goes out.

The pool holds up to 2,400 particles. Its memory is taken once, at the start. When it is full, new particles are left out.

### Light

A frame is drawn in this order:

1. The trails of the frame before fade. After half a second about half of their light is left. Each star then draws its new piece of the trail.
2. Each star adds to a coarse glow, one value for 8 by 8 pixels. It is spread twice and blended between.
3. The trails and the glow are added to the picture of the city, up to white. Houses take less of the glow than the sky.
4. The stars are added.
5. The water repeats every third row above it, moved by waves.
6. Dots in a fixed order hide the steps between the few shades that the screen has.

The city is drawn once for each palette, and after that only copied.

### Colours

A palette has six colours for shells, and a shell takes two of them. In the palette Qubix about two of three automatic shells take the colours of Qubix OS instead: one of them, both, or light stars of one with trails of the other. Both are fixed at the top
of `palette.rs`. The stars of slate blue are a lighter step of its hue, and their trails are the blue itself.

### The Show

| Part | What Happens |
| --- | --- |
| Figures | One rocket, a pair, an answer of two, a fan of five or a row of five rises, and then a rest follows. |
| Pace | A rest is 3.4 s long when the show is calm, and 0.75 s when it is wild. A larger figure has a longer rest. |
| Finale | It comes every 60 to 85 s, and has 31 rockets in about nine seconds. |
| Grand Finale | It comes at midnight on New Year, even with the automatic show off. It has 66 rockets, and the new year stands in the sky at its beginning and its end. |

### The Year and Midnight

The greeting names the coming year in December, and the current year in any other month. When the device says a year before 2026, it doesn't know the date, and the greeting has no year.
`QUBIX_SEASONAL_DATE=2026-12-31` gives another date, and the time stays that of the device. A date that no calendar has counts as none, and the log says so.

The state of the device has no seconds. So in the last minute of the year the app asks the clock of the device too, and counts only when both agree on the minute. The rockets rise in the last second, and burst at midnight. If the app was
paused or behind another one then, the grand finale comes when it is back.

## How Fast It Is

These times are from Dec 26, 2026, in release mode on a laptop. On the device the show takes about 30% of one of the four processor cores. A tick has 33 ms.

| Sky | Particles | Two Steps | One Drawing | Slowest of 100 Drawings |
| --- | --- | --- | --- | --- |
| Usual | 307 | 0.001 ms | 0.10 ms | 0.14 ms |
| Full | 2,192 | 0.008 ms | 0.16 ms | 0.19 ms |

The time until the kit has the picture on the screen is not in it. Measure again with `cargo test --release -- --ignored --nocapture measure`.

## Files and Settings

`~/.config/qubix/firework.conf` is written after each change, through a temporary file.

```text
automatic on
palette qubix
show gentle
sound off
```

- **`palette`** is `qubix`, `festival`, `dusk`, `gold`, `ice`, `rose`, `mint` or `theme`.
- **`show`** is `calm`, `gentle`, `lively`, `festive` or `wild`.

A pause and the place of the boat are not saved. A line that the app does not understand is skipped. If the file cannot be read or written, the notice about the change says `Not Saved`. A file that cannot be read stays as it is.

## Run and Test

```sh
zig build                             # In the repository. It needs Rust for this app.
cd emulator
QUBIX_OPEN=firework cargo run
```

`./qubix test firework` runs the tests, as `zig build test` does in this folder. They play every pattern to its end, watch the show for hours of its own time, fill the pool, press thousands of random keys, and draw every palette. Then the real
program runs without a screen, with its settings in a temporary folder.

To see the grand finale at any time, run the program without a screen as the tests do, and send it `date 2026-12-31`. After its next frame send `date 2027-01-01`.

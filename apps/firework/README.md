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
3. The trails and the glow are added to the picture of the city. Houses take less of the glow than the sky.
4. The stars are added. Where the light gets too bright for the screen, all three channels are lowered together (`within`). Cut off one by one, orange would turn yellow, and slate blue white.
5. The water repeats every third row above it, moved by waves.
6. Dots in a fixed order hide the steps between the few shades that the screen has.

The city is drawn once for each palette, and after that only copied.

### Colours

Each palette is named after the two colours that you see most, the first one first:

| Palette | The First Colour | The Second Colour | Name up to 0.1.1 |
| --- | --- | --- | --- |
| Slate-Orange | `#56728B` | `#FF7E30` | Qubix |
| Red-Gold | `#FF4848` | `#FFC040` | Festival |
| Orange-Blue | `#FF7E30` | `#7EA8CC` | Dusk |
| Gold-White | `#FFC050` | `#FFF4D8` | Gold |
| Blue-White | `#60B0FF` | `#FFFFFF` | Ice |
| Pink-White | `#FF5888` | `#FFD8E8` | Rose |
| Mint-White | `#50F0A0` | `#F0FFE8` | Mint |

The last one, Theme, takes its colours from the theme. [Christmas Tree](../christmas-tree/README.md#colours) names its palettes in the same way.

A palette has six colours for shells. `Show::colours` takes two different ones, each with the same chance. Some patterns also have gold or white stars. In two palettes most shells prefer the colours of the name (`Preferred`), as the other colours are far from them.

**In the palette Red-Gold** 75 of 100 shells are red, and one in three of these turns gold or has gold in it. The others take two of the six colours. Red has more shells than gold, as many patterns have gold stars in any case. A test draws four minutes of two shows and counts the lit pixels of the sky: more than 60 of 100 must be red or gold, with more red
than gold. With the same chance for all six colours it was about 40, and mostly gold.

**In the palette Slate-Orange** 75 of 100 shells take the colours of Qubix OS instead (`PREFERRED_SHELLS`), also those from the boat and those of a finale. `Show::qubix_colours` chooses one of six ways, each with the same chance. So each has 12 or 13 of 100 shells:

| First Colour | Second Colour | Trails |
| --- | --- | --- |
| Slate Blue | Slate Blue | Slate Blue |
| Orange | Orange | Orange |
| Slate Blue | Orange | As Each Star |
| Orange | Slate Blue | As Each Star |
| Slate Blue | Slate Blue | Orange |
| Orange | Orange | Slate Blue |

In such a shell the second colour takes the place of gold and white. The first moment of a star and the short sparks, which are white in other shells, are a lighter step of its colour (`heat_of`), and its rocket rises in its first colour. The colours are fixed at the top of `palette.rs`. The stars of slate blue are a brighter step of its hue, and
their trails are the blue itself. All rockets of one figure share one choice, so the colours come in groups. A test watches ten minutes of six shows, and in each at least 60 of 100 shells must have the two colours. Another one draws eight minutes of the show and counts the lit pixels of the sky: more than half must be orange or slate blue, at least 10 of 100 of another colour, and fewer than 20 without any.

### The Year and Midnight

The greeting names the coming year in December, and the current year in any other month. When the device says a year before 2026, it doesn't know the date, and the greeting has no year.
`QUBIX_SEASONAL_DATE=2026-12-31` gives another date, and the time stays that of the device. A date that no calendar has counts as none, and the log says so.

The state of the device has no seconds. So in the last minute of the year the app asks the clock of the device too, and counts only when both agree on the minute. The rockets rise in the last second, and the year bursts 1.1 s later, just after midnight. If the app was
paused or behind another one then, the grand finale comes when it is back. An app that is started after midnight has none.

## How the Show Is Made

Firework has no levels and no opponent. The show is never the same twice: its random numbers begin from the clock, and [show.rs](src/show.rs) chooses each figure at random when the one before has had its time. Only the city, its lights and the stars of the night are the same each
time, as `scene.rs` always begins with the same seed.

### Figures

`Show::direct` chooses the next figure by these weights, and `Show::figure` lines up its rockets. The screen is 320 pixels wide, and a beat depends on the pace:

| Figure | Of 100 | Rockets | Where and When | Beats Until the Next |
| --- | --- | --- | --- | --- |
| One | 46 | 1 | It rises between 50 and 270. | 1 |
| Pair | 18 | 2 of a Kind | They rise at once, 52 to 100 pixels left and right of the middle. | 1.5 |
| Answer | 18 | 2 Kinds | The second one rises 0.45 s later, 60 pixels to the right, and bursts higher. Its two colours are swapped. | 1.5 |
| Row | 10 | 5 of a Kind | They rise every 60 pixels, 0.22 s apart, from the left or from the right. | 2 |
| Fan | 8 | 5 | They rise from one place and spread like a hand. | 2 |

In 15 of 100 cases one more beat follows, so that the sky is dark now and then. The beats count from the first rocket of a figure.

**The pattern** is one of the ten, each with the same chance. When it is the one from before, the next one in the list takes its place, so two choices in a row differ. This holds for rockets from the boat too, when you don't choose a pattern. Only a fan always has crossettes and rings, because five
large bursts would be one. Most bursts have a random **height**, from line 52 to line 84 of the screen. The greeting is above.

### Patterns

`patterns::burst` in [patterns.rs](src/patterns.rs) makes the stars of a shell. Its size varies from 0.9 to 1.12 of the usual one.

| Pattern | Stars | Form |
| --- | --- | --- |
| Peony | 120 and 26 | A Ball with a Core, Which Changes Its Colour |
| Chrysanthemum | 84 | A Wider Ball with Long Trails |
| Willow | 62 | A Ball That Hangs for 3 to 4.2 s and Falls |
| Ring | 56 and 44 | A Tilted Circle with a Ball Inside |
| Palm | 45 | Nine Leaves of Five Stars |
| Crossette | 13 | Eight Stars Outside and Five Inside, Each of Which Splits into Four |
| Crackle | 96 | A Ball, Each Star of Which Breaks into Four Sparks |
| Strobe | 104 and 40 | A Ball That Flashes, with a Short Ball Inside |
| Heart | 60 | A Heart |
| Two Stages | 84, and 76 Later | A Ball, and after 0.7 s a Second One from Its Middle |

`ball` spreads the stars evenly over a ball with the golden angle, and turns each ball at random. The year of the grand finale is made of the dots of its digits.

### Density

The pace changes only the length of a beat, and not the figures or the finales. The last column was measured over 20 hours of the show at each pace, with its finales (Dec 27, 2026):

| Pace | A Beat | Rockets a Minute |
| --- | --- | --- |
| Calm | 3.4 s | 42 |
| Gentle, at First | 2.3 s | 52 |
| Lively | 1.6 s | 65 |
| Festive | 1.1 s | 84 |
| Wild | 0.75 s | 113 |

At most 28 rockets are in the air at once (`MAX_ROCKETS`). More are left out, also from the boat.

### Finales

60 to 85 s after the last rocket of a finale, or after the start, the next one is due. It begins when the figure before it has had its time. Measured from beginning to beginning, that is about every 82 s. `Show::line_up_finale` has the same plan each time, with random patterns and colours:

| Second | What Rises |
| --- | --- |
| 0 | A Row |
| 1.7 to 4.2 | A Pair and a Single Rocket in Turn, Five Figures in All |
| 5.1 | A Fan |
| 6 to 7.8 | Ten Single Rockets, One Every 0.2 s |
| 8.6 | Three Willows over the Whole Sky |

These are 31 rockets. The show goes on 5 s after the last. When you turn the automatic show off, what was lined up is dropped, and the time to the next finale stands still.

**The grand finale** comes only at midnight on New Year, even with the automatic show off. `Show::grand_finale` puts 66 rockets into 27 s: the new year in the sky with a willow on each side, a finale from second 3.8, another one from second 14, and
the year once more, alone and with its two colours swapped.

## How Fast It Is

These times are from Dec 28, 2026, in release mode on a laptop. A tick has 33 ms. [Tested](../../docs/3-changing-qubix-os/4-apps/23-games.md#tested) says what the show takes on the device.

| Sky | Particles | Two Steps | One Drawing | Slowest of 100 Drawings |
| --- | --- | --- | --- | --- |
| Usual | 307 | 0.001 ms | 0.13 ms | 0.17 ms |
| Full | 2,192 | 0.008 ms | 0.22 ms | 0.27 ms |

The time until the kit has the picture on the screen is not in it. Measure again with `cargo test --release -- --ignored --nocapture measure`.

## Files and Settings

`~/.config/qubix/firework.conf` is written after each change, through a temporary file.

```text
automatic on
palette slate-orange
show gentle
sound off
```

- **`palette`** is `slate-orange`, `red-gold`, `orange-blue`, `gold-white`, `blue-white`, `pink-white`, `mint-white` or `theme`. The old names still count.
- **`show`** is `calm`, `gentle`, `lively`, `festive` or `wild`.

A pause and the place of the boat are not saved. A line that the app does not understand is skipped. If the file cannot be read or written, the notice about the change says `Not Saved`. A file that cannot be read, or that has more than 64 KiB, stays as it is.

## Run and Test

```sh
zig build                             # In the repository. It needs Rust for this app.
cd emulator
QUBIX_OPEN=firework cargo run
```

`./qubix test firework` runs the tests, as `zig build test` does in this folder. They play every pattern to its end, watch the show for hours of its own time, fill the pool, press thousands of random keys, and draw every palette. Then the real
program runs without a screen, with its settings in a temporary folder.

To see the grand finale at any time, run the program without a screen as the tests do, and send it `date 2026-12-31`. After its next frame send `date 2027-01-01`.

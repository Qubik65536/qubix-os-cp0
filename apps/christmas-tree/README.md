# Christmas Tree

Christmas Tree shows a turning tree of glowing particles, with lights, snow and shooting stars. It is written in Rust, and draws every pixel itself.
[How to Use It](../../docs/1-using-qubix-os/6-apps/25-games.md) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#christmas-tree)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the texts and the order in which a frame is drawn. |
| [light.rs](src/light.rs) | It has the picture, to which particles add their light. |
| [tree.rs](src/tree.rs), [snow.rs](src/snow.rs), [sky.rs](src/sky.rs) | They move and draw the tree, the snow and the stars. |
| [palette.rs](src/palette.rs) | It has the colours. |
| [settings.rs](src/settings.rs) | It keeps your choices in a file. |
| [season.rs](../arcade/src/season.rs) | It knows the day. It is a file of Arcade, which Firework uses too, and the only one from there. |
| [random.rs](src/random.rs) | It makes random numbers. |
| [build.zig](build.zig) | It builds the Rust code with Cargo, and links it with the kit into one program. |

## How It Works

The app asks for a [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) every 16 ms, about 60 a second. Each tick moves everything by the time that has passed, and at most by 50 ms, so nothing jumps after a delay.

A frame is drawn in this order: the sky, the tree with its lights, the snow, a shade behind the messages, and then the text. The scene is a picture of 320 x 170 pixels, and the kit draws it as an image.

### Light

A particle does not cover a pixel. It **adds** its colour, up to white. So the tree glows where many particles meet, and their order does not matter. Only the fairy lights cover what is
behind them, to keep their own colour.

### The Tree

| Particles | How Many | Where They Are |
| --- | --- | --- |
| Ribbon | 3,400 | They are close to a spiral that climbs a cone in seven turns. |
| Haze | 900 | They fill the cone. |
| Ground | 2,600 | They lie around the foot, a third of them in rings. |
| Crown | 240 | They are at the top, and pulse. |

Each particle has a height, a distance from the trunk and an angle. For a frame, the app adds the turn of the tree to the angle and places the point on the screen, seen a little from above. Particles in
front are brighter than those behind. There are also 44 fairy lights. Up to 30 sparkles rise from the ribbon each second, only from the side in front.

### Colours

Six palettes have fixed colours, because the scene is artwork. The seventh, Theme, takes its colours from the theme, and so do all messages.

### The Year

The greeting names the current year, and from Jan 1 to 5 the one before. It is worked out for each frame, so it changes at midnight. When the device says a year before 2026, it doesn't know the date, and there is no year.
`QUBIX_SEASONAL_DATE=2026-12-26` gives another date.

### Random Numbers

The generator is xorshift32, which needs only three shifts for each number. It always starts from the same value, so the tree looks the same each time.

## Files and Settings

`~/.config/qubix/christmas-tree.conf` is written after each change, through a temporary file. `QUBIX_HOME` gives another home folder.

```text
palette dusk
spin 0.5
cloud 1
snow light
lights on
```

- **`spin`** is in radians a second, from -3 to 3. A full turn has 6.28 radians.
- **`cloud`** is how loose the tree is, from 0.25 to 2.5.
- **`snow`** is `off`, `light` (110 flakes) or `heavy` (260 flakes).

A pause is not saved. A line that the app does not understand is skipped, and a number out of range becomes the nearest one allowed. If the file cannot be read or written, your choice is lost at the end, and the notice about it says `Not Saved`. A file that cannot be read stays as it is.

## Run and Test

```sh
zig build                             # In the repository. It needs Rust for this app.
cd emulator
QUBIX_OPEN=christmas-tree cargo run
```

`./qubix test christmas-tree` runs the tests, as `zig build test` does in this folder. `cargo test` checks the parts with stand-ins for the functions of the kit. The real program also runs without a screen, with
its settings in a temporary folder.

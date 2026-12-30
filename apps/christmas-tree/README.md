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
| [season.rs](../arcade/src/season.rs) | It knows the day. It is a file of Arcade, which Firework uses too. |
| [replace.rs](../arcade/src/replace.rs) | It reads the file of your choices, and writes it in one step. It is a file of Arcade too, and no other one comes from there. |
| [random.rs](src/random.rs) | It makes random numbers. |
| [build.zig](build.zig) | It builds the Rust code with Cargo, and links it with the kit into one program. |

## How It Works

The app asks for a [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) every 16 ms, about 60 a second. Each tick moves everything by the time that has passed, and at most by 50 ms, so nothing jumps after a delay. With the keys card open it asks for none.

A frame is drawn in this order: the sky, the tree with its lights, the snow, a shade behind the messages, and then the text. The scene is a picture of 320 x 170 pixels, and the kit draws it as an image.

### Light

A particle does not cover a pixel. It **adds** its colour, up to white. So the tree glows where many particles meet, and their order does not matter. Only the fairy lights cover what is
behind them, to keep their own colour.

### Colours

Six palettes have fixed colours, because the scene is artwork. Each is named after the two colours that you see most:

| Palette | The Tree | The Other Colour | Name up to 0.1.1 |
| --- | --- | --- | --- |
| Slate-Orange | `#56728B` at the Ground | `#FF7E30` at the Top | Dusk |
| Lavender-White | `#C496FF` | The White of the Snow and the Stars | Lavender |
| Gold-White | `#FFC464` | The Same White | Gold |
| Blue-White | `#82C4FF` | The Same White | Ice |
| Pink-White | `#FF82BE` | The Same White | Rose |
| Mint-White | `#78F0B4` | The Same White | Mint |

The seventh, Theme, takes its colours from the theme, and so do all messages. [Firework](../firework/README.md#colours) names its palettes in the same way.

### The Year

The greeting names the current year, and from Jan 1 to 5 the one before. It is worked out for each frame, so it changes at midnight. When the device says a year before 2026, it doesn't know the date, and there is no year.
`QUBIX_SEASONAL_DATE=2026-12-26` gives another date.

## How the Scene Is Made

Christmas Tree has no levels and no opponent. The scene is not a drawing: the places of all particles are random numbers within fixed limits. They are worked out once, at the start.

**The random numbers** are xorshift32, in [random.rs](src/random.rs), which needs only three shifts for each number. They always begin from the same value, `0x12252025`. First come the stars, then the tree, then the flakes. So the tree, its lights and the stars
have the same places each time, and so have the first flakes. Sparkles, shooting stars and later flakes take the next numbers as time passes, so they come out differently.

### The Tree

The tree stands in the middle, 108 pixels high and with a radius of 48. The numbers are constants at the top of [tree.rs](src/tree.rs):

| Particles | How Many | Where They Are |
| --- | --- | --- |
| Ribbon | 3,400 | They are close to a spiral that climbs a cone in seven turns. Two of five are bright and tight on it, and the others make a softer cloud that is wider at the bottom. |
| Haze | 900 | They fill the cone. |
| Ground | 2,600 | They lie around the foot. A third of them is in four rings, and the others get fewer to the outside, up to 165 pixels away. |
| Crown | 240 | They are at the top, and pulse. |

Each particle has a height, a distance from the trunk and an angle. For a frame, `Tree::project` adds the turn of the tree to the angle and places the point on the screen, seen a little from above. Particles in
front are brighter than those behind. The setting `cloud` changes only how far the particles stray from their place.

- **Fairy lights:** 44 of them sit along the ribbon at nearly even distances, and take turns through the four or five colours of the palette. A wave of brightness runs up the tree.
- **Sparkles:** Up to 30 rise from the ribbon each second, only from the side in front. Each lives for 1.2 to 2.8 s.

### The Snow and the Sky

| What | How Many | How It Moves |
| --- | --- | --- |
| Flakes | 0, 110 or 260 | About 30 of 100 are near: they are larger and fall with 26 to 42 pixels a second. The others fall with 9 to 20. |
| Flakes on the Ground | Up to 400 | Each melts in 2 to 5 s. |
| Stars | 170 Faint and 14 Bright | They stay in place and twinkle, each at its own speed. |
| Shooting Stars | One at a Time | The first comes after 3 s, and each other one 3 to 9 s after the end of the last. It lasts 0.5 to 0.9 s. |

A flake sways, and a slow wind moves all of them, back and forth in about 48 s. When a flake reaches the ground, a new one starts at the top. So their number stays the same.

## Files and Settings

`~/.config/qubix/christmas-tree.conf` is written after each change, through a temporary file. `QUBIX_HOME` gives another home folder.

```text
palette slate-orange
spin 0.5
cloud 1
snow light
lights on
```

- **`palette`** is the name of a palette in small letters. The old names still count.
- **`spin`** is in radians a second, from -3 to 3. A full turn has 6.28 radians.
- **`cloud`** is how loose the tree is, from 0.25 to 2.5.
- **`snow`** is `off`, `light` (110 flakes) or `heavy` (260 flakes).

A pause is not saved. A line that the app does not understand is skipped, and a number out of range becomes the nearest one allowed. If the file cannot be read or written, your choice is lost at the end, and the notice about it and the title of the keys card say `Not Saved`. A file that cannot be read, or that has more than 64 KiB, stays as it is.

## Run and Test

```sh
zig build                             # In the repository. It needs Rust for this app.
cd emulator
QUBIX_OPEN=christmas-tree cargo run
```

`./qubix test christmas-tree` runs the tests, as `zig build test` does in this folder. `cargo test` checks the parts with stand-ins for the functions of the kit. The real program also runs without a screen, with
its settings in a temporary folder.

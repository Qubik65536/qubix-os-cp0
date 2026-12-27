# Road Fighter

In Road Fighter you race up a road through traffic, and catch the fuel cars before the tank is empty.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#road-fighter) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#road-fighter)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the pages, the sounds and what is kept. |
| [controls.rs](src/controls.rs) | It has the two ways to drive: what each key does to the car. |
| [race.rs](src/race.rs) | It has the rules: the car, the fuel, the stages and the score, without a screen or keys. |
| [road.rs](src/road.rs) | It makes the road with its bends and lanes. |
| [traffic.rs](src/traffic.rs) | It drives the other cars, and keeps a way free for the player. |
| [stage.rs](src/stage.rs) | It has the first six stages and the levels of difficulty as numbers, and makes the stages after them. |
| [scene.rs](src/scene.rs) | It draws the road, the land and the cars. |
| [panel.rs](src/panel.rs) | It draws the instruments, the start and the cards over the race. |
| [effects.rs](src/effects.rs) | It has smoke, sparks, tyre marks, points and messages. |
| [art.rs](src/art.rs) | It has the drawings as text, so you can change them in any editor. |
| [driver.rs](src/driver.rs) | It has a simple driver and the tests of whole races. It is built only for the tests. |

The parts that it shares with other games are in [arcade](../arcade).

## How It Works

**Time** goes on in steps of 11 ms, however long a frame takes. After a long delay the race goes on where it was. Only a race that runs asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time), so the
processor rests at the start, in a pause and at the end.

**Keys** wait for the next step. Each one that goes down is kept in a queue, and a step takes one tap at most of it, in their order. So a tap that ends before the step still counts. When an update has several steps, the first one takes the input.

**The later stages** come from the seed of the race and their number alone. `stage.rs` mixes the order of the six lands for each round, and gives each stage a length, bends, lanes, traffic and hazards of its own. The numbers grow for five rounds up to
the limits at the top of that part of the file.

**The race has no end,** but a place as a small number of pixels loses its fractions when it gets large. So the race takes 139,776 pixels off all places when the car is that far, and counts how often. All patterns of the land repeat in this length, so
nothing jumps. The score, the stage and the distance stop at their highest number.

**The road** is a row of random sections. Each one leads from one place and number of lanes to the next, with a soft curve. A section is long enough that the road never moves aside faster than its stage says, which is always less than the car
can steer. The road has three to five lanes.

**There is always a way through.** Things that are less than 36 pixels behind one another are a group, and a group may block two lanes at most. So a lane is free beside each group, and between two groups the car, which is 21 pixels long, has room
to reach any lane. Nothing moves, changes lanes or appears unless this holds afterwards. A car that would break it waits, and of two cars side by side the one behind falls back.

**A skid** comes from oil, from a push and from the rail. Steering against it for 0.2 s within 0.85 s catches it. Otherwise the car spins and loses fuel. A rock, road works, a truck in front, and anything that a sliding car hits are a crash.

**Fuel** falls with time and with the square of the speed. The gauge warns at 30 and again at 12 of 100. With an empty tank the car rolls on, and a fuel car or a checkpoint still saves it.

**The colours** are mixes of those of the theme. Sand and roofs take the warmer one of its two strong colours, and water and trees the cooler one.

**What is kept** is in `~/.config/qubix/road-fighter.conf`:

| Line | What It Is |
| --- | --- |
| `level easy` | The level is `easy`, `normal` or `hard`. |
| `driving auto` | The way to drive is `auto` or `thumb`. Without the line it is `auto`. |
| `sound on` | The sound is `on` or `off`. |
| `best-easy 45210` | This is the best score of a level. The others are `best-normal` and `best-hard`. |

## Change It

Each of the first six stages is a few lines in `stage.rs`: its length, how close the traffic is, what lies on the road, the road between two fuel cars, its bends, its lanes and its grip. A new kind of land also needs its colours in `Ground::new` and its things in `Object::choose`, both in
`scene.rs`.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=road-fighter cargo run
```

`./qubix test road-fighter` runs the tests, as `zig build test` does in this folder. They check the rules, look for a way through the traffic in every stage at every level, let a simple driver race through the first stages and the hardest ones, and press thousands of random keys. `cargo test -- --ignored` lets it drive for 300 stages at each level, which takes about a minute.
Then the real program runs without a screen, with keys from its standard input.

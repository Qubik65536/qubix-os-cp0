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

**The race has no end,** but a place as a small number of pixels loses its fractions when it gets large. So the race takes 139,776 pixels off all places when the car is that far, and counts how often. All patterns of the land repeat in this length, so
nothing jumps. The score, the stage and the distance stop at their highest number.

**A skid** comes from oil, from a push and from the rail. Steering against it for 0.2 s within 0.85 s catches it. Otherwise the car spins and loses fuel. A rock, road works and a truck in front are a crash. So is the rail or any car, except a fuel car, that a sliding car hits.

**Fuel** falls with time and with the square of the speed. [The Levels](#how-it-gets-harder) have the numbers. The gauge warns at 30 and again at 12 of 100. With an empty tank the car rolls on, and a fuel car or a checkpoint still saves it.

**The colours** are mixes of those of the theme. Sand and roofs take the warmer one of its two strong colours, and water and trees the cooler one.

**The guide** is `LESSONS` in [lib.rs](src/lib.rs), and runs in a game of its own, which saves nothing. The guide and the menu of the pause come from [arcade](../arcade). When the guide was there, the file has the line `guide-seen on`.

**What is kept** is in `~/.config/qubix/road-fighter.conf`:

| Line | What It Is |
| --- | --- |
| `level easy` | The level is `easy`, `normal` or `hard`. |
| `driving auto` | The way to drive is `auto` or `thumb`. Without the line it is `auto`. |
| `sound on` | The sound is `on` or `off`. |
| `guide-seen on` | The guide was there, and doesn't open by itself any more. |
| `best-easy 45210` | This is the best score of a level. The others are `best-normal` and `best-hard`. |

## How the Traffic Drives

All of it is in [traffic.rs](src/traffic.rs). Whatever is on the road is a `Thing` with a `Kind`, a lane, a place and a speed. `Traffic::step` moves everything by one step, the car in front first, so that those behind see where it is now. No car
looks for the player or tries to stop them. The traffic uses the player's place only to stay clear of it.

| Kind | Speed | Size | What It Does |
| --- | --- | --- | --- |
| `Car` | 155 to 195 km/h | 13 x 21 | It keeps its lane until the lane ends or something lies in it. |
| `Small` | 140 to 170 km/h | 11 x 17 | It does the same, and is slower. |
| `Weaver` | 165 to 200 km/h | 13 x 21 | It also changes lanes without a reason. |
| `Truck` | 125 to 145 km/h | 15 x 38 | It is the slowest one. To hit it from behind is a crash and no push. |
| `Fuel` | 205 km/h | 13 x 21 | It is the fastest one, and drives by the same rules. To touch it fills the tank. |
| `Lying(Oil)` | 0 km/h | 16 x 13 | It makes the player skid. The other cars drive over it. |
| `Lying(Rock)` | 0 km/h | 15 x 13 | It is a crash. The other cars look for another lane before it. |
| `Lying(Works)` | 0 km/h | 18 x 32 | These road works are the same, and longer. |

Sizes are the width and the length in pixels. The speed is the one that a car keeps on a free road. `any_car` chooses it at random, and the kind with a number below 100: first the trucks of the stage have their share, then its weavers. A third of the rest is `Small`, and the
others are `Car`.

**A car follows another one** in `drive`. It asks whether it could be 15, 30, 45, 60 and 80 pixels further on. If one of these places isn't free, it takes the speed of the slowest thing within 156 pixels ahead, and adds 2 km/h for each pixel of room
beyond 15. A car speeds up by 160 km/h in a second, and brakes by 420. It never changes lanes to overtake.

**A car changes lanes** in `steer`, for one of three reasons:

- Its lane ends within 320 pixels (`SIGHT`).
- A rock or road works lie in its lane within 320 pixels.
- It is a weaver, and its time has come. That is 0.8 to 2.4 s after it appeared, and then 1.2 to 3 s after each look for another lane. The time stands still during a change.

It chooses the left or the right lane at random, and takes the other one if that isn't free. `can_change` wants the new lane to be open for 320 pixels ahead, and a way for the player to stay while the car takes both lanes. Then the car blinks for 0.8 s
(`SIGNAL`) and moves over in 0.7 s. If the player is beside it in the new lane, it goes on blinking, and gives up 2.5 s after the first blink.

**There is always a way through.** Things that are less than 36 pixels behind one another are a group, and a group may block two lanes at most. The road has three or more. So a lane is free beside each group, and between two groups the car, which is
21 pixels long, has room to reach any lane. `is_fair` checks this before anything moves, changes lanes or appears. A car that would break it waits, and nobody drives into the player from behind.

**Two cars side by side** could both stop before a third one, since all three would close the road. `give_way` sees that 320 pixels ahead: the car behind falls back, to 45% of the speed of the one in front. If the two stand already, `must_go_back`
lets the one behind roll back by 14 pixels a second, together with those that wait behind it.

**Everything appears** in `appear`, 370 pixels ahead of the player and outside of the picture. A thing that would land beside the road, on a lane that begins or ends, or where it breaks the rule above, gets another random lane in the next step.

| What Appears | When |
| --- | --- |
| First Cars | They stand 130 to 370 pixels ahead at the start, 50 to 100 pixels apart (`begin`). |
| Cars and Trucks | One comes after `spacing` x `room` x 0.3 to 1.2 pixels. Only what the player drives faster than 170 km/h counts. So a slow player meets no new ones. |
| Hazards | The first one lies after 1800 pixels, and the next ones after `hazard_every` x `room` x 0.6 to 1.4. |
| Fuel Cars | The first one comes at 1300 pixels, and the next ones after `fuel_every` x 5/6 to 7/6. They are as frequent at every level. |

For example, City at Normal has a `spacing` of 122 and a `room` of 1. That is 92 pixels between two cars on average. At 400 km/h the player gains 127 pixels a second on the traffic, so a car comes about every 0.7 s.
What is 700 pixels ahead or 60 pixels behind is forgotten.

## How the Road and the Stages Are Made

**Each race has a seed,** a number that all its random numbers follow from. `App::start` in [lib.rs](src/lib.rs) takes it from a generator that begins with the clock when the app starts. The road and the stages come from the seed alone. The traffic also depends on how
you drive. The same seed with the same input gives the same race, which the tests use. The game neither shows a seed nor takes one.

**The road** is a row of random sections, made by `Road::extend` in [road.rs](src/road.rs) at least 1500 pixels ahead. Each one leads from one place and number of lanes to the next, with a soft curve.

- The first 500 pixels are straight and have four lanes.
- A lane begins or ends in 45 of 100 sections, if the stage allows it. It is one lane at most, so a car in it has another one beside it. When a new stage wants more or fewer lanes, each section changes by one until it fits.
- In 30 of 100 sections the road keeps its place. In the others it swings to a random place between the instruments.
- A section has 140 to 320 pixels. It gets longer when the road would otherwise move aside faster than the `bend` of its stage. That is always less than the car can steer.

**The first six stages** are made by hand, as `STAGES` in [stage.rs](src/stage.rs):

| Stage | Length | Spacing | Weavers | Trucks | Hazard Every | Hazards | Bend | Lanes | Grip |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| City | 4000 m | 122 | 5% | 10% | 2600 | Works | 0.13 | 4 to 5 | 1 |
| Coast | 4500 m | 110 | 15% | 8% | 2000 | Oil, Works | 0.2 | 3 to 4 | 1 |
| Forest | 5000 m | 102 | 18% | 20% | 1500 | Rock, Oil | 0.24 | 3 to 4 | 1 |
| Desert | 5500 m | 94 | 30% | 14% | 1200 | Rock, Oil | 0.27 | 3 to 5 | 0.9 |
| Snow | 5500 m | 94 | 26% | 20% | 1100 | Oil, Rock, Works | 0.24 | 3 to 4 | 0.5 |
| Night | 6000 m | 84 | 34% | 18% | 1000 | Works, Oil | 0.28 | 3 to 5 | 1 |

`Spacing` and `Hazard Every` are in pixels, and a metre is about two pixels. `Bend` is how far the road moves aside at most for each pixel of its length. A fuel car comes every 1800 pixels in all six.

**The stages after them** have no end. `Stages::number` makes each one from the seed and its number, so it is the same whenever somebody asks for it. Six stages are a round. `shuffled` mixes the order of the six lands for each round, and `origin` swaps two when a land
would come twice in a row. A stage begins with the numbers of its land. Over five rounds they go in equal parts to a limit, and then chance changes them a little:

| Number | Limit After Five Rounds | What Chance Does |
| --- | --- | --- |
| Length | None | x 0.85 to 1.2 |
| Spacing | 80 | x 0.95 to 1.1, but at Least 80 |
| Weavers | 38% | x 0.7 to 1 |
| Trucks | None | 8% to 24% |
| Hazard Every | 900 | x 0.9 to 1.2, but at Least 900 |
| Hazards | None | One of Five Mixes (`MIXES`) |
| Fuel Cars Every | 900 | Nothing |
| Bend | 0.29 | x 0.8 to 1 |
| Lanes | None | 3 to 4, 3 to 5 or 4 to 5 |
| Grip | None | Nothing |

For example, the seed 7 makes stages 7 to 12 from City, Desert, Coast, Snow, Night and Forest. Its stage 10, Snow, is 6000 m long, with a spacing of 93, 27% weavers, 24% trucks, all three hazards, and a fuel car every 1620 pixels.

## How It Gets Harder

**A level** is a `Level` in [stage.rs](src/stage.rs). `room` makes the spaces between cars and between hazards longer or shorter. The tank holds 100.

| Level | Room | Thirst a Second | Thirst at Most | A Fuel Car Gives | A Checkpoint Gives | A Crash Takes | Points |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Easy | 1.4 | 0.72 | 1.5 | 22 | 30 | 6 | 100% |
| Normal | 1 | 0.95 | 1.15 | 18 | 22 | 9 | 150% |
| Hard | 0.8 | 1.1 | 1.1 | 17 | 16 | 12 | 200% |

The speed takes more on top: 0.7 x (speed / 400)² a second. A spin takes half as much as a crash.

**With each round** the same level gets harder, in `Race::room`, `Race::use_fuel` and `top_speed` of [race.rs](src/race.rs). These numbers come on top of those of the stages:

| Stages | Room | Top Speed | Thirst at Easy | At Normal | At Hard |
| --- | --- | --- | --- | --- | --- |
| 1 to 6 | x 1 | 400 km/h | 0.72 | 0.95 | 1.1 |
| 7 to 12 | x 0.88 | 410 km/h | 0.94 | 1.15 | 1.1 |
| 13 to 18 | x 0.77 | 420 km/h | 1.16 | 1.15 | 1.1 |
| 19 to 24 | x 0.68 | 430 km/h | 1.38 | 1.15 | 1.1 |
| 25 to 30 | x 0.6 | 440 km/h | 1.5 | 1.15 | 1.1 |
| From 31 On | x 0.6 | 450 km/h | 1.5 | 1.15 | 1.1 |

**From stage 31 on nothing gets harder,** and the stages only differ. The thirst stays below what the fuel cars bring. At Hard and 450 km/h the car takes 2 a second. A fuel car comes every 900 pixels, which is every 3.6 s, and gives 17 for the 7 that were used.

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

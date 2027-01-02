# Apex

Apex is a racing game with five classes of cars, eight circuits and six rally stages. You see the road from behind your car, and drive against the clock or up to seven rivals. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/28-apex.md) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#apex)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the menu, the keys, the sounds and the guide, and leads through the sessions of a weekend. |
| [track.rs](src/track.rs) | It has the layouts, and makes the road from them: its bends, its hills and its corners. |
| [line.rs](src/line.rs) | It finds the racing line, and how fast a car can be on it. |
| [car.rs](src/car.rs) | It has the classes, and how a car accelerates, brakes, slides and jumps. |
| [race.rs](src/race.rs) | It has a session: the lights, the laps, the order, the rivals and the marks of the best lap. |
| [view.rs](src/view.rs) | It draws the road, the hills and what stands beside it. |
| [body.rs](src/body.rs) | It draws the cars. |
| [scene.rs](src/scene.rs) | It puts the view together with the map, the sign, the times and the board. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

**A layout** is a short list. A circuit is a ring of corners, each with its place in metres and its radius. A stage is a list of straights and bends. `Track::new` rounds the corners, puts a node about every 4 m, and lets each bend begin and end softly over 9 m. The map comes from the same nodes, so it always fits the road.

**To add a track,** add a layout to `CIRCUITS` or `STAGES`. The tests check that a circuit closes, that no corner is too tight, and that a driver with two keys gets around in every class.

**A car** has a place along the road and an offset from its middle. The road turns the car by itself, for as long as the tires hold it. The force that a bend needs is the speed squared, divided by the radius. What the tires can't hold carries the car outwards, costs speed and makes smoke. Full braking leaves 65% of that grip, so you brake before the corner and not in it.

| Class | Top Speed | Acceleration | Braking | Grip, Slow and at Top Speed | Extra |
| --- | --- | --- | --- | --- | --- |
| F1 | 328 km/h | 15 m/s² | 30 m/s² | 17 and 44 m/s² | Boost |
| GT3 | 270 km/h | 8.5 m/s² | 18 m/s² | 14.5 and 19.5 m/s² | |
| LMP | 310 km/h | 11.5 m/s² | 24 m/s² | 16 and 32 m/s² | |
| Hypercar | 342 km/h | 13 m/s² | 20 m/s² | 15 and 24 m/s² | Boost |
| Rally | 194 km/h | 10 m/s² | 14 m/s² | 13.5 and 15 m/s² | Handbrake |

These numbers are made for the game. They follow how the real classes differ, and aren't measured on any car.

| Ground | Grip |
| --- | --- |
| Tarmac | 100% |
| Gravel | 72% |
| Snow | 56% |
| Beside the Road | 60% of What the Road Has |

**The boost** gives 45% more power. A full one lasts 4 s, and a second of braking fills a fifth of it. It works only on the road and without the brake. **The handbrake** raises the grip of a turn by half, and costs speed. **The air** behind another car saves up to 42% of the drag, from 38 m behind it on.

**The racing line** is the way with the most even bend that fits on the road. `Line::new` starts in the middle and straightens it, first in steps of eight nodes and at last in steps of one. The speed on it comes from the grip, and then once backwards from the braking. This takes about 2 ms on a computer.

**The rivals** follow this line with the same car, tires and keys as you, only that they can turn the wheel by a part. They get no help when they are behind.

| Skill | Part of the Speed of the Line | Corners They Brake Too Late For |
| --- | --- | --- |
| Easy | 74% | 7% |
| Normal | 81% | 5% |
| Hard | 87.5% | 3% |
| Ace | 93.5% | 2% |

Each driver is up to 2.5% slower or 1.5% faster than that. A rival that comes up to a slower car picks the side with more room and moves over. If there is none, it stays behind. Cars that touch push each other aside, and the one behind loses speed.

**In a rally** everybody starts at once as an outline, and nobody can touch another one, as on a real stage only the clock counts. Who qualified first starts last and has the cleanest road. The first one on the road has 5% less grip.

**A lap counts** unless all four wheels leave the road and its kerb. Once the winner is home, everybody else finishes at the line, as in a real race. A session closes when you need more than 2.2 times as long as the line.

**The best lap** has 40 marks, each with its time and its place on the road. They give the seconds beside the clock, and in a practice the outline of that lap.

**The picture** is made of the 60 next nodes, from the far end to the near one, so a hill hides what is behind it. No picture needs new memory. On the device a picture takes about 8 ms of the processor in all, also with eight cars in the city (Jan 2, 2027).

## Files and Settings

`~/.config/qubix/apex.conf` keeps the choices, `sound`, `guide-seen`, and the best times in milliseconds: `lap-f1-royal-park` for a class on a circuit, `stage-lakes` for a stage, and `split-lakes` for the first part of it that a qualifying has. Each has its marks, such as `ghost-stage-lakes`. Marks that aren't complete are left out. The names of older versions, such as `best-3`, stay in the file and do nothing.

## Run and Test

`./qubix run apex` starts it, and `./qubix test apex` runs its tests. They check every layout, the grip and the walls. A driver with two keys, who looks at the road only eight times a second, finishes each track in each class. The rivals have to get faster with each skill, and a good driver has to beat them while a slow one doesn't. Then random keys go through every page, and each picture is drawn in both themes.

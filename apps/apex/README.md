# Apex

In Apex you drive a rally up a road that has no end. The car slides through the bends, and each checkpoint gives you more time. Whoever finishes Stage 5 has won. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/27-arcade-games.md#apex) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#apex)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds, and keeps the ghosts. |
| [track.rs](src/track.rs) | It makes the road from a number: its bends, its width and what lies on it. |
| [car.rs](src/car.rs) | It has the car: the grip of the tires, the slides and the walls. |
| [rules.rs](src/rules.rs) | It has the clock, the checkpoints, the goal, the points and the boost for drifts, and the ghost. |
| [scene.rs](src/scene.rs) | It draws the road, the car, the smoke and the panels. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

**The view** never turns. The road leads up the screen and bends by at most 47° to a side, so the left key always steers to the left of the picture.

**The tires** hold the car on its line up to a limit. The slip angle is the angle between where the car points and where it goes. Above 11° the car slides, and then the tires hold only 62% of before. The handbrake leaves 26%, and
turns the car faster. So a short tap starts a slide, steering holds it, and a straight wheel ends it. A tap counts for at least 130 ms.

| Road | How It Looks | Grip, in Pixels per Second Squared | Top Speed, in Pixels per Second |
| --- | --- | --- | --- |
| Tarmac | Plain | 240 | 112 |
| Wet | Dashes | 145 | 106 |
| Gravel | Dots | 125 | 96 |

**The sign** looks at the road from 20 pixels ahead of the car on. It shows the first bend of at least 13°, up to where the road turns back. Two arrows are 32° or more, and three are 54° or more.

**The walls** forgive a touch. Only the middle of the car counts, up to 5 pixels to each side. A wall takes the speed towards it and turns the car back along the road. For as long as the car scrapes along, it keeps losing speed. Without gas, half would be left after 0.14 s. So a short touch costs little, and whoever never steers reaches two checkpoints at most, and never the end of the first stage. A simulated driver who looks at the road only three times a second still wins all nine rallies. In each step the car is put back onto the road, so it can't get through at any speed.

**A drift** gives points for its angle and its speed. All drifts with less than 1.2 s between them are one chain. Each 160 points raise its multiplier, up to x5. The points count when the chain ends. A hard hit takes them.

**The boost** is for corners in a row. The road numbers its corners, and each has a side. A chain links a corner when the car slides to that side in it, and each corner counts once. When the chain ends without a hard hit, each corner after the first one gives 1 s of boost, up to 3 s. Meanwhile the top speed is 1.25 times as high. A hard hit takes the boost that runs, and the one that the chain would have brought. In the tests a driver who slides through every corner gets further with the boost than without it, in each rally.

**The goal** is the end of Stage 5. After that the rally is won, and the road goes on, so the best scores of before still count. The end has another sentence then.

**The clock** begins with 14 s. A stage is 2,400 pixels long, with a checkpoint each 800. A checkpoint gives 12.1 s in the first stage, and later less, down to 7.4 s. The clock holds at most 30 s, and the message says how much it really got, also at the end of a stage. A checkpoint is worth 100 points, and the end of a stage 250 times its number, up to 5,000. A checkpoint counts only if the car is there before the time is up. The road gets narrower, and its bends sharper.

**The road** of a stage comes from the number of the rally and that of the stage alone. So Rally 3 is the same road each time, and its ghost is fair.

**The ghost** is your fastest run of a stage, drawn as an outline. It has 25 marks: when the car was there, and how far from the middle of the road. The first six stages of each rally have one.

**The comparison** at the top is always there. It says how many seconds the car is behind the ghost at the same place, or ahead with a minus. In a stage without a ghost it compares with the target speed. That is the speed at which a checkpoint gives back just what the way to it took.

**The marks on the road and the smoke** are in rings of a fixed size. The oldest ones make room for new ones, so a long drive takes no more memory.

## Files and Settings

`~/.config/qubix/apex.conf` keeps `rally`, `auto-gas`, `sound`, the best score of each rally such as `best-3`, and the ghosts, such as `ghost-3-1` for the first stage of Rally 3. A ghost that isn't complete is left out.

## Run and Test

`./qubix run apex` starts it, and `./qubix test apex` runs its tests. They check that the handbrake starts a slide and steering alone doesn't, that no key takes the car through a wall, that nobody finishes a stage without steering, that the boost is worth it, and that a simple driver wins.
Then random keys go through every page, and each picture is drawn in both themes.

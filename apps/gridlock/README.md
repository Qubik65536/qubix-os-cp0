# Gridlock

In Gridlock you have the traffic lights of a crossing. Let everybody through before a queue gets too long. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/27-arcade-games.md#gridlock) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#gridlock)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds. |
| [signal.rs](src/signal.rs) | It has the lights, with the amber and the red between two greens. |
| [road.rs](src/road.rs) | It has the lanes, and the way of a vehicle through the crossing. |
| [rules.rs](src/rules.rs) | It has the vehicles, the strikes, the points, and Rush, Tow and Siren. |
| [scene.rs](src/scene.rs) | It draws the crossing and the four corners. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

**The lights** have four phases: north and south straight on, north and south to the left, and the same for east and west. Only one is green. A change takes 1.4 s of amber and at least 0.6 s of red for all, and goes on only when the crossing is empty.
No key can skip that, so vehicles of two phases never meet.

**A vehicle** drives as fast as it can still stop behind the one ahead, or at the line. It goes on at amber only when it can't stop any more, and that is decided once, when the light changes. In the rain, in every third shift, braking takes longer and the gaps are wider.

**A strike** comes when a lane is full up to its edge for 5 s without a break, or when an ambulance has stood for 9 s. The third one ends the game at once, and says why. After a full lane its last vehicles leave, so that there is a chance to go on.

| Help | What It Does | What It Takes |
| --- | --- | --- |
| Rush | Everybody drives 1.6 times as fast. | At least 30% charge, and then 20% in a second. Each vehicle that gets through gives 2.5%. |
| Tow | It takes away the car that broke down nearest to the crossing. | 9 s until the next one. |
| Siren | It gives the way to the ambulance that has stood longest, or to the nearer one of two that have stood equally long, and holds the light until this one is through. Until then no other one can call. | 14 s until the next one. |

Tow and Siren aren't used up when there is nothing for them to do. Each of the three has a frame when it can be used. Rush and Siren are filled while they go on.

**Points** are 10 for a car, 15 for a truck, 25 for a bus and 60 for an ambulance. Vehicles that follow each other within 2.5 s are a chain. Each eight of them raise the multiplier, up to x5.

**The shifts** are 45 s long. Each brings more vehicles, and more trucks and buses. Ambulances come in twos from the fourth shift on, and in threes from the ninth.

**The signs.** A lane is 150 pixels long, and from north and south only 46 of them are in the picture. So a cross for an ambulance and a mark for a vehicle that broke down stand beside the bar of the lane, for as long as one is before the crossing (`Rules::needs_help`).

## Files and Settings

`~/.config/qubix/gridlock.conf` keeps `shift`, `sound`, `guide-seen`, and the best score for each first shift: `best-1`, `best-4` and `best-8`.

## Run and Test

`./qubix run gridlock` starts it, and `./qubix test gridlock` runs its tests. They check that no order of keys skips the amber, that vehicles never touch, the strikes, and all three helps. A simple player runs whole games.
Then random keys go through every page, and each picture is drawn in both themes.

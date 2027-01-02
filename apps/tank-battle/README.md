# Tank Battle

In Tank Battle you drive a tank over a field of bricks and steel, and hold your base against waves of tanks.
Two devices can play together, over the network, Bluetooth, the radio of a cap or infrared.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#tank-battle) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#tank-battle) · [Design of the Game for Two](../../docs/3-changing-qubix-os/4-apps/24-tank-battle-for-two.md)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It gives the app to the kit, and opens the cards of Fn+H over any screen. |
| [battle.rs](src/battle.rs) | It has the rules of one step. Its folder has the field, the maps, the tanks, the shells, the pickups, the waves and the computer. |
| [view.rs](src/view.rs) | It shows a battle that runs: held keys, effects, sounds and the picture. |
| [draw.rs](src/draw.rs) | It draws a battle into a picture. Its folder has the sprites, and the colours made from the theme. |
| [effects.rs](src/effects.rs) · [noises.rs](src/noises.rs) | They turn the events of a battle into explosions and sounds. |
| [screen.rs](src/screen.rs) | It lists the screens: [the menu](src/menu.rs), [the game for one](src/play.rs) and [the game for two](src/two.rs), with [what comes before it](src/connect.rs). |
| [net](src/net) | It has the connections, and the game for two on top of them. [Two Devices](#two-devices) lists its files. |
| [help.rs](src/help.rs) · [ui.rs](src/ui.rs) | They have the cards of Fn+H, and small parts that the screens share. |
| [practice.rs](src/practice.rs) | It is the guide of the game for one: a battle where a player who is learning can't lose. |
| [shared.rs](src/shared.rs) | It keeps the choices and the best scores. |

## How It Works

**The battle** is a simulation that runs the same on every device. It uses whole numbers only, with 16 parts to a pixel. It knows no clock, and takes random numbers only from its own seed. So two devices need to
exchange only their orders. An order is four bits: the direction, and whether to fire. `Battle::step` takes the orders of both players and advances by a thirtieth of a second. `Battle::checksum` makes a number of
the whole state, which two devices compare to see that they still agree.

**The events** of a step say what happened and where, such as a shot or an explosion. Only the drawing and the sounds take them, so they can't change the battle.

**The field** has 34 x 16 cells of 8 pixels, and a tank covers two by two of them. Bricks break in quarters of a cell. A tank that drives slides into the nearest line of the cells, so it gets around corners by itself.

**The keys** of a battle are in [view.rs](src/view.rs): the crate `arcade` steers, and `fire_bit` lists the keys that fire. [Decisions](../../docs/3-changing-qubix-os/4-apps/24-tank-battle-for-two.md#decisions) says why they are these.

**A new screen** gets a line in the enum `Screen`, with `handle_key`, `render` and `tick`. A screen with a battle uses `View`: it asks `take_order` for the order of this device, and gives the orders of both players to
`step`. `Pace` turns the time that passed into steps.

The best score of each map, the map and the sound are in `~/.config/qubix/tank-battle.conf`. The app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time) only while a battle runs, and pauses behind other apps.

## How the Enemies Think

[computer.rs](src/battle/computer.rs) drives the tanks of the computer in the waves. A duel has none of them. `Battle::decide` runs in each step for each of them, unless it is still arriving or frozen. It returns a `Command`: where to turn, whether to
drive, and whether to fire. Each tank plans alone, and takes no pickups. Their numbers are in `Kind` in [tank.rs](src/battle/tank.rs):

| Kind | Speed | Its Shell | Hits | Points | What It Hunts |
| --- | --- | --- | --- | --- | --- |
| `Patrol` | 26 | 90 | 1 | 100 | A Player or the Base, Whichever Is Nearer |
| `Scout` | 49 | 90 | 1 | 200 | The Base |
| `Heavy` | 17 | 105 | 3 | 400 | The Base |
| `Sharpshooter` | 24 | 180 | 1 | 300 | The Nearest Player |
| `Player` | 45 | 120 | 2 | None | You Decide |

Speeds are in pixels a second. With every third wave the tanks of the computer get about 2 faster, up to wave 12 (`Battle::speed`).

**Hunt or stroll:** `plan` chooses the direction, when the last choice has run out or the tank is stuck. A tank that isn't hunting starts a hunt by chance. The chance is 10% in wave 1, and grows to 85%. A hunt lasts 3 to 8 s.

- **In a hunt** `goal` names the target of the table, and knows where a player is, also in bushes. Without a player on the field it is the base. `Field::distances` in [field.rs](src/battle/field.rs) counts the way from there to every place of the field. A free place costs 1, and one with
  bricks 4, as the tank has to shoot its way through. Steel and water have no way. `way` turns to the neighbour with the shortest rest, and looks again about a cell further on. Other tanks aren't part of the count. On Brickyard the way from the upper gate to the base
  costs 45: 39 steps, and 3 more for each of the two places where the tank stands in the wall of the base. Where no way leads, the tank strolls.
- **In a stroll** the tank takes a random direction that is free, and turns back only when no other one is. It keeps this direction for 0.5 to 1.7 s, or until it is stuck.

**What it sees** comes from `look`, which flies a shell in thought straight ahead until something stops it. A tank that stands wholly in bushes is seen only within five cells. `urge` makes the chance to fire in each step from that:

| Ahead Is | Chance in Each Step |
| --- | --- |
| A Player or the Base | 12% in Wave 1, 4% More with Each Wave, and 40% at Most |
| Bricks That Stop the Tank | 20% |
| Bricks Further On | 3% |
| Nothing or Steel | 1% |
| A Tank of the Computer | 0% |

A step is a thirtieth of a second, so with 12% it fires after about a quarter of a second on average. Each tank has one shell in flight at most, and has to load after it.

**When it is stuck,** a tank plans again. Only before the base, and before bricks during a hunt, it stays and shoots.

**The sharpshooter** first asks `aim`. When a player is in line in any of the four directions, it turns there, stops and aims for 0.7 s in wave 3 and 0.4 s from wave 12 on. Then it fires. While loading takes longer than that, it drives on towards the player, or it would be an easy target.

## How the Waves Are Made

[waves.rs](src/battle/waves.rs) makes them from the number of the wave and chance. No wave is made by hand, none is the last one, and there is no level to choose. A wave has 3 tanks and 2 more for each number, up to 20. In a game for two there are half as many more:

| Wave | Tanks | At Once | Tanks for Two | At Once for Two | Scout | Heavy | Sharpshooter | Patrol |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 5 | 3 | 7 | 4 | 15% | 0% | 0% | 85% |
| 2 | 7 | 3 | 10 | 4 | 20% | 10% | 0% | 70% |
| 3 | 9 | 4 | 13 | 5 | 25% | 15% | 10% | 50% |
| 4 | 11 | 4 | 16 | 5 | 30% | 20% | 15% | 35% |
| 5 | 13 | 4 | 19 | 5 | 30% | 25% | 20% | 25% |
| 6 | 15 | 5 | 22 | 6 | 30% | 25% | 25% | 20% |
| From 9 On | 20 | 5 | 30 | 6 | 30% | 25% | 25% | 20% |

The shares are chances: `next_kind` rolls for each tank. These numbers get harder as well:

| Wave | Between Two Arrivals | Loading | Chance to Hunt | Chance to Fire at You |
| --- | --- | --- | --- | --- |
| 1 | 2.4 s | 2.2 s | 10% | 12% |
| 3 | 2.1 s | 1.9 s | 26% | 20% |
| 6 | 1.7 s | 1.5 s | 50% | 32% |
| 10 | 1.2 s | 1 s | 82% | 40% |
| From 12 On | 1.2 s | 1 s | 85% | 40% |

**From wave 12 on nothing gets harder,** as the last limits are those of the speed and of the sharpshooter's patience. A cleared wave still gives 100 points times its number.

**A tank arrives** in `enter`, at a random one of the three `GATES` at the right edge that isn't taken. It appears for a second, and shells miss it until then. Its first shell comes after three seconds at the earliest. Every fourth tank carries a
pickup, counted back from the last one of the wave. So wave 1 has two carriers, and wave 9 has five.

**Between two waves** are 2.5 s. Then bricks and steel are whole again, except where something stands. Every third wave gives a life, up to five.

## How the Pickups Appear

A pickup of the waves doesn't lie where its carrier fell. `drop_pickup` in [pickup.rs](src/battle/pickup.rs) chooses one of the five kinds with equal chances, and tries 40 random places in the columns 4 to 28. The place has to be free, and a tank
must be able to come there from the first player's start, if need be through bricks. The pickup lies there for 14 s, and blinks in the last three. Two lie on the field at most.

In a duel one comes every 11 s, in the middle column and without the bomb. A freeze lasts 2 s there instead of 6, because a person waits and not a computer.

## How the Maps Are Made

All eight maps are made by hand, as text in [maps.rs](src/battle/maps.rs). None comes from chance. Each holds the left half of the field, and the right half is its mirror image, or the same turned by half a turn. So both sides of a duel are equal. This is how many of the
544 cells each one has:

| Map | Right Half | Bricks | Steel | Water | Bushes | Ice |
| --- | --- | --- | --- | --- | --- | --- |
| Brickyard | Mirrored | 80 | 16 | 0 | 0 | 0 |
| River | Mirrored | 56 | 8 | 48 | 48 | 0 |
| Woods | Turned | 30 | 16 | 0 | 120 | 0 |
| Fortress | Mirrored | 40 | 64 | 0 | 16 | 0 |
| Frozen Lake | Mirrored | 40 | 40 | 0 | 0 | 156 |
| Islands | Turned | 32 | 8 | 100 | 0 | 0 |
| Old Town | Mirrored | 120 | 16 | 0 | 0 | 0 |
| Ruins | Turned | 64 | 32 | 0 | 40 | 0 |

In the waves `Field::new` adds the base and its wall of bricks on the left.

**A new map** is one more entry in `MAPS`. Keep the five columns on the left mostly free, because the starts, the base and the gates are there. The tests check that every start and gate is free and has a way to the base or to the other player, that the middle has
room for the pickups of a duel, and that nobody can hit the other one right from the start.

## Where the Chance Comes From

A `Setup` has the mode, the number of the map and a **seed**, a number that all random numbers of the battle follow from. The kinds, the gates, the hunts, the strolls, the shots and the pickups draw from one row of random numbers, in the order of the
tanks. So the same setup and the same orders give the same battle, and another order can change everything after it. With the seed 7 on Brickyard, and nobody driving, the first three tanks are Patrols: one in step 31 at the upper gate, and two in steps 102 and 173 at the lower one.

| Game | Its Seed |
| --- | --- |
| A Game from the Menu | It comes from the clock. |
| Play Again | It is the checksum of the battle that has ended. |
| A Game for Two | The host draws a new one for each game, and sends it with the map and the mode in `Packet::Start`. |

The screen doesn't show the seed. Both devices of a game for two make their `Battle` from the same setup, so the same tanks come at the same gates, and no packet has to describe a tank. They compare checksums once a second in a live game, and before each round in the
other one.

## Two Devices

Both devices compute the same battle, and only the orders go between them.

| File in `src/net` | What It Does |
| --- | --- |
| [duo.rs](src/net/duo.rs) | It is a game from the first question to the end, over any connection. |
| [live.rs](src/net/live.rs) | It is the game that runs all the time: it sends orders ahead, and adapts how far. |
| [rounds.rs](src/net/rounds.rs) | It is the game in rounds, with six orders each. |
| [packet.rs](src/net/packet.rs) | It defines the packets, byte by byte. |
| [transport.rs](src/net/transport.rs) | It says what a connection has to do. |
| [ip.rs](src/net/ip.rs) | It is the network and Tailscale: UDP, looking for hosts, and names. |
| [bluetooth.rs](src/net/bluetooth.rs) | It is Bluetooth between paired devices, with sockets of Linux. |
| [relay.rs](src/net/relay.rs) | It starts Messages or Infrared with `--relay`, and passes packets through them. |
| [airtime.rs](src/net/airtime.rs) | It holds packets back until the radio may send, and refuses a game that doesn't fit the rules. |

**A new connection** implements the trait `Transport`: `send` for a packet, `next` for what has happened, and `pace`, which says whether the game runs live or in rounds. None of them waits. `leave` hands over the last packet, and dropping the connection has to free its socket or its program. Then it gets a line in [connect.rs](src/connect.rs).

**The packets** have a head, the number of the game, the fields and a checksum. The longest one of a round has 12 bytes. A packet of an earlier game or something else on the same port is passed over. One of another version is refused with a sentence on both sides: raise `VERSION` in [packet.rs](src/net/packet.rs) when you change a packet. It has two bits, so 0 follows 3.

**The radio and infrared** belong to the programs beside this one. [kit/relay.zig](../../kit/relay.zig) describes the lines that go through the pipe. Messages decides about the region, the power and the airtime. When the game ends or crashes, the pipe
closes, and the other program turns its radio off. A goodbye may wait there for the pace, for 2.5 s at most.

**The host sends nothing** before a guest asks. Nothing is sent either while the players plan.

## Limits

There are up to two players and six tanks of the computer on the field, ten shells and two pickups. The arrays in `Battle` have these sizes, so a copy of a battle is cheap.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=tank-battle cargo run
```

`./qubix test tank-battle` runs the tests, as `zig build test` does in this folder. They compare two battles step by step, press thousands of random keys, check every map, and let simple players play whole games. Then the
real program runs without a screen, with keys from its standard input.

The tests of the game for two connect two games with a made-up connection that is slow, loses packets and brings them twice or late. One more test plays rounds through the real programs of Messages and Infrared, with their simulated radio and light. It
runs only when you ask for it:

```sh
zig build                             # In the repository.
cd apps/tank-battle
QUBIX_PROGRAMS=$PWD/../../zig-out/bin cargo test --lib real_programs -- --ignored --nocapture
```

Two copies on one computer can play as well: give each its own `QUBIX_HOME`, and the same folder as `QUBIX_IR_SIM` or `QUBIX_LORA_SIM`.

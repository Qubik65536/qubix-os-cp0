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
| [shared.rs](src/shared.rs) | It keeps the choices and the best scores. |

## How It Works

**The battle** is a simulation that runs the same on every device. It uses whole numbers only, with 16 parts to a pixel. It knows no clock, and takes random numbers only from its own seed. So two devices need to
exchange only their orders. An order is four bits: the direction, and whether to fire. `Battle::step` takes the orders of both players and advances by a thirtieth of a second. `Battle::checksum` makes a number of
the whole state, which two devices compare to see that they still agree.

**The events** of a step say what happened and where, such as a shot or an explosion. Only the drawing and the sounds take them, so they can't change the battle.

**The field** has 34 x 16 cells of 8 pixels, and a tank covers two by two of them. Bricks break in quarters of a cell. A tank that drives slides into the nearest line of the cells, so it gets around corners by itself.

**The maps** are text in [maps.rs](src/battle/maps.rs). Each holds the left half of the field, and the right half is its mirror image, or the same turned by half a turn. So both sides of a duel are equal. Keep the five
columns on the left mostly free, because the starts, the base and the gates are there. The tests check that every start is free and can be reached.

**The computer** plans the way of its tanks over the field, and counts bricks as slow ground. With each wave more tanks come, harder ones, and they hunt more often instead of strolling.

**The keys** of a battle are in [view.rs](src/view.rs): the crate `arcade` steers, and `fire_bit` lists the keys that fire. [Decisions](../../docs/3-changing-qubix-os/4-apps/24-tank-battle-for-two.md#decisions) says why they are these.

**A new screen** gets a line in the enum `Screen`, with `handle_key`, `render` and `tick`. A screen with a battle uses `View`: it asks `take_order` for the order of this device, and gives the orders of both players to
`step`. `Pace` turns the time that passed into steps.

The best score of each map, the map and the sound are in `~/.config/qubix/tank-battle.conf`. The app asks for [ticks](../../docs/2-making-apps/07-how-an-app-works.md#time) only while a battle runs, and pauses behind other apps.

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

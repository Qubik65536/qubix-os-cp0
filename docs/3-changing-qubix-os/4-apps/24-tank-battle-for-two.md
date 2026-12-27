# Tank Battle for Two

Two devices play one battle over a network, Bluetooth, the radio of a cap, or infrared. [How to Play](../../1-using-qubix-os/6-apps/26-tank-battle-for-two.md) · [Source](../../../apps/tank-battle/src/net)

| Planning a Round | The Host's Code |
| --- | --- |
| ![Four of six orders are planned, and orange squares show the way of the tank.](../../pictures/tank-battle-rounds.png) | ![The host waits for the other player and shows a code of six digits.](../../pictures/tank-battle-code.png) |

## What It Does Now

**Only the orders travel.** Both devices compute the same battle from the same start and the same orders. This is called **deterministic lockstep**. An order is four bits, so a packet is small enough for each of the connections. The
packets also carry a checksum of the battle. When the two devices differ, the game ends and says so.

| Connection | Game | What Carries It | What Limits It |
| --- | --- | --- | --- |
| Network | Live | UDP, port 47655. A host answers a broadcast, which is how it gets into the list. | Networks for guests often keep devices apart. |
| Tailscale | Live | The same, to the address `100.x.y.z` or the name of a device. The list comes from `tailscale status`. | A broadcast doesn't reach it. |
| Bluetooth | Live | L2CAP, a connection for packets, between paired devices. It is encrypted. | About the same room. |
| LoRa, Sub-GHz | In Rounds | A private channel of [Messages](07-messages.md), whose name comes with the game and whose password is the code. | The airtime, below. |
| Infrared | In Rounds | Pulses at 38 kHz, by [Infrared](10-infrared.md). A packet takes up to 0.3 s. | The light needs a clear line, and only one device can send at a time. |

**Live** sends every second step, 15 times a second. Each packet repeats all orders that the other side hasn't confirmed, so a lost one costs nothing. An order counts 3 to 12 steps after its key, by how slow the connection is.
After ten seconds of silence the other player counts as gone.

**In Rounds** each player plans six orders of half a second. One packet of 12 bytes carries them, and three seconds of battle follow. Nothing is sent while somebody thinks.

## The Airtime

**Airtime** is how long a radio sends. The rules of each [region](07-messages.md) limit it, and others use the same channel. A live game needs at least 15 packets a second from each player. Over LoRa that would fill the channel, and in Europe it is far
over the limit of 10% of an hour. So there is no live game over the radio, and the rounds have a pace that keeps even an hour without a break inside the limit:

| Radio | Region | Power | A Plan | The Answer to One | Pace | Most of an Hour |
| --- | --- | --- | --- | --- | --- | --- |
| LoRa | Europe | 22 dBm | 70 ms | 52 ms | 1.8 s | 10% |
| LoRa | North America | 11 dBm | 54 ms | 39 ms | 0.6 s | 25% |
| LoRa | Australia · New Zealand | 14 · 22 dBm | 54 ms | 39 ms | 0.6 s | 25% |
| Sub-GHz | Europe | 6 dBm | 344 ms | 203 ms | 8.2 s | 10% |
| Sub-GHz | North America | -8 dBm | 344 ms | 203 ms | 3.3 s | 25% |
| Sub-GHz | Australia, New Zealand | 8 dBm | 344 ms | 203 ms | 3.3 s | 25% |

- **The pace is computed,** not typed in: it is the airtime of a plan and an answer, with every second one sent again, divided by the share of the hour. A test plays an hour at that pace in every region.
- **The 25% is our own limit,** where the region has none. A game goes on for longer than a conversation, and the channel belongs to others too.
- **The power is that of private channels** in Messages. Where it rests on an estimate, [Messages](../../../apps/messages/README.md#what-the-certificates-cover) says so, and which measurement would allow more.

**Messages does the sending.** The game starts `qubix-messages --relay` and talks to it over a pipe. So everything that holds for a text holds for a plan: the region that the user has confirmed, the power, the record of the airtime, waiting
for a clear channel, and the answer. The game has no code for a radio. Infrared has the same `--relay`.

## Decisions

| Choice | Why |
| --- | --- |
| The slow connections play in rounds. | The radio may send so little that a live game would jump. Planning in turns is a good game of its own, and not a bad copy of the other. |
| A row of the list says `Live` or `In Rounds`. | You know before you choose. |
| Nothing is sent before somebody asks to join. A host only listens. | A host that waits for an hour uses no airtime. |
| Over the radio the host shows a code of six digits. | Two games nearby don't meet. It is no secret: six digits are quickly tried out. |
| A round has six orders of half a second. | A tank gets around one corner in it. Longer plans miss, and shorter ones cost more airtime. |
| Squares show the way of your own plan. The other tank's plan stays hidden. | You see what you typed, and still have to guess. |
| An order to fire fires once. | Otherwise a plan would be over before the second shot counts. |
| The host's map and mode count. | One of the two has to decide. |
| The game ends when one of the two opens another app. | The system pauses an app behind another one, and the other player would wait for nothing. It would also leave the radio on. |
| A device of Tailscale is in the list even if nobody hosts there. | To ask each one would call devices that have nothing to do with the game. |
| Packets over your own network aren't encrypted. | They hold orders for a tank. Tailscale and Bluetooth encrypt them anyway. |
| The other player sees the host name of the device. | It is the name that the network shows as well. |

## How It Works

[The README of the program](../../../apps/tank-battle/README.md#two-devices) explains the files, the packets, and how to add a connection.

## Tested

| What | How It Was Tested |
| --- | --- |
| The Battle on Both Sides | Two games play each other over a made-up connection that is slow, loses packets and brings them twice or late. Both end in the same battle. |
| The Network | A device and a computer played a duel over Wi-Fi, and showed the same battle (Dec 26, 2026). The host was found in the list, and by its address. |
| Tailscale | A computer listed its devices. Nobody has played over it. |
| Bluetooth | On the device the host waits, for paired devices only. **Two devices haven't been tried.** |
| LoRa and Sub-GHz | Rounds were played through Messages with its simulated radio, over LoRa in Europe and North America and over Sub-GHz in Australia. |
| A Real LoRa Cap | The game refuses to send without a confirmed region. With one, a single packet went out at 11 dBm in North America. It took 0.2 s with its repeats, and nobody answered. **Two caps haven't been tried,** and neither has the CC1101 cap. |
| Infrared | Rounds were played through Infrared with simulated light. **Nothing was sent with the real one.** |

[Hardware Tests](../6-hardware-tests.md#20-tank-battle-for-two) has the steps for two devices.

**Next:** [The Hardware](../5-hardware.md) · **Back:** [Games and Demos](23-games.md)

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
After ten seconds of silence the other player counts as gone. When this device itself can't send for five seconds, the game ends with that reason.

**In Rounds** each player plans six orders of half a second. One packet of 12 bytes carries them, and three seconds of battle follow. Nothing is sent while somebody thinks.
A device plays a round only when it has both plans and knows that its own has arrived. So nobody goes on alone.

**The time for a plan** starts on each side by itself. Whoever still plans when the other plan is there has 120 seconds, and a plan from the last moment has 20 more to arrive. The one who waits stays for 150, until no plan can come any more.

**Another game** has the next number, also from 65535 to 0, and only the next one can replace a game. The guest's question names the last game that it knows. So a packet that comes late or twice never brings an earlier game back, and starts none. In rounds the host sends its plan only when the
guest has the word about the new game. Messages answers for that packet, and over infrared the guest does. The host repeats the word over infrared for about 20 seconds, and over the radio only when the player presses Enter. All of it waits for the pace.

**The version** is in the first byte of each packet. A host that hears a question of another version answers with a packet of its own, and both screens say that the versions differ.

**The end** lets go of the connection at once, also while the last screen is still open: the socket closes, and the program with the radio or the light ends. Whoever leaves says so in a last packet. That packet keeps all rules of the radio, so it may not go out.
So whoever waits for a plan sees how long that can still take, and gives up after two and a half minutes.

**The clocks** may differ by ten minutes over the radio, as for every text of a private channel. Messages answers a packet beyond that, but tells the game only that it came. The player there reads that the clocks differ.

## The Airtime

**Airtime** is how long a radio sends. The rules of each [region](07-messages.md) limit it, and others use the same channel. A live game needs at least 15 packets a second from each player. Over LoRa that would fill the channel, and in Europe it is far
over the limit of 10% of an hour. So there is no live game over the radio, and the rounds have a pace. It aims at a share of an hour, also when somebody plays without a break:

| Radio | Region | Power | A Plan | The Answer to One | Pace | Share It Aims At |
| --- | --- | --- | --- | --- | --- | --- |
| LoRa | Europe | 22 dBm | 70 ms | 52 ms | 1.8 s | 10% |
| LoRa | North America | 11 dBm | 54 ms | 39 ms | 0.6 s | 25% |
| LoRa | Australia · New Zealand | 14 · 22 dBm | 54 ms | 39 ms | 0.6 s | 25% |
| Sub-GHz | Europe | 6 dBm | 344 ms | 203 ms | 8.2 s | 10% |
| Sub-GHz | North America | -8 dBm | 344 ms | 203 ms | 3.3 s | 25% |
| Sub-GHz | Australia, New Zealand | 8 dBm | 344 ms | 203 ms | 3.3 s | 25% |

- **The pace is computed,** not typed in: it is the airtime of the longest packet and an answer, with every second one sent again, divided by the share of the hour. The longest packet has 18 bytes, and a plan has 12. A test checks the pace of every region.
- **The share is an aim, and no limit.** A packet is sent up to four times. When nearly everything is lost, a game sends more than the pace assumes, but less than a third of an hour. A test plays such an hour.
- **The limit of the region always holds.** Messages counts every copy and every answer before it goes out, and sends nothing beyond the limit. In Europe that is the 10% in the table.
- **The 25% is our own choice,** where the region has no limit. A game goes on for longer than a conversation, and the channel belongs to others too.
- **The pace isn't the time that you wait.** A busy channel and lost packets make that longer, and the round before it has to be played too.
- **The power is that of private channels** in Messages. Where it rests on an estimate, [Messages](../../../apps/messages/README.md#what-the-certificates-cover) says so, and which measurement would allow more.

**Messages does the sending.** The game starts `qubix-messages --relay` and talks to it over a pipe. So everything that holds for a text holds for a plan: the region that the user has confirmed, the power, the record of the airtime, waiting
for a clear channel, and the answer. The game has no code for a radio. Infrared has the same `--relay`.

| Line | From | What It Says |
| --- | --- | --- |
| `join <name> <password>` | The Game | It names the private channel. Only Messages needs it. |
| `send <packet>` | The Game | It asks for a packet, written in base64. |
| `ready <values>` | The Program | It can send. Messages adds the region, the power and the pace. |
| `sent`, `delivered` | The Program | The last packet went out, or has arrived. |
| `failed <why>` | The Program | `early` and `busy` are only for now. `answer` and `airtime` stand for a packet that is lost. With any other word, such as `light` or `radio`, this device can't send. |
| `heard <packet>` | The Program | A packet of the other player has come. |
| `old` | The Program | A packet has come whose time is more than ten minutes away from the clock here. |
| `problem <sentence>` | The Program | It can't go on, and ends. |

**A goodbye** is a `send` right before the pipe closes. If it is too early for the pace, the program keeps it for up to 2.5 seconds, and lets go of the radio after that in any case. Over LoRa that is nearly always enough. Over Sub-GHz it isn't when a plan went out just before.

## Decisions

| Choice | Why |
| --- | --- |
| F X Z C steer, and Space, Enter, L and K fire. W A S D steer too. | Two hands hold the device. The keys to steer lie under the left thumb and those to fire under the right one, so nobody drives and fires with one hand. The arrows are printed on F X Z C, and every other app uses them. |
| No setting chooses the keys. | All of them always work, so there is nothing to choose, to save or to explain. The keys stay on the device, as only orders travel. |
| In a plan Enter sends, and doesn't fire. | Enter ends an input everywhere else. A plan takes time, so nobody needs two keys to fire. |
| An Enter in the first half second of a card counts for nothing. | It was still meant for the gun. Otherwise it would leave the game, or start the next one before you see the result. |
| A round waits until the other side has the plan. | Otherwise a device would play a round alone when the other player has gone. The wait is short: the answer to a packet comes at once. |
| The slow connections play in rounds. | The radio may send so little that a live game would jump. Planning in turns is a good game of its own, and not a bad copy of the other. |
| A row of the list says `Live` or `In Rounds`. | You know before you choose. |
| Nothing is sent before somebody asks to join. A host only listens. | A host that waits for an hour uses no airtime. |
| Over the radio the host shows a code of six digits. | Two games nearby don't meet. It is no secret: six digits are quickly tried out. |
| A round has six orders of half a second. | A tank gets around one corner in it. Longer plans miss, and shorter ones cost more airtime. |
| Squares show the way of your own plan. The other tank's plan stays hidden. | You see what you typed, and still have to guess. |
| An order to fire fires once. | Otherwise a plan would be over before the second shot counts. |
| The host's map and mode count. | One of the two has to decide. |
| Nobody has longer than two minutes for a plan, and the screen says so. | The word that somebody has left can't be certain: the radio has to keep its pace, and light can miss. More packets to ask for a sign of life would cost airtime. |
| A packet with a wrong time is still dropped. | Otherwise somebody could record a packet and send it again. The game says why, and the players set the clocks. |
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
| The End of the Time and the Next Game | Contact was lost before and after the last moment for a plan, with and without the goodbye, over made-up connections. Both sides ended without a step alone. The word about the next game was lost, and old packets came again, also where the numbers start over. |
| Leaving | Somebody left 0.2 s after a packet, through the simulated radio and light. The other player read it over infrared, and over LoRa in Europe and North America. Over Sub-GHz in Australia the word didn't go out so soon, but it did two seconds after a packet. Without that word the wait ends after two and a half minutes, which a test checks without a radio. |
| The Network | A device and a computer played a duel over Wi-Fi, and showed the same battle (Dec 26, 2026). The host was found in the list, and by its address. |
| Tailscale | A computer listed its devices. Nobody has played over it. |
| Bluetooth | On the device the host waits, for paired devices only. **Two devices haven't been tried.** |
| LoRa and Sub-GHz | Rounds were played through Messages with its simulated radio, over LoRa in Europe and North America and over Sub-GHz in Australia. |
| A Real LoRa Cap | The game refuses to send without a confirmed region. With one, a single packet went out at 11 dBm in North America. It took 0.2 s with its repeats, and nobody answered. **Two caps haven't been tried,** and neither has the CC1101 cap. |
| Infrared | Rounds were played through Infrared with simulated light. **Nothing was sent with the real one.** |

[Hardware Tests](../6-hardware-tests.md#20-tank-battle-for-two) has the steps for two devices.

**Next:** [The Hardware](../5-hardware.md) · **Back:** [Games and Demos](23-games.md)

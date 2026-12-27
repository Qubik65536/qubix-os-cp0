# Tank Battle for Two

Two people play [Tank Battle](25-games.md#tank-battle) together, each on a device of their own. In a **Duel** the first with five points wins. In **Co-op** both keep the base safe from the waves.

| The Host's Code | Planning a Round |
| --- | --- |
| ![The host waits for the other player and shows a code of six digits.](../../pictures/tank-battle-code.png) | ![Four of six orders are planned, and orange squares show the way of the tank.](../../pictures/tank-battle-rounds.png) |

## Which Connection

| Connection | How You Play | What You Need |
| --- | --- | --- |
| **Network** | Live | Both devices are in the same network, or both use [Tailscale](20-tailscale.md). |
| **Bluetooth** | Live | Both devices are paired, and in the same room. |
| **LoRa or Sub-GHz** | In Rounds | Both have the LoRa Cap (`Cap-LoRa-1262`), or both have the CC1101 Cap (`Cap-CC1101`). The two kinds can't hear each other. |
| **Infrared** | In Rounds | Both point at each other, close by. You need no cap. |

**Live** means that both drive at the same time, as in the game for one. **In Rounds** you both plan three seconds at a time, and then watch what happens. These connections carry too little for a live game.

**Only the network was tried with two running games so far.** The others were tried with a simulation in place of the radio, and not between two real devices.

## Start a Game

1. In Tank Battle choose the map, then **Two Devices**, and then the same connection on both devices.
2. One of you is the **host** and chooses **Host a Game**, with **Duel** or **Co-op** beside it. The host's map counts.
3. The other one joins, as below. The battle starts by itself.

| Connection | How to Join |
| --- | --- |
| Network | Choose the host's name in the list. If it isn't there, choose **Join by Address** and type the address that the host shows. The host shows its address at once, and its name a moment later. |
| Tailscale | Choose the device with the mark `Tailscale`, or type its name or its address, such as `100.101.0.7`. |
| Bluetooth | Choose the device with the mark `Paired`. [Pair the two](#pair-the-two-devices) first. |
| LoRa or Sub-GHz | Choose **Join a Game** and type the six digits that the host shows. |
| Infrared | Choose **Join a Game**, and point the devices at each other. |

**Don't go to another app.** That ends the game for both. Esc asks before it does.

### Leave a Game

Press **Esc**, and then **Enter**. Enter also fires in a live game, so for the first half second it doesn't leave. Over the network and Bluetooth the other player sees it at once, or after ten seconds at most.

**In rounds the other player may see it later.** The radio may have to be silent just then, and light can miss. Whoever waits for a plan sees how long that can still take. After two and a half minutes the game ends by itself, and Esc leaves it at any time.

### Pair the Two Devices

1. On one device open **Settings**, **Wireless** and then **Bluetooth Devices**. Press **C** on **Visible to Others**. It lasts three minutes.
2. On the other device open the same page, wait until the first one is in the list, and press **Enter** on it.
3. Check on both that the number is the same, and say yes.
4. It may then say `It has nothing that works here.` This is about headphones and the like, and the two are paired all the same.

You do this once. [Settings](../5-settings.md#pair-a-bluetooth-device) says more about pairing.

## Play Live

The keys are those of [the game for one](25-games.md#tank-battle): steer with **W A S D** under the left thumb, and fire with **Space** or **Enter** under the right one. **P** doesn't pause here, as the other player can't be stopped.

## Play in Rounds

Plan six orders. Each takes half a second. Squares on the field show where your tank will go, if nothing is in its way.

| Key | What It Does |
| --- | --- |
| **W A S D** or **F X Z C** | Add an order to drive. |
| **Space**, **L** or **K** | Fire with the last order. Press it again to fire no longer. |
| **E** | Add an order to stand still. |
| **Backspace**, Shown as `del` | Take the last order back. |
| **Enter** | Send the plan. You don't have to use all six. |

When both devices have both plans, they show the same three seconds. **When the other plan is there before yours, you have two minutes** to send your own. After that the game ends, on both devices.

### Play Again

At the end press **Enter**. One of you is enough, and the next game starts on both devices. In rounds the host may read `No answer. Enter tries again.` when the other device didn't hear it. Then go closer, and press Enter.

## Over the Radio

- **Read [Before It Sends](15-messages.md#before-it-sends) first.** The game sends like a private channel of Messages, and also answers by itself. Nobody has tested that near a person. As a precaution put both devices on a table, and keep your head and body at least 20 cm away from the antenna. That distance isn't tested, and nobody knows a safe one for hands on the keys.
- **Turn the device off before you put a cap on,** and use the same cap on both devices: the LoRa Cap (`Cap-LoRa-1262`) or the CC1101 Cap (`Cap-CC1101`).
- **Use only the antenna that came with the cap,** and [the one for your region](15-messages.md#connect-the-cap). Never use the LoRa Cap without it: it can break.
- **Check whether you may send with the cap where you are.** That Messages has your region is no permission. If you aren't sure, play over the network, Bluetooth or infrared.
- **Then open [Messages](15-messages.md) once** after you turned the device on, and say there which region you are in. Until then the game sends nothing.
- **The game sends as rarely as the rules demand.** It shares the time on the air with your messages. When it says `The radio may send in 5 s.`, your plan goes out by itself.

| Radio | Time Between Two Plans at Least |
| --- | --- |
| LoRa in Europe | 2 Seconds |
| LoRa Elsewhere | 1 Second |
| Sub-GHz in Europe | 8 Seconds |
| Sub-GHz Elsewhere | 3 Seconds |

It takes longer when others use the channel, or when a plan has to be sent again.

- **Set the clocks of both devices.** They may differ by up to ten minutes. Otherwise a plan looks like an old one that somebody sends again, and is dropped. [Set the Clock](../5-settings.md#set-the-clock) says how.
- **The code isn't a secret.** It only keeps games apart. Others with a receiver can follow a game over the radio.

## Over Infrared

Infrared is light, as from a remote control. It doesn't go through walls, hands or pockets.

- **Stay close,** about a metre apart at first, and point the devices at each other. How far it really goes wasn't measured yet.
- **Avoid bright sunlight.** It blinds the receiver.
- **Turn both a little** when a plan doesn't arrive. The game sends it again and again for a while.
- **Only two devices** should play in one room, since every device sees the light of all others.

## When It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Nobody has answered. Is a game hosted there?` | Press Enter to ask again. The host must still wait on its screen. |
| `Nobody has answered. Is a game hosted there, with the same cap as here?` | Check that both devices have the LoRa Cap, or both the CC1101 Cap. Then press Enter to ask again. |
| `The other device has another version of the game.` | [Update Qubix OS](../1-install.md#update) on both devices. |
| `Turn the device off and put on the LoRa Cap (Cap-LoRa-1262) or the CC1101 Cap (Cap-CC1101).` | No cap answers. Do what the screen says. If a cap is on, push it on firmly. When only one cap is named, see [Messages](15-messages.md#when-it-doesnt-work). |
| `The radio stopped.` | Leave the game and start it again. If it stops once more, turn the device off, push the cap on firmly, and start again. |
| `The host heard you, but no game began. Look at its screen.` | The host says why, such as a wrong clock. If it says nothing, go closer and press Enter. |
| `The clocks differ by more than 10 minutes. Set both in Settings.` | [Set the clock](../5-settings.md#set-the-clock) of both devices, and start again. The device that shows this isn't always the one with the wrong clock. |
| `Waiting for 80 s more at most.` | The other player is still planning, or has left. You can wait, or leave with Esc. |
| `No plan came in time. The other player may have left.` | Start a new game. |
| `The other player waited for 2 minutes, and no plan came from you.` | Start a new game, and send each plan within two minutes. You may leave orders out. |
| `Your plan didn't arrive in time.` | Go closer or point better, and start a new game. |
| `This device has no way to the other one.` | Connect to a network in Settings. Then start a new game. |
| `This device can't send to that address`, and a Reason | Check the address that you typed. |
| `0 is no port.` | Leave out the `:0` at the end of the address. The game finds the port itself. |
| The host isn't in the list. | Some networks, such as those for guests, keep devices apart. Try **Join by Address**, or Tailscale. |
| `The other player is gone.` | Nothing came for ten seconds. Go closer together, and start a new game. |
| `No answer. Enter tries again.` | The plan, or the word about the next game, didn't arrive. Go closer or point better, and press Enter. |
| `No airtime is left in this hour.` | The region allows only so much sending in an hour. Play later, or over the network. |
| `This device can't send infrared light. Try it in the app Infrared.` | Your own device has the problem, not the other one. [Infrared](10-infrared.md) says what is missing. |
| `The two games no longer agree.` | This is a fault. Start a new game, and please [report it](https://github.com/Qubik65536/qubix-os-cp0/issues). |

**Who can see it?** Over your own network the game isn't encrypted, so others there could follow it. Tailscale and Bluetooth encrypt everything. The other player sees the name of your device.

**Next:** [Troubleshooting](../7-troubleshooting.md) · **Back:** [Games and Demos](25-games.md)

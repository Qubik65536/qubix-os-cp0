# Messages

Messages sends short texts and voice between devices, over the LoRa cap or the CC1101 cap. The public channel works with the official chat apps, and
private ones have a password. [Source](../../../apps/messages) · [How to Use It](../../1-using-qubix-os/6-apps/15-messages.md)

| Chat | Talk | A Text Arrives in Talk |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![The user is talking with 4.0 s left, and ten bars show how loud it was.](../../pictures/messages-radio.png) | ![A new text from the peer stands below the radio status, with the time left.](../../pictures/messages-incoming.png) |

| Public over LoRa | Public over Sub-GHz | Your Name |
| --- | --- | --- |
| ![A text from Ada, one from a peer without a name, and one of the user, marked Sent.](../../pictures/messages-public.png) | ![The same over Sub-GHz, where the text of the user is marked OK.](../../pictures/messages-sub-ghz.png) | ![A field with the name Grace, and what others see.](../../pictures/messages-name.png) |

| Channels | Add a Channel | Region |
| --- | --- | --- |
| ![Channels lists Public, Friends with a code, Family with a new text, Add a Channel, Your Name and Region.](../../pictures/messages-channels.png) | ![The form has a name and a password that shows as stars.](../../pictures/messages-add-channel.png) | ![Region lists North America, Europe and Australia with their limits.](../../pictures/messages-region.png) |

**Nobody has sent with a real cap yet.** Both drivers can do it, and were tested with made-up chips. Everything below works with a simulated radio.

## What It Does Now

- **The radio** is that of the cap that is plugged in. Every title names it: `LoRa` or `Sub-GHz`. Without a cap it says `Messages`.
- **Chat** shows the last five lines of the conversation. `24/120 B` counts the bytes of the text that you write. A Chinese character takes three.
- **A text** is acknowledged, except in Public over LoRa. Without an answer it is sent again, up to four times in all, and it shows only once on the other side. Up to 8 texts wait
  while the channel is busy.
- **Talk** shows who talks, the time left, and the airtime left. A text that arrives there shows for 5 seconds, with a bar for the time. A newer one
  replaces it. All stay in Chat.
- **A turn** ends on release, after 6 seconds, on Tab, and when the app leaves the front. After the limit, Space must come up before the next one.
- It goes on receiving behind other apps.
- **The draft** stays when you change between Chat and Talk. It takes Pinyin; while you spell a word, Enter, Esc and Tab belong to the word.
- **Channels:** Public is open to anyone, also with an official app. A private channel has a name and a password, and only who has both can read it,
  hear it or send in it. Speech plays only in the channel in use, and a text of another one is counted in the list.
- **Your Name** stands in front of your texts for everyone else. It is optional.
- **Voice** works in private channels over LoRa. Elsewhere Talk says what it needs.
- **Region** decides the frequency, the power and the airtime: no limit in North America and Australia. Europe allows 360 seconds in any hour over LoRa, and
  36 over Sub-GHz. The first text or
  turn asks for it.

| Listening | Without the Codec |
| --- | --- |
| ![Talk plays the peer. It shows 2 lost packets and the loudness of the turn so far.](../../pictures/messages-listening.png) | ![Voice needs codec2, and sudo apt install codec2 stands beside Voice.](../../pictures/messages-no-codec.png) |

## Who Receives What

**LoRa is a way of sending, not a frequency.** It is like FM: two FM radios only hear the same station when they are tuned to the same number. The law of
each country decides which frequencies are free, for example 902 to 928 MHz in North America and 863 to 870 MHz in Europe. A LoRa receiver must also
have the same width, spreading factor and sync word as the sender, or it hears only noise.

**The official apps** are the two chat apps that M5Stack made for the caps. No other app is meant by the name on this page:

| Cap | Tile in the Stock Launcher | Source Code | Works with Public from |
| --- | --- | --- | --- |
| LoRa | **LoRa** | [Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) | 1.0.3 |
| CC1101 | **SubG Chat** | [Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) | 1.0.2 |

The stock launcher once had a LoRa page of its own. It has been off since version 0.6.90, and its tile **LoRa** opens the app above.

So Public uses exactly what these apps use, and private channels have settings of their own:

| North America | Public over LoRa | Private over LoRa | All over Sub-GHz |
| --- | --- | --- | --- |
| Frequency | 912.5 MHz | 915.0 MHz | 915.0 MHz |
| Signal | 125 kHz, SF12 | 500 kHz, SF8 | 2-FSK, 2,400 bit/s |
| Sync Word, a Mark at the Start of Each Packet | 0x34 | 0x12 | 0x12AD |
| A Text of 20 Letters Takes | 1.7 s | 0.05 s | 0.15 s, and 0.3 s in a Private Channel |
| Voice | No | Yes | No |

A private **channel** is only a name and a password. There is no server and no list of members: whoever types the same two gets the same key. A device
with Messages tries its own keys on each packet. If none fits, it drops the packet and shows nothing, not even that there was one.

| Who Listens, with the Same Kind of Cap | A Text in Public | A Text in a Private Channel |
| --- | --- | --- |
| Messages, in the Channel | It shows the text. | It shows the text. |
| Messages, not in the Channel | It shows the text. | It shows nothing. |
| The Official App, Set to the Same Region or Frequency | It shows the text and the name. | It shows nothing. |
| The Official App in Version 1.0.1, and the Old LoRa Page of the Stock Launcher | They only know 868.0 MHz. That fits SubG Chat in Europe, and nothing else. | They show nothing. |

LoRa needs version 1.0.3 for its regions, and SubG Chat 1.0.2 for its list of frequencies.

**How we know this:** Everything about the official apps was read in their source code, and their code was run against ours.
[Where This Comes From](../../../apps/messages/README.md#where-this-comes-from) names the file and the lines for each fact, and says what nobody has tried yet.
The private channels are our own design, and no other app has them.

## Decisions

**Public and the two radios** (Dec 22, 2026). The owner asked that Public works with the official apps, and that Sub-GHz has both kinds of channel:

| Choice | Why |
| --- | --- |
| Public speaks the format of the official apps, and gave up voice for that. | Those apps can't change for us. Their LoRa settings need more than 2 s to send 0.16 s of speech. |
| Private channels over LoRa keep their fast settings. | They carry live speech, and official apps hear nothing at all of them. |
| Over LoRa the radio hears either Public or the private channels: those of the channel in use. A notice says what is paused. | The chip can only have one set of settings. Looking at both in turn would lose the start of speech. |
| A text on its way keeps the radio until it is done, also when the user has changed the channel. | It would never get its answer otherwise. |
| Over Sub-GHz everything has the same settings. | All channels are then heard at once, and the slow signal has no room for speech anyway. |
| A private packet over Sub-GHz begins like a text with the number zero. | The official app drops it as damaged. Any other start would show as a text of strange letters. |
| One app has both radios and finds the cap by itself. | You can only plug in one cap. The keys and channels are the same. |
| Texts in Public over LoRa end with `Sent`, not `OK`. | The official app doesn't answer, so `OK` would be a guess. |
| Your name is that of the user on the device until you change it. It also goes into private channels. | Others see at once who writes, and there is nothing to set up. The owner chose this. |
| A cleared name stays cleared. | Without a name nobody in Public learns who you are. |
| In North America Public sends with -4 dBm over LoRa, and -6 dBm over Sub-GHz. | A signal narrower than 500 kHz may not be stronger there. [The README](../../../apps/messages/README.md#regions) has the rules. |

**Channels and regions** (Dec 22, 2026):

| Choice | Why |
| --- | --- |
| Messages opens in the channel used last. Esc goes from Talk to Chat, from there to the channels, and then out. | Chat programs on a phone work like this. Chat still opens at once, and no new key has to be learned. |
| To make a channel and to join it is the same form: a name and a password. | Without a server nobody can say whether a channel exists. |
| Each private channel shows a code of four digits. | A wrong password can't be noticed over the air. Two people compare the code. |
| Every private channel has a password, of 8 characters at least. | A channel that only hides would look private. |
| The key is kept, not the password. | A lost device then doesn't show a password that is used elsewhere too. |
| **Every title starts with the radio,** such as `LoRa / Friends` and `LoRa Talk / Friends` (asked for by the owner). | LoRa and Sub-GHz devices can't hear each other, so you must see which one you use. |
| The page for speech is called Talk. | Radio is another app. |
| The title always names the channel. | You see who can read a text before you send it. |
| Old packets are marked and not refused. | A device without a network may have a wrong clock, and a lost text would be worse. |
| Leaving a channel asks first and forgets its texts. | Only the password brings it back. |
| The region is asked for when it is first needed. | Whoever only looks isn't stopped, and nothing is sent by a rule that doesn't apply. |
| The region decides the settings of the radio, and there is no page for them. | Two devices must have the same ones, and only some are legal. |
| In North America the channel is 500 kHz wide, with SF8. | Only a wide channel may send without a limit. SF8 gets back the reach that the width costs. |
| In Europe it is 869.525 MHz with 125 kHz and SF6. | This band allows 360 s an hour instead of 36 s. A width of 250 kHz would fill it to its edge. |

**Texts and airtime:**

| Choice | Why |
| --- | --- |
| A text that arrives in Talk never takes the keys, and leaves the status visible. | It must not interrupt someone who talks. |
| A channel without voice refuses to talk and says what voice needs. Texts still go. | Speech can't wait, a text can. |
| Airtime counts by the minute, until the whole minute is an hour old. | No hour then holds more than the region allows. The wait can be 61 minutes. |

**Voice** (Dec 22, 2026):

| Choice | Why |
| --- | --- |
| Voice uses Codec 2 at 1,300 bit/s, through the programs `c2enc` and `c2dec` of Debian's package `codec2`. | It is made for speech at this rate, and Debian 13 has it for arm64: 0.5 MB, with a library of 16.5 MB. Qubix only starts the programs and holds none of their code, which has the licence LGPL-2.1. A codec of our own would take months. |
| Without the package, Talk shows the command that installs it. A missing microphone is named in the same place. | Texts work without both. |
| The microphone runs while Talk is in front. What it hears before Space goes down is dropped at once. Before a region is chosen, it doesn't start. | It needs about 0.3 s to start, and begins with a click. |
| Whoever sends first has the channel, which is after 0.2 s of speech. | Two people who press Space within that time talk over each other, as on any two-way radio. |
| A packet that finds the channel busy waits for 160 ms and is then dropped: `1 Lost`. | Later it would come too late. |
| On release, silence fills the last packet, which carries a mark. If the mark is lost, the turn ends after 0.6 s. | The end is clear to both. |
| A gap keeps its length: the last sound fades out, then it is silent. If everything is late from then on, the rest moves back. | Nothing is lost only because the other side stalled. |
| A turn sounds wherever Messages runs, also behind another app, and isn't kept. Space silences it. | It is like a two-way radio on a desk. |
| Texts wait while someone talks. | A text takes most of the pause between two packets. |
| The bars show how loud the turn is, 200 ms each. | A row of low bars means that the microphone hears nothing. |

## How It Works

[The README of the program](../../../apps/messages/README.md) explains the packets, the codec, the encryption, the regions and the driver.

## Tested

- It was tested **headless**, without a screen, with loss, late packets and a busy channel. Most tests have a stand-in for the codec; one uses the real programs where they are
  installed.
- **In a container** with Debian 13 for arm64, with the real codec and a stand-in for the sound card. The sound had no gaps. A minute of speech took under 0.1 s to encode, and
  as long to decode, on a laptop, with 2 MB of memory.
- **On the device**, with the simulated radio, a turn of the peer played without a gap, and one from the microphone came back.
- **Private channels** were tested between two simulated devices, with the right password, a wrong one and none. Packets were changed bit by bit, and sent again.
- **The CC1101** was tested with a made-up chip: long packets in parts, slow and damaged packets, and one that fails for a moment.
- **The official formats** were compared with the code of the official apps, as above. No official app has received a text from us over the air yet.
- Listening to speech on the device, the caps, and two devices **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Hearing Public and private channels over LoRa in turn, sending a position, a volume of its own, and choosing the microphone aren't built.

**Next:** [Listener](08-listener.md) · **Back:** [The Design of the Apps](README.md)

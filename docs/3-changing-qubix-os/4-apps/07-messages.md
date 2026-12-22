# Messages

Messages sends short texts and voice between devices over LoRa radio, in a public channel or in private ones. [Source](../../../apps/messages) · [How to Use It](../../1-using-qubix-os/6-apps/15-messages.md)

| Chat | Talk | A Text Arrives in Talk |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![The user is talking with 4.0 s left, and ten bars show how loud it was.](../../pictures/messages-radio.png) | ![A new text from the peer stands below the radio status, with the time left.](../../pictures/messages-incoming.png) |

| Channels | Add a Channel | Region |
| --- | --- | --- |
| ![Channels lists Public, Friends with a code, Family with a new text, Add a Channel and Region.](../../pictures/messages-channels.png) | ![The form has a name and a password that shows as stars.](../../pictures/messages-add-channel.png) | ![Region lists North America, Europe and Australia with their limits.](../../pictures/messages-region.png) |

**Nobody has sent with a real cap yet.** The driver can do it, and was tested with a made-up chip. Everything below works with a simulated radio.

## What It Does Now

- **Chat** shows the last five lines of the conversation. `24/120 B` counts the bytes of the text that you write. A Chinese character takes three.
- **A text** is acknowledged. Without an answer it is sent again, up to four times in all, and it shows only once on the other side. Up to 8 texts wait
  while the channel is busy.
- **Talk** shows who talks, the time left, and the airtime left. A text that arrives there shows for 5 seconds, with a bar for the time. A newer one
  replaces it. All stay in Chat.
- **A turn** ends on release, after 6 seconds, on Tab, and when the app leaves the front. After the limit, Space must come up before the next one.
- It goes on receiving behind other apps.
- **The draft** stays when you change between Chat and Talk. It takes Pinyin; while you spell a word, Enter, Esc and Tab belong to the word.
- **Channels:** Public is open to anyone. A private channel has a name and a password, and only who has both can read it, hear it or send in it. All
  channels receive at once. Speech plays only in the channel in use, and a text of another one is counted in the list.
- **Region** decides the frequency and the airtime: no limit in North America and Australia, and 360 seconds in any hour in Europe. The first text or
  turn asks for it.

| Listening | Without the Codec |
| --- | --- |
| ![Talk plays the peer. It shows 2 lost packets and the loudness of the turn so far.](../../pictures/messages-listening.png) | ![Voice needs codec2, and sudo apt install codec2 stands beside Voice.](../../pictures/messages-no-codec.png) |

## Who Receives What

A **channel** is only a name and a password. There is no server and no list of members: whoever types the same two gets the same key.

1. You send a text in Friends. The app locks it with the key of Friends and sends it on the frequency of your region.
2. Every device with Messages and the same region receives the packet. It tries its own keys, one after the other.
3. The key of Friends fits only for members. They see the text, and their Messages confirms it.
4. For everyone else no key fits. Their Messages drops the packet and shows nothing, not even that there was one.

| Who Listens | A Text in Public | A Text in a Private Channel |
| --- | --- | --- |
| Messages, in the Channel | It shows the text. | It shows the text. |
| Messages, not in the Channel | It shows the text. | It shows nothing. |
| The LoRa Page of the Stock Launcher | It receives nothing. | It receives nothing. |
| Another LoRa Program with Exactly Our Settings | It sees some bytes and the readable text. | It sees unreadable bytes. |
| A Device with the CC1101 Cap | It can't receive LoRa. | It can't receive LoRa. |

The stock launcher receives nothing because a LoRa radio only hears what has its own settings. All four differ:

| | Stock Launcher | Messages in North America |
| --- | --- | --- |
| Frequency | 868.0 MHz | 915.0 MHz |
| Width | 125 kHz | 500 kHz |
| Spreading Factor | 12 | 8 |
| Sync Word, a Mark at the Start of Each Packet | 0x34 | 0x12 |

So neither gets extra messages from the other, and the two can't talk to each other. The settings of the stock launcher were read in its source on Dec 22, 2026.
Other official apps for LoRa weren't checked.

## Decisions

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
| Settings that are too slow for voice refuse to talk and say why. Texts still go. | Speech can't wait, a text can. |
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
- Listening to speech on the device, the cap, and two devices **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Names for the people in a channel, sending a position, a volume of its own, and choosing the microphone aren't built.

**Next:** [Listener](08-listener.md) · **Back:** [The Design of the Apps](README.md)

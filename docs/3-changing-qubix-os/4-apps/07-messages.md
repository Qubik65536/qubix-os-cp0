# Messages

Messages sends short texts and voice between two devices over LoRa radio. [Source](../../../apps/messages) · [How to Use It](../../1-using-qubix-os/6-apps/15-messages.md)

| Chat | Radio | A Text Arrives in Radio |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![The user is talking with 4.0 s left, and ten bars show how loud it was.](../../pictures/messages-radio.png) | ![A new text from the peer stands below the radio status, with the time left.](../../pictures/messages-incoming.png) |

**It can't send with the LoRa cap yet.** The driver of the cap only listens, until the radio rules of a region are verified:
`Not sent: region unverified`. Everything below works with a simulated radio.

## What It Does Now

- **Chat** shows the last five lines of the conversation. `24/120 B` counts the bytes of the text that you write. A Chinese character takes three.
- **A text** is acknowledged. Without an answer it is sent again, up to four times in all, and it shows only once on the other side. Up to 8 texts wait
  while the channel is busy.
- **Radio** shows who talks, the time left, and the airtime left. A text that arrives there shows for 5 seconds, with a bar for the time. A newer one
  replaces it. All stay in Chat.
- **A turn** ends on release, after 6 seconds, on Tab, and when the app leaves the front. After the limit, Space must come up before the next one.
- It goes on receiving behind other apps.
- **The draft** stays when you change between Chat and Radio. It takes Pinyin; while you spell a word, Enter, Esc and Tab belong to the word.
- **Airtime** is limited by the region. `eu868` allows 36 seconds in any hour. `us915` has no limit for an hour, but one of 400 ms for each packet; a longer text stays
  a draft with `Too long at SF9 125 kHz`.

| Listening | Without the Codec |
| --- | --- |
| ![Radio plays the peer. It shows 2 lost packets and the loudness of the turn so far.](../../pictures/messages-listening.png) | ![Voice needs codec2, and sudo apt install codec2 stands beside Voice.](../../pictures/messages-no-codec.png) |

## Decisions

| Choice | Why |
| --- | --- |
| A text that arrives in Radio never takes the keys, and leaves the status visible. | It must not interrupt someone who talks. |
| Settings that are too slow for voice refuse to talk and say why. Texts still go. | Speech can't wait, a text can. |
| Airtime counts by the minute, until the whole minute is an hour old. | No hour then holds more than the region allows. The wait can be 61 minutes. |

**Voice** (Dec 22, 2026):

| Choice | Why |
| --- | --- |
| Voice uses Codec 2 at 1,300 bit/s, through the programs `c2enc` and `c2dec` of Debian's package `codec2`. | It is made for speech at this rate, and Debian 13 has it for arm64: 0.5 MB, with a library of 16.5 MB. Qubix only starts the programs and holds none of their code, which has the licence LGPL-2.1. A codec of our own would take months. |
| Without the package, Radio shows the command that installs it. A missing microphone is named in the same place. | Texts work without both. |
| The microphone runs while Radio is in front. What it hears before Space goes down is dropped at once. Where nothing could be sent, as with the cap today, it doesn't start. | It needs about 0.3 s to start, and begins with a click. |
| Whoever sends first has the channel, which is after 0.2 s of speech. | Two people who press Space within that time talk over each other, as on any two-way radio. |
| A packet that finds the channel busy waits for 160 ms and is then dropped: `1 lost`. | Later it would come too late. |
| On release, silence fills the last packet, which carries a mark. If the mark is lost, the turn ends after 0.6 s. | The end is clear to both. |
| A gap keeps its length: the last sound fades out, then it is silent. If everything is late from then on, the rest moves back. | Nothing is lost only because the other side stalled. |
| A turn sounds wherever Messages runs, also behind another app, and isn't kept. Space silences it. | It is like a two-way radio on a desk. |
| Texts wait while someone talks. | A text takes most of the pause between two packets. |
| The bars show how loud the turn is, 200 ms each. | A row of low bars means that the microphone hears nothing. |

## How It Works

| File | What It Does |
| --- | --- |
| [screen.zig](../../../apps/messages/src/screen.zig) | It draws the two screens. It decides who may talk and for how long. |
| [link.zig](../../../apps/messages/src/link.zig) | It acknowledges packets, sends them again, and leaves out doubles. |
| [airtime.zig](../../../apps/messages/src/airtime.zig) | It has the time on air and the limits of a region. |
| [frame.zig](../../../apps/messages/src/frame.zig) | It defines what goes over the air. Its first lines describe the format. |
| [sx1262.zig](../../../apps/messages/src/sx1262.zig) | It is the driver of the LoRa cap. The app turns the [power](../3-system/09-sound-light-and-radios.md) of the cap on. |
| [sim.zig](../../../apps/messages/src/sim.zig), [peer.zig](../../../apps/messages/src/peer.zig) | They are the simulated radio, and a peer that writes, talks, and says back what you say. |

`QUBIX_LORA_SETTINGS` chooses the **spreading factor**, 5 to 12, and the bandwidth, 125, 250 or 500 kHz, such as `sf9-125`. A higher factor reaches further and
takes more time. The default is `sf7-250`. Another value is ignored, with a line in the log.

### Voice Format

Sound has one channel at 8 kHz. The codec makes 52 bits from 40 ms. Four of these are a packet: 26 bytes of speech and 8 bytes for the kind, session,
sequence and flags. Nothing is encrypted, so speech is public.

- The session changes with each turn. The sequence starts at 0 and counts every packet, also one that never went out, so the listener knows how long a gap is.
- Flag 1 marks the last packet, flag 2 one without speech. A packet with another flag is ignored: a later version may mean something else by it.

| Setting | Airtime for 160 ms of Speech | Share of the Channel |
| --- | --- | --- |
| SF7, 250 kHz | 38.5 ms | 24 % |
| SF7, 125 kHz | 77.1 ms | 48 % |
| SF9, 125 kHz | 246.8 ms | 154 %, Too Slow for Live Speech |

The times are calculated for a preamble of eight symbols, an explicit header, a checksum and the coding rate 4/5. Finding a clear channel and other packets come on top.

### How Voice Works

Speech passes these parts:

| Part | What It Does |
| --- | --- |
| `Sound` in [voice.zig](../../../apps/messages/src/voice.zig) | It is the microphone, with 8,000 samples a second, through `kit.audio`. |
| `Talker` in voice.zig | It gives the samples to `c2enc 1300` and puts four of its frames into a packet. One packet waits for a clear channel; the next one takes its place. |
| [codec.zig](../../../apps/messages/src/codec.zig) | It runs `c2enc` and `c2dec` beside the app. |
| link.zig, frame.zig | They add 8 bytes, check the airtime left, and send. |
| `Listener` in voice.zig | It plays the packets of a turn by a clock, through `c2dec` and the player. |

The listener's clock starts with the first packet that it hears. It gives the player 220 ms of silence at once. Packet 0 is due after 160 ms, packet 1 after
320 ms, and so on. So a packet may come 160 ms later than the first one did, and 60 ms of sound are always left.

| What Happens | What You Hear |
| --- | --- |
| A packet is missing when it is due. | You hear the last 40 ms again, fading out, and then silence. |
| It comes later. | You hear nothing, as its time has passed. |
| Two or more are missing, and then a newer one comes late. | The turn goes on from there, a little later. |
| Nothing comes for 0.6 s. | The turn ends. |
| The player has fallen behind, as when the speaker wakes slowly. | The rest is still played, for up to 2 s more. |

**Try it on a computer.** It needs `codec2`; on macOS, `brew install codec2` has it. `speech.wav` is a recording of your own and stands in for the
microphone. `QUBIX_LORA_FAULTS=loss=20,late=100,busy=10` adds trouble.

```sh
cd emulator
QUBIX_LORA_SIM=peer QUBIX_AUDIO_IN=speech.wav cargo run
```

## Tested

- It was tested **headless**, without a screen, with loss, late packets and a busy channel. Most tests have a stand-in for the codec; one uses the real programs where they are
  installed.
- **In a container** with Debian 13 for arm64, with the real codec and a stand-in for the sound card. The sound had no gaps. A minute of speech took under 0.1 s to encode, and
  as long to decode, on a laptop, with 2 MB of memory.
- **On the device**, with the simulated radio, a turn of the peer played without a gap, and one from the microphone came back.
- Listening to speech on the device, the cap, and two devices **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Sending with the cap, a volume of its own, and choosing the microphone aren't built.

**Next:** [Listener](08-listener.md) · **Back:** [The Design of the Apps](README.md)

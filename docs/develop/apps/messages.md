# Messages

## Design

| Chat | Radio | Incoming text in Radio |
| --- | --- | --- |
| ![Three received texts and a draft reply](../../pictures/messages.png) | ![Talking with four seconds left and the airtime left](../../pictures/messages-radio.png) | ![A new text from the peer below the radio status, with the time left](../../pictures/messages-incoming.png) |

**Built: the first version**, with a simulated radio. `QUBIX_LORA_SIM=peer` adds a peer that
texts and talks, and a folder lets two copies of the app chat. `QUBIX_LORA_FAULTS` adds
loss, late packets and a busy channel. Texts are acknowledged and retried, each appears
once, and airtime counts against the hourly limit of the region (`QUBIX_LORA_REGION`,
eu868 by default). Messages keeps receiving in the background while another app is in
front. Without `QUBIX_LORA_SIM`, Messages uses the LoRa cap and gives it [power](../system/sound-light-radios.md#power-for-a-cap).
The cap's driver only listens and is untested. [Voice](#voice) is built, over the simulated
radio only. The draft is the kit's text field, so Ctrl+Space writes Pinyin, and
Tab switches between Chat and Radio without losing it. The incoming banner is built. A turn
ends on release, at the talk limit, on Tab and when the app leaves the front. After the talk
limit, Space must come up before it starts another. Settings too
slow for live speech, where a voice frame takes longer on air than the 160 ms it carries,
refuse to talk and say why, such as `SF9 125 kHz is too slow for voice`; Radio's status
reads `Text only: too slow for voice`, and texts still go. Tested headless.

**Choosing the settings (decided Dec 20, 2026).** `QUBIX_LORA_SETTINGS` chooses the
spreading factor, 5 to 12, and the bandwidth in kHz, 125, 250 or 500, such as `sf9-125`.
The default is `sf7-250`, the first row of the table below. Another value is ignored, with
a line in the log, and the default is used. A test checks that `sf9-125` refuses to talk and
that the default talks.

**Airtime limits.** Airtime sent in a minute counts until that whole minute is an hour old, so
no hour holds more than the region allows; the wait shown can be 61 minutes. `us915` also
limits each packet to 400 ms: a longer text stays a draft with `Too long at SF9 125 kHz`.

Small details:

- Chat shows the last five lines of the conversation. Long texts wrap by character cells.
- Above the draft, `24/120 B` counts the bytes of the draft against the 120 bytes of a
  text. A Chinese character takes three. A letter or a chosen word that doesn't fit is
  refused with "A text holds 120 bytes".
- While a word is spelled, Enter, Esc and Tab belong to the spelling: they neither send,
  quit nor switch.
- The title shows the draft's input language, such as `messages / chat EN`.
- In Radio the banner takes the place of the readings below the status box, so the
  status stays whole. A thin bar under it shows the time left.

Both views use the [LoRa cap](../hardware.md#caps).

| Sketch · Chat | Sketch · Radio | Sketch · Incoming text in Radio |
| --- | --- | --- |
| ![Chat with a draft reply](../../pictures/sketch-lora-chat.png) | ![Talking with four seconds left and a saved draft](../../pictures/sketch-lora-radio.png) | ![A temporary text banner below the radio status with a time indicator](../../pictures/sketch-lora-text.png) |

- **Chat** keeps the conversation. Space inserts a space. Enter sends the message
  or queues it while the channel is busy. Text can still work on links too slow for voice.
- **Radio** shows who has the channel and the remaining talk time. Hold Space to talk
  and release to listen. Only one person speaks at a time.
- **Incoming text** appears briefly in Radio with the sender and a preview. A newer
  text replaces the banner and restarts its timer. Keep every message in Chat.
  The banner leaves the radio status visible and never takes keyboard focus or
  interrupts push-to-talk. Tab opens Chat immediately.

The sketch uses five seconds for the banner and six seconds per voice turn.
Both timings are examples.

### Voice

| Talking | Listening | Without the codec |
| --- | --- | --- |
| ![Talking with 4.0 s left, and ten bars that show how loud it was](../../pictures/messages-radio.png) | ![Listening to the peer, 2 packets lost, and the loudness of the turn so far](../../pictures/messages-listening.png) | ![Voice needs codec2, with sudo apt install codec2 beside Voice](../../pictures/messages-no-codec.png) |

**Built (Dec 22, 2026), with the simulated radio.** Hold Space in
Radio, speak and release. The other device plays the turn about half a second behind. It follows
the [format below](#voice-format). Nothing goes out over a real radio: the cap's driver refuses to
send, as before.

For example, with `QUBIX_LORA_SIM=peer`, hold Space and say a sentence. After a moment the
simulated peer says it back, so you hear what the codec and the radio do to your voice.

Decided, each with its reason:

- **Codec 2 from Debian's package `codec2`**, through its programs `c2enc` and `c2dec`, as Music
  uses `ffmpeg`. It is made for speech at this rate, and Debian 13 has it for arm64: 0.5 MB, with
  a library of 16.5 MB. Its licence is LGPL-2.1. Qubix starts the programs and holds none of the
  code. A codec of our own at 1,300 bit/s would take months to become as easy to understand, and
  nobody could compare the two here. Decoding and encoding a minute of speech took under 0.1 s
  each on a laptop, with 2 MB of memory; the device isn't measured.
- **Without the package** Radio says `Voice needs codec2` and shows the command that installs it.
  Texts work as before. A missing microphone is named in the same place.
- **The microphone runs while Radio is in front**, since it needs about 0.3 s to start and begins
  with a click. What it hears before Space goes down is dropped at once. It stops when you leave
  Radio or the app, and doesn't start at all where nothing could be sent, as with the cap today.
- **Whoever sends first has the channel**, which is once the first packet is spoken, after 0.2 s. Two people who press Space within that time talk over each other, as on any two-way
  radio.
- **A packet that finds the channel busy waits until the next one is ready**, 160 ms. Later it
  would come too late, so it is dropped. The box then says `1 lost`.
- **The end is said clearly.** On release silence fills the last packet, which carries a mark.
  If the mark is lost, a turn ends after 0.6 s without a packet.
- **A gap keeps its length.** The last sound fades out over 160 ms, then it is silent. A late packet
  is dropped. If the other side stalled and everything is late from then on, the rest moves back
  rather than being lost.
- **A turn sounds wherever Messages runs**, also in Chat and behind another app, like a two-way
  radio on a desk. It isn't kept anywhere. Pressing Space silences it.
- **Texts wait while someone talks**, since a text takes most of the pause between two packets.
- **The bars show how loud the turn is**, 200 ms each, as the sketch has them. The time left stays
  in words. A row of bars at the bottom means that the microphone hears nothing.
- **Speech is public.** Anyone with a LoRa radio can listen, as the format has no encryption.

Not built: a volume of its own, and choosing the microphone.

Tested headless, with loss, late packets and a busy channel. The real codec ran in a Debian 13
container on arm64, where the whole app also recorded from and played to a stand-in for the sound
card. The played sound had no gaps. On the device the same was measured: a turn of the peer without a gap, and one
from the microphone that came back. Nobody has listened to speech there yet.

### Voice format

Codec 2 at 1,300 bit/s carries narrowband speech. Capture mono audio at 8 kHz. Pack four 40 ms frames of 52 bits
each into 26 bytes. Allow eight more bytes for packet type, session, sequence and flags.
These 34 bytes exclude any future authentication overhead. Assume speech is public.

The session changes with each turn. The sequence starts at 0 and counts every packet of the turn,
also one that never went out, so that the listener knows how long a gap is. Flag 1 marks the last
packet, flag 2 one without speech. A packet with another flag is ignored: a later version may
mean something else by it.

| Simulation setting | Airtime per 160 ms of speech | Share of channel while talking |
| --- | --- | --- |
| SF7, 250 kHz | 38.5 ms | 24% |
| SF7, 125 kHz | 77.1 ms | 48% |
| SF9, 125 kHz | 246.8 ms | 154% — too slow for live speech |

SF is the spreading factor. A higher value takes more time per symbol. Estimates use
the SX126x airtime calculation
with an eight-symbol preamble, explicit header, payload checksum and coding rate 4/5.
They exclude channel access, turnaround and any control packets. These are simulation
examples. No transmit frequency, power or region is selected.

Start playback with one packet of extra buffering. Use sequence numbers to detect gaps,
fade to silence for missing speech and discard late packets. Retrying old speech adds delay.
Stop on release, timeout or lost focus. Block transmission until a regional profile is
verified. Check remaining airtime before each packet. If live voice cannot fit, explain
why and keep text subject to the same limits.

## How voice works

Speech passes these parts. Each has a file in [apps/messages/src](../../../apps/messages/src).

| Part | What it does |
| --- | --- |
| `Sound` in `voice.zig` | The microphone, 8,000 samples a second, through `kit.audio`. Samples are used while Space is down, else dropped |
| `Talker` in `voice.zig` | Hands the samples to `c2enc 1300` and puts four of its frames into a packet of 160 ms. One packet waits for a clear channel; the next one takes its place |
| `codec.zig` | Runs `c2enc` and `c2dec` beside the app, and packs 4 frames of 52 bits into 26 bytes |
| `link.zig`, `frame.zig` | Adds 8 bytes, checks the airtime left and sends. Texts wait while someone talks |
| `Listener` in `voice.zig` | Plays the packets of a turn by a clock, through `c2dec` and the player |
| `screen.zig` | Decides who may talk and for how long |

The listener's clock starts with the first packet it hears. It gives the player 220 ms of silence
at once, and packet 0 is due after 160 ms, packet 1 after 320 ms, and so on. So a packet may come 160 ms later than
the first one did, and there are always 60 ms of sound left when the next ones are written.

| What happens | What you hear |
| --- | --- |
| A packet is missing when it is due | The last 40 ms again, fading out, then silence |
| It comes later | Nothing: its time has passed |
| Two or more are missing and then a newer one comes late | The turn goes on from there, a little later |
| Nothing comes for 0.6 s | The turn ends |
| The player has fallen behind, as when the speaker wakes slowly | The rest is still played, for up to 2 s more |

The tests put a stand-in in place of the codec, whose frames only keep the loudness, so every machine can check what
arrives. One test uses the real programs where `codec2` is installed and is skipped elsewhere. On macOS,
`brew install codec2` has them. To try it all on a computer:

```sh
cd emulator
QUBIX_LORA_SIM=peer QUBIX_AUDIO_IN=speech.wav cargo run
```

`speech.wav` stands in for the microphone, which only Linux gives. `QUBIX_LORA_FAULTS=loss=20,late=100,busy=10`
adds trouble.

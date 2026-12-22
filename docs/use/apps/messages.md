# Messages

| Chat | Radio |
| --- | --- |
| ![Three received texts and a draft reply](../../pictures/messages.png) | ![Talking with 4.0 s left, with bars that show how loud it was](../../pictures/messages-radio.png) |

Short texts and voice between two devices over LoRa radio, without a network or a phone.

| Key | What it does |
| --- | --- |
| Enter | send the text you typed, up to 120 bytes: 120 English letters or 40 Chinese characters |
| Fn+F · Fn+X | older · newer texts |
| Tab | change between Chat and Radio |
| Space, held | in Radio: talk. Release it to listen |
| Esc | leave Radio, then the app |

**Talk.** Press Tab for Radio, hold Space, speak, and release. The bars show how loud you are. A
turn lasts 6 seconds at most. Only one person can talk at a time: while the other one talks, Radio
says `Listening`.

**Listen.** A turn plays by itself, about half a second late, also while you are in Chat or in
another app. The other person's voice isn't recorded. `2 lost` means that two pieces of 0.16
seconds didn't arrive.

- **Needs** the LoRa cap with its antenna, and for voice the program codec2:
  `sudo apt install codec2`. Without it Radio says so, and texts still work.
- **Airtime:** radio rules limit how long a device may send. In Europe it is 36 seconds an hour here.
  Radio shows what is left. A full turn takes about 1.5 seconds of it.
- **Speech is public.** Anyone with a LoRa radio nearby could listen.
- **Not yet:** real sending. With the cap, Messages says `Not sent: region unverified`, because the radio rules of each
  country aren't checked yet. To hear voice now, use the
  [simulated peer](../../make/commands.md#environment-variables), which says back what you say.

# Messages

Messages sends short texts and voice between devices, over the LoRa cap or the CC1101 cap. The public channel works with the official chat apps, and private ones have a password.
[How to Use It](../../docs/1-using-qubix-os/6-apps/15-messages.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/07-messages.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It finds the cap and opens its radio, or the simulated one, and runs `--check`. |
| [screen.zig](src/screen.zig) | It draws Chat and Talk. It decides who may talk and for how long. |
| [pages.zig](src/pages.zig) | It has the list of channels, the form for a new one, Your Name and Region. |
| [saved.zig](src/saved.zig) | It keeps the region, the name and the channels in a file. |
| [link.zig](src/link.zig) | It sends texts again until they are acknowledged, leaves out doubles, and sets the radio for the channel in use. |
| [public.zig](src/public.zig) | It has the format of the official apps, for the public channel. |
| [channel.zig](src/channel.zig) | It makes the key of a private channel, and locks and opens its packets. |
| [frame.zig](src/frame.zig) | It defines what goes over the air in a private channel, byte by byte. |
| [airtime.zig](src/airtime.zig) | It has the frequency, settings and power for each region, the time on air, and the limit for an hour. |
| [voice.zig](src/voice.zig), [codec.zig](src/codec.zig) | They turn speech into packets and back. |
| [sx1262.zig](src/sx1262.zig) | It is the driver of the radio chip on the LoRa cap. |
| [cc1101.zig](src/cc1101.zig), [parts.zig](src/parts.zig) | They are the driver of the radio chip on the CC1101 cap, and split long packets for it. |
| [radio.zig](src/radio.zig) | It is one of the two chips or the simulated radio, for the link. |
| [sim.zig](src/sim.zig), [peer.zig](src/peer.zig) | They are the simulated radio, and a peer that writes, talks, and says back what you say. |

## How It Works

```text
private text  -> link.zig -> frame.zig -> channel.zig -> radio
public text   -> link.zig -> public.zig ---------------> radio
voice         -> parec -> c2enc -> 4 codec frames a packet -> frame.zig -> channel.zig -> radio
radio         -> channel.zig, or public.zig -> link.zig -> Chat, or c2dec -> pacat
```

The app looks at the radio every 50 ms, every 20 ms during speech or while a packet comes in over Sub-GHz, and every 5 ms while one goes out. All of it runs in one thread.

### Texts

1. Enter puts a text of UTF-8 in a queue of eight. It gets a sequence number, and a random one of 24 bits for Public over Sub-GHz.
2. When the channel is clear and nobody talks, the link sends it.
3. The receiver sends an **acknowledgement** after 20 to 140 ms. The random part keeps several people in a channel from answering at once.
   It answers every copy, and shows only the first.
4. Without an acknowledgement the sender tries again, up to four times in all, each time after a random pause.

In Public, over Sub-GHz the acknowledgement comes after 260 to 380 ms, because the official app is deaf for a moment after it has sent. Over LoRa a text
goes out once and isn't acknowledged.

In a private channel the sender is a random number of 16 bits that is new each time Messages starts. The first acknowledgement marks a text as `OK`, so in a channel of
several people it means that one of them has it.

### Voice

Speech is recorded at 8,000 samples a second with one channel. **Codec 2** at 1,300 bit/s, a codec made for speech over radio, turns 40 ms into 52 bits.
The app runs its programs `c2enc 1300` and `c2dec 1300` of the Debian package `codec2`. Four frames are a packet: 160 ms of speech in 26 bytes.

- **Sending:** One packet waits for a clear channel. When the next one is made first, it takes its place, because old speech comes too late.
- **Order:** Each turn has a session number. The sequence counts every packet from 0, also one that never went out, so a gap keeps its length.
- **Listening:** A clock starts with the first packet. The player gets 220 ms of silence at once, and packet *n* is due 160 ms × (*n* + 1) after the first. So a
  packet may be 160 ms late, and 60 ms of sound are always left.
- **Gaps:** Instead of a missing packet the last 40 ms fade out, and then it is silent. If newer packets come late, the rest of the turn moves back.
- **The end:** The last packet has a mark. Without it a turn ends 0.6 s after the last packet.

### The Packets

**Public** has the formats of the official apps. `:3` means three bytes, and the name is optional.

| Radio | Packet | Layout | Limit |
| --- | --- | --- | --- |
| LoRa | Text | `[0x80+length name] text` | 127 Bytes, of Which the Text Has 116 |
| Sub-GHz | Text | `C3 D1 token:3 [0x80+length name] text` | 61 Bytes, of Which Name and Text Have 56 |
| Sub-GHz | Acknowledgement | `C3 A1 token:3` | 5 Bytes |

The token is the random number of the text, with the highest byte first, and never zero. In the official LoRa app a reply also has `0x1D` and eight hexadecimal digits after the name,
which are left out here.

**A private channel** has three kinds of frame. Numbers are little-endian:

| Frame | Fields after the Kind and the Time |
| --- | --- |
| Text | `sender:2 sequence:2 [0x80+length name] text` |
| Acknowledgement | `sender:2 sequence:2 to:2` |
| Voice | `sender:2 session:1 sequence:2 flags:1 speech:26` |

Flag 1 marks the last voice packet of a turn, and flag 2 one without speech. The frame is locked, and this goes over the air:

| Part | Size | What It Is |
| --- | --- | --- |
| `Q 0x20` | 2 Bytes | They say that this is a locked packet of Messages. |
| Start and Counter | 8 + 4 Bytes | The start is random and new for each run, and the counter goes up with each packet. Together they are the **nonce**, a number that is used only once. |
| Locked Part | 10 to 140 Bytes | It has the kind, the time of the sender's clock in seconds, and the fields from `sender` on. |
| Tag | 16 Bytes | It shows whether anything was changed. |

A voice packet has 67 bytes there, and the longest text with the longest name has 170.

The CC1101 has room for 61 bytes. So a private packet travels over Sub-GHz in up to four **parts**: `C3 D1 00 00 00`, the number of the packet, the place and
count of the part, and 54 bytes. The official app takes a token of zero for a damaged text and shows nothing.

### Private Channels

- **The key** has 256 bits. It is made from the password with **Argon2id**, a function that is slow on purpose, with 64 MiB of memory, three passes and
  four lanes ([RFC 9106](https://www.rfc-editor.org/rfc/rfc9106)). The salt is the BLAKE2s hash of `qubix messages channel 1:` and the name in small letters.
- **The lock** is **ChaCha20-Poly1305** ([RFC 8439](https://www.rfc-editor.org/rfc/rfc8439)). It hides the content and refuses a packet that was changed.
- **Finding the channel:** Nothing in a packet names it. The app tries the key of each channel that the user has joined.
- **The code** of four digits comes from a hash of the key. People compare it, because a wrong password only makes a channel silent.
- **Copies:** For each start the app remembers the newest counter and the 64 before it, and refuses a packet that it has had. After a restart it has forgotten
  them. Then a packet whose time differs by more than 10 minutes is marked as `Old`.

What it does **not** do:

- Others can see that a packet is sent, when, how long it is and from where. The length tells a text from speech.
- All members have the same key. They can't prove who of them wrote a text, and a member who leaves still knows the password.
- Who records packets and learns the password later can read them. There is no new key for each talk.
- Anyone can jam a radio channel.

### Regions

The rules were read in the official texts on Dec 22, 2026. The app sends nothing until the user has chosen a region.

| Region | Use | Frequency | Settings | Power of the Chip | Limit |
| --- | --- | --- | --- | --- | --- |
| North America | Public, LoRa | 912.5 MHz | 125 kHz, SF12 | -4 dBm | None |
| | Private, LoRa | 915.0 MHz | 500 kHz, SF8 | 22 dBm | None |
| | Sub-GHz | 915.0 MHz | 2-FSK | -6 dBm | None |
| Europe | Public, LoRa | 869.525 MHz | 125 kHz, SF12 | 22 dBm | 360 s an Hour |
| | Private, LoRa | 869.525 MHz | 125 kHz, SF6 | 22 dBm | 360 s an Hour |
| | Sub-GHz | 868.0 MHz | 2-FSK | 10 dBm | 36 s an Hour |
| Australia | Public, LoRa | 919.0 MHz | 125 kHz, SF12 | 2 dBm | None |
| | Private, LoRa | 921.5 MHz | 500 kHz, SF8 | 22 dBm | None |
| | Sub-GHz | 433.92 MHz | 2-FSK | 10 dBm | None |

The power counts with an antenna of 2 dB. These are the rules:

| Region | Rule | What It Allows |
| --- | --- | --- |
| USA | [47 CFR 15.247](https://www.ecfr.gov/current/title-47/section-15.247) (a)(2), (b)(3) and (e) | A digital signal at least 500 kHz wide may have 30 dBm. |
| USA | [47 CFR 15.249](https://www.ecfr.gov/current/title-47/section-15.249) (a) | Any signal from 902 to 928 MHz may have 50 mV/m at 3 m, which is -1.2 dBm with the antenna. |
| Canada | RSS-247 Issue 4, 6.3, and RSS-210 Issue 11, B.10 | They are the same two limits. |
| Europe | [ERC/REC 70-03](https://docdb.cept.org/download/4980), annex 1, h1.7 | 869.40 to 869.65 MHz: 500 mW, for 10 % of an hour. |
| Europe | The Same, h1.4 and h1.5 | 865 to 868 MHz, and 868 to 868.6 MHz: 25 mW, for 1 % of an hour. |
| Australia | [LIPD Class Licence 2025](https://www.legislation.gov.au/F2025L01047/asmade/2025-09-05/text/original/pdf), items 6, 19 and 20 | 915 to 928 MHz: 1 W for a digital signal at least 500 kHz wide, and 3 mW for any other. 433.05 to 434.79 MHz: 25 mW. |

**SF** is the spreading factor: a higher one reaches further and takes more time. The coding rate is 4/5.

- The frequencies of Public are those that the official apps use for the regions `US`, `EU_868` and `ANZ`. Of the four frequencies of the official Sub-GHz chat, each region
  has one that its rules allow.
- 868.0 MHz lies on the border of two European bands with the same limits. Whether a signal may use both at once wasn't found in the text.
- The hour is counted by the minute, until the whole minute is an hour old. A change of the region keeps the count.
- The United Kingdom has the same entry in that European list, but its own table couldn't be read. New Zealand's rules couldn't be read either, so it has no region.
- A cap that you buy or build needs an approval of its own in many countries. The app can't check that.

### The Radio Chips

Both caps have their radio at the same place. The app looks for the CC1101 first, and then for the SX1262: the reset pin of the LoRa chip is the power pin of the
other cap, and a CC1101 cap without that pin can stop the display.

The driver of the LoRa cap speaks with the **SX1262** over SPI at 2 MHz. Reset is GPIO26 and BUSY is GPIO22. It listens all the time. To send, it goes to standby, writes the
packet into the chip, starts, and listens again as soon as the chip says that the packet is gone.

The channel is busy while the chip hears the start of a packet, or a signal louder than -80 dBm. The chip checks each packet with a CRC of its own.

The **CC1101** gets the settings of the official Sub-GHz chat: 2,400 bit/s, 25.4 kHz to each side, the sync word 0x12AD and a CRC. Two values differ, and
both still fit: it hears 81 kHz instead of 58, because the crystals of two caps are never quite equal, and it sends a preamble of 8 bytes instead of 2. Its memory
holds one packet, so the app reads it before the next one can come.

| Speech in a Private Channel | Airtime for 160 ms |
| --- | --- |
| North America, Australia | 56.4 ms |
| Europe | 72.3 ms |

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.config/qubix/messages.conf` | It has the region, your name, the channel in use, and the name and key of each private channel. Only the user can read it. The passwords aren't kept. |
| `QUBIX_MESSAGES_RADIO` | It chooses the radio, `lora` or `sub-ghz`, also for the simulation. |
| `QUBIX_LORA_SIM`, `QUBIX_LORA_FAULTS` | They choose the simulated radio and its trouble. |
| `QUBIX_LORA_REGION`, `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | They give the region, the settings of private channels in the simulation, and the SPI device. |
| `QUBIX_AUDIO_IN`, `QUBIX_AUDIO_OUT` | They stand in for the microphone and the speaker. |

The first lines of [main.zig](src/main.zig) show the values.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| A Text | 120 Bytes in Private Channels, 116 in Public over LoRa, 56 with the Name over Sub-GHz | A short packet arrives more often. The official apps set the other two. |
| Your Name | 10 Characters of ASCII | The official apps take no more. |
| A Turn | 6 s | Only one person can talk at a time. |
| Kept Messages | 64 for All Channels | They are only in memory, until the app ends. |
| Private Channels | 8 | Every key is tried for each packet. |
| A Name, a Password | 16 Bytes, 8 to 63 Characters | The name has to fit into the title. A short password can be guessed. |

## When Something Fails

- **No radio:** Chat says what is missing, and `qubix-messages --check` prints each step.
- **No codec or microphone:** Talk says so. Texts still work.
- **No key:** With too little memory the channel isn't added, and a notice says it.
- **A damaged settings file** loses only its damaged lines.
- **A chip that doesn't finish** a packet is set to listen again after its time.

## Run and Test

```sh
./qubix test messages
QUBIX_LORA_SIM=peer ./qubix run messages    # The emulator with a simulated peer, which follows you into each channel.
QUBIX_LORA_SIM=peer QUBIX_MESSAGES_RADIO=sub-ghz ./qubix run messages    # The same over Sub-GHz.
```

Voice needs `codec2` on your computer; on macOS, `brew install codec2` has it. `QUBIX_AUDIO_IN=speech.wav` stands in for the microphone, and
`QUBIX_LORA_FAULTS=loss=20,late=100,busy=10` adds trouble. **The peer talks aloud in a made-up voice** in a private channel over LoRa, also when nobody has said anything. `QUBIX_AUDIO_OUT=none` keeps it silent. Two copies hear each other when `QUBIX_LORA_SIM` names the same folder for both.

The tests join channels with keys, send through a lossy link, replay recorded packets, and flip each bit of a locked one. The lock is checked with the example
of RFC 8439, and one key was compared with that of OpenSSL. Made-up chips answer both drivers. **No packet has gone out over a real cap yet.**

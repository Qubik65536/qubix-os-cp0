# Messages

Messages sends short texts and voice between devices over LoRa radio, in a public channel or in private ones.
[How to Use It](../../docs/1-using-qubix-os/6-apps/15-messages.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/07-messages.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It opens the radio or the simulated one, and runs `--check`. |
| [screen.zig](src/screen.zig) | It draws Chat and Radio. It decides who may talk and for how long. |
| [pages.zig](src/pages.zig) | It has the list of channels, the form for a new one, and Region. |
| [saved.zig](src/saved.zig) | It keeps the region and the channels in a file. |
| [link.zig](src/link.zig) | It sends texts again until they are acknowledged, and leaves out doubles. |
| [channel.zig](src/channel.zig) | It makes the key of a private channel, and locks and opens its packets. |
| [frame.zig](src/frame.zig) | It defines what goes over the air, byte by byte. |
| [airtime.zig](src/airtime.zig) | It has the regions, the time on air, and the limit for an hour. |
| [voice.zig](src/voice.zig), [codec.zig](src/codec.zig) | They turn speech into packets and back. |
| [sx1262.zig](src/sx1262.zig) | It is the driver of the radio chip on the LoRa cap. |
| [radio.zig](src/radio.zig) | It chooses the chip or the simulated radio. |
| [sim.zig](src/sim.zig), [peer.zig](src/peer.zig) | They are the simulated radio, and a peer that writes, talks, and says back what you say. |

## How It Works

```text
text  -> link.zig -> frame.zig -> channel.zig (private channels) -> radio
voice -> parec -> c2enc -> 4 codec frames a packet ----^
radio -> channel.zig -> frame.zig -> link.zig -> Chat, or c2dec -> pacat
```

The app looks at the radio every 50 ms, every 20 ms during speech, and every 5 ms while a packet goes out. All of it runs in one thread.

### Texts

1. Enter puts a text of up to 120 bytes of UTF-8 in a queue of eight. It gets a sequence number.
2. When the channel is clear and nobody talks, the link sends it.
3. The receiver sends an **acknowledgement** after 20 to 140 ms. The random part keeps several people in a channel from answering at once.
   It answers every copy, and shows only the first.
4. Without an acknowledgement the sender tries again, up to four times in all, each time after a random pause.

The sender is a random number of 16 bits that is new each time Messages starts. The first acknowledgement marks a text as `OK`, so in a channel of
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

Numbers are little-endian, and `:2` means two bytes. The open channel sends a frame as it is:

| Frame | Layout | Size |
| --- | --- | --- |
| Text | `Q 0x11 sender:2 sequence:2 text crc:2` | 8 to 128 Bytes |
| Acknowledgement | `Q 0x12 sender:2 sequence:2 to:2 crc:2` | 10 Bytes |
| Voice | `Q 0x13 sender:2 session:1 sequence:2 flags:1 speech:26` | 34 Bytes |

The checksum is CRC-16/CCITT-FALSE. Flag 1 marks the last voice packet of a turn, and flag 2 one without speech.

A private channel locks the same fields, with the kind and the time in front of them:

| Part | Size | What It Is |
| --- | --- | --- |
| `Q 0x20` | 2 Bytes | They say that this is a locked packet of Messages. |
| Start and Counter | 8 + 4 Bytes | The start is random and new for each run, and the counter goes up with each packet. Together they are the **nonce**, a number that is used only once. |
| Locked Part | 11 to 129 Bytes | It has the kind, the time of the sender's clock in seconds, and the fields from `sender` on. |
| Tag | 16 Bytes | It shows whether anything was changed. |

A voice packet has 67 bytes there, and the longest text has 159.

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

| Region | Channel | Settings | Limit | Source |
| --- | --- | --- | --- | --- |
| North America | 915.0 MHz, 500 kHz Wide | SF8 | None | USA: [47 CFR 15.247](https://www.ecfr.gov/current/title-47/section-15.247) (a)(2), (b)(3) and (e). Canada: RSS-247 Issue 4, 6.3. |
| Europe | 869.525 MHz, 125 kHz Wide | SF6 | 10 % of an Hour, 360 s | [ERC/REC 70-03](https://docdb.cept.org/download/4980), annex 1, entry h1.7 for 869.40 to 869.65 MHz |
| Australia | 921.5 MHz, 500 kHz Wide | SF8 | None | [LIPD Class Licence 2025](https://www.legislation.gov.au/F2025L01047/asmade/2025-09-05/text/original/pdf), table 8, item 6 |

**SF** is the spreading factor: a higher one reaches further and takes more time. The coding rate is 4/5.

- The power is 22 dBm, about 24 dBm with the antenna. Europe allows 29 dBm there, and the others 30 dBm or more.
- In North America a channel at least 500 kHz wide may send for any time. A narrower one that stays on its frequency may send only with -1 dBm.
- The hour is counted by the minute, until the whole minute is an hour old. A change of the region keeps the count.
- The United Kingdom has the same entry in that European list, but its own table couldn't be read. New Zealand's rules couldn't be read either, so it has no region.
- A cap that you buy or build needs an approval of its own in many countries. The app can't check that.

### The Radio Chip

The driver speaks with the **SX1262** over SPI at 2 MHz. Reset is GPIO26 and BUSY is GPIO22. It listens all the time. To send, it goes to standby, writes the
packet into the chip, starts, and listens again as soon as the chip says that the packet is gone.

The channel is busy while the chip hears the start of a packet, or a signal louder than -80 dBm. The chip checks each packet with a CRC of its own.

| Speech in a Private Channel | Airtime for 160 ms |
| --- | --- |
| North America, Australia | 56.4 ms |
| Europe | 61.5 ms |

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.config/qubix/messages.conf` | It has the region, the channel in use, and the name and key of each private channel. Only the user can read it. The passwords aren't kept. |
| `QUBIX_LORA_SIM`, `QUBIX_LORA_FAULTS` | They choose the simulated radio and its trouble. |
| `QUBIX_LORA_REGION`, `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | They give the region, the settings of the simulated radio, and the SPI device. |
| `QUBIX_AUDIO_IN`, `QUBIX_AUDIO_OUT` | They stand in for the microphone and the speaker. |

The first lines of [main.zig](src/main.zig) show the values.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| A Text | 120 Bytes | It keeps a packet short enough for one try to succeed. |
| A Turn | 6 s | Only one person can talk at a time. |
| Kept Messages | 64 for All Channels | They are only in memory, until the app ends. |
| Private Channels | 8 | Every key is tried for each packet. |
| A Name, a Password | 16 Bytes, 8 to 63 Characters | The name has to fit into the title. A short password can be guessed. |

## When Something Fails

- **No radio:** Chat says what is missing, and `qubix-messages --check` prints each step.
- **No codec or microphone:** Radio says so. Texts still work.
- **No key:** With too little memory the channel isn't added, and a notice says it.
- **A damaged settings file** loses only its damaged lines.
- **A chip that doesn't finish** a packet is set to listen again after its time.

## Run and Test

```sh
./qubix test messages
QUBIX_LORA_SIM=peer ./qubix run messages    # The emulator with a simulated peer, which is in all your channels.
```

Voice needs `codec2` on your computer; on macOS, `brew install codec2` has it. `QUBIX_AUDIO_IN=speech.wav` stands in for the microphone, and
`QUBIX_LORA_FAULTS=loss=20,late=100,busy=10` adds trouble. **The peer talks aloud in a made-up voice**, also when nobody has said anything. `QUBIX_AUDIO_OUT=none` keeps it silent. Two copies hear each other when `QUBIX_LORA_SIM` names the same folder for both.

The tests join channels with keys, send through a lossy link, replay recorded packets, and flip each bit of a locked one. The lock is checked with the example
of RFC 8439, and one key was compared with that of OpenSSL. A made-up chip answers the driver. **No packet has gone out over a real cap yet.**

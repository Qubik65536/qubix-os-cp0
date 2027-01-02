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
| [limits.zig](src/limits.zig) | It has what the rules of each region allow, with their sources, and checks airtime.zig against them. |
| [ledger.zig](src/ledger.zig) | It keeps the used airtime in a file, so that a restart doesn't start the hour again. |
| [voice.zig](src/voice.zig), [codec.zig](src/codec.zig) | They turn speech into packets and back. |
| [leveler.zig](src/leveler.zig) | It makes received speech loud enough for the speaker, and quieter for headphones. |
| [sx1262.zig](src/sx1262.zig) | It is the driver of the radio chip on the LoRa cap. |
| [cc1101.zig](src/cc1101.zig), [parts.zig](src/parts.zig) | They are the driver of the radio chip on the CC1101 cap, and split long packets for it. |
| [radio.zig](src/radio.zig) | It is one of the two chips or the simulated radio, for the link. |
| [trouble.zig](src/trouble.zig) | It tells a chip that misses one look from one that has failed. |
| [relay.zig](src/relay.zig) | It sends and hears the packets of a [game for two](../../docs/3-changing-qubix-os/4-apps/24-tank-battle-for-two.md), with `--relay`. They are texts of a private channel, so every rule for texts holds for them. |
| [sim.zig](src/sim.zig), [peer.zig](src/peer.zig) | They are the simulated radio, and a peer that writes, talks, and says back what you say. |

## How It Works

```text
private text  -> link.zig -> frame.zig -> channel.zig -> radio
public text   -> link.zig -> public.zig ---------------> radio
voice         -> parec -> c2enc -> 4 codec frames a packet -> frame.zig -> channel.zig -> radio
radio         -> channel.zig, or public.zig -> link.zig -> Chat, or c2dec -> leveler.zig -> pacat
```

The app looks at the radio every 50 ms, every 20 ms during speech or while a packet comes in over Sub-GHz, and every 5 ms while one goes out. All of it runs in one thread.

### Texts

1. Enter puts a text of UTF-8 in a queue of eight. It gets a sequence number, and a random one of 24 bits for Public over Sub-GHz.
2. When the channel is clear and nobody talks, the link sends it.
3. The receiver sends an **acknowledgement** after 20 to 140 ms. The random part keeps several people in a channel from answering at once.
   It answers every copy, and shows only the first.
4. Without an acknowledgement the sender tries again, up to four times in all, each time after a random pause.

| Mark | When It Comes |
| --- | --- |
| `Wait` | The text is in the queue. |
| `Sending` | The chip has got the first copy and the order to send it. |
| `Sent` | The chip says that it has sent the packet. The SX1262 reports it, and the CC1101 is idle again at the end of the time. |
| `OK` | An acknowledgement came. |
| `No Reply` | At least one copy was sent, and no acknowledgement came. |
| `Cut Off` | The first copy was on the air when the user changed the region, or when the radio stopped. Nobody knows how much was heard. |
| `Fail` | No copy was sent. |

**When the radio fails** in its setup, at the start of a transmission or when it reads the signal, the link stops. It also stops when the looks at the chip go on [failing for a second](#when-the-chip-doesnt-answer). Nothing is sent, also no acknowledgement and no
repeat, until the user presses a key and the whole setup, with the reset of the chip, has succeeded. Texts wait meanwhile. Each belongs to the region
where it was written, and fails when the region changes. A text of Public over LoRa that was on the air just then isn't sent again and gets the mark `Cut Off`: nobody there acknowledges it, and the others
would see it twice. A private one waits, because its receivers know a second copy (`Link.cutOff`).

**L in Region takes the permission away at once,** also when the radio or the disk fails (`Link.listenIn`): texts that wait are given up, and nothing is acknowledged. The
permission also has to leave the settings file, or it would count again when the app opens. When the file can't be written anew, one byte turns its line into a comment
(`File.withdraw`). If that fails too, the screen says `Not Saved: Press L Next Time`. To confirm the region that holds already changes nothing, so it cuts nothing off.

**Enter in Region does the same with the permission of before.** When the new region can't be saved, the old one leaves the file, so that Messages asks when it opens again. If that fails too, the file is read once more. With a
permission from this start of the device the screen says `Unsaved: Old Region Returns`: until the device restarts, Messages would send in the old region again when it opens. With one from an earlier start it asks then anyway, so the
screen says the same as when the file had lost it. **L** makes the same difference.

In Public, over Sub-GHz the acknowledgement comes after 260 to 380 ms, because the official app is deaf for a moment after it has sent. Over LoRa a text
goes out once and isn't acknowledged.

In a private channel the sender is a random number of 16 bits that is new each time Messages starts. The first acknowledgement marks a text as `OK`, so in a channel of
several people it means that one of them has it.

### Voice

Speech is recorded at 8,000 samples a second with one channel. **Codec 2** at 1,300 bit/s, a codec made for speech over radio, turns 40 ms into 52 bits.
The app runs its programs `c2enc 1300` and `c2dec 1300` of the Debian package `codec2`. Four frames are a packet: 160 ms of speech in 26 bytes.

The settings of texts in Public and over Sub-GHz are too slow for that: such a packet would take 0.25 to 4 s. So speech has settings of its own there, and the radio changes to them while Talk is open (`Link.wantedUse`). Both sides have to do that. In a private channel over LoRa texts and speech have the same settings, so nobody has to.

- **Sending:** One packet waits for a clear channel. When the next one is made first, it takes its place, because old speech comes too late.
- **Order:** Each turn has a session number. The sequence counts every packet from 0, also one that never went out, so a gap keeps its length.
- **Listening:** A clock starts with the first packet. The player gets 220 ms of silence at once, and packet *n* is due 160 ms × (*n* + 1) after the first. So a
  packet may be 160 ms late, and 60 ms of sound are always left.
- **Gaps:** Instead of a missing packet the last 40 ms fade out, and then it is silent. If newer packets come late, the rest of the turn moves back.
- **The end:** The last packet has a mark. Without it a turn ends 0.6 s after the last packet. When a newer packet of it comes after that, the turn goes on from there. An older one is dropped.
- **Loudness:** The receiver brings speech to one level before it plays it. The next part says how.

#### How Loud It Is

Codec 2 keeps the level of the microphone, and speech from an arm's length away is quiet. So [leveler.zig](src/leveler.zig) follows how loud the speech is, raises it, and holds back the peaks so that nothing clips.
What is quieter than −50 dBFS counts as a pause and changes the gain neither up nor down. So noise alone isn't raised, but after quiet speech its gain stays, and noise in the pauses of that turn is raised with it. Each turn begins without gain. dBFS is the level below the loudest that a sample can be.

| Where It Plays | Speech Is Brought To | Highest Peak | Most Gain |
| --- | --- | --- | --- |
| Speaker | −10 dBFS | −1 dBFS | 24 dB |
| Headphones, or not known | −20 dBFS | −9 dBFS | 12 dB |

[audio_route.zig](../../kit/audio_route.zig) finds out where. It is the speaker only when the output that Messages plays on and every stream are on the device's own sound chip, and Linux says that no plug is in the headphone jack. While a turn plays, it looks at the jack ten times a second,
and asks PipeWire again 0.5 s after the last question. So Bluetooth headphones that connect in the middle of a turn, or a stream that moves, are usually noticed after about 0.6 s. The gain then drops at once and not slowly.
On a busy device the answer can be late. So an answer that it is the speaker only counts for 0.9 s from its question on, and then the place is unknown and quiet until the next answer.

What is already on its way to the player was made for the speaker: usually up to 220 ms, and more when the player falls behind. So when the sound leaves the speaker, the app looks at what still waits for the player. If something does, it starts the player again and drops that, which costs a part of a word.
If the player has taken everything, it goes on without a gap, and only the gain changes. So a gap isn't the sign that it is quiet now. Where Linux doesn't say how much waits, as on a Mac, the player always starts again.
Three times are different here:

| Time | How Long |
| --- | --- |
| Until the App Notices | It is usually 0.6 s, and 0.9 s at most. For the jack it is 0.1 s. |
| What the App Can't Take Back | It is what the player and PipeWire have taken already. The app asks for 50 ms. |
| What Bluetooth Adds | Each pair of headphones has a delay of its own. It moves the loud part to a later time. |

The first two are from the code and from tests with stand-ins and on a device without headphones. The third wasn't measured, so nobody has heard yet how long the loud part really is.
Without a clear answer, and for any other sound card, it takes the quiet values,
because too quiet is a nuisance and too loud in an ear does harm. The volume keys work on top of this, and the app never changes the mixer.

Measured on a computer with `c2enc` and `c2dec`, from files of synthesized speech:

| Speech Before | On the Speaker | On Headphones |
| --- | --- | --- |
| −15.6 dBFS | −13.6 dBFS | −22.8 dBFS |
| −25.2 dBFS | −13.8 dBFS | −22.9 dBFS |
| −34.7 dBFS | −14.3 dBFS | −23.5 dBFS |
| −43.7 dBFS | −22.0 dBFS | −32.7 dBFS |

These are averages over the whole file with its pauses, so they lie below the aim. **Nobody has listened to it on the device yet.**

### The Packets

**Public** has the formats of [the official apps](#where-this-comes-from). `:3` means three bytes, and the name is optional.

| Radio | Packet | Layout | Limit |
| --- | --- | --- | --- |
| LoRa | Text | `[0x80+length name] text` | 127 Bytes, of Which the Text Has 116 |
| Sub-GHz | Text | `C3 D1 token:3 [0x80+length name] text` | 61 Bytes, of Which Name and Text Have 56 |
| Sub-GHz | Acknowledgement | `C3 A1 token:3` | 5 Bytes |

The token is the random number of the text, with the highest byte first, and never zero. In the official LoRa app a reply also has `0x1D` and eight hexadecimal digits after the name,
which are left out here.

**Speech in Public** has the packets of a private channel. Their key is in [channel.zig](src/channel.zig) for everyone to read, so **it hides nothing**. With that key only speech is taken: a text or an acknowledgement under it is dropped.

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

The rules were read in the official texts on Dec 23, 2026. The app sends nothing until the user has chosen a region.

**After a start of the device** the region has to be confirmed. Until then the radio listens with that of last time, and sends no text, no speech and no
acknowledgement. **L** in Region chooses exactly that at any time (`Link.listenIn`). A cap can only be changed while the device is off, and a device that was off may be in another country. Quitting the app doesn't ask again.

The permission is a line of the settings file with the start of the system and the region that was confirmed (`Saved.regionSince`). It counts only when the file has exactly one line for the region and one for the permission, both can be read, and both name the same region. So a file that was changed, merged with another one or cut off only listens, and the user confirms again. That also holds for a file from before the permission had a region. The channels and the name stay. A game that sends through Messages asks for the same permission.

**These are calculations, not measurements.** They hold only with the antenna that comes with the cap for that frequency. We measured no radio. The LoRa cap has certificates, but [they don't cover what Messages sends](#what-the-certificates-cover).

| Region | Antenna of the LoRa Cap | Antenna of the CC1101 Cap |
| --- | --- | --- |
| North America | Its Own, 3.54 dBi | 868 MHz, Also for 915 MHz |
| Europe, Australia, New Zealand | Its Own, 3.54 dBi | 433 MHz |

Speech over LoRa always has the settings of a private channel, also in Public.

| Region | Use | Frequency | Settings | Power of the Chip | Limit |
| --- | --- | --- | --- | --- | --- |
| North America | Public, LoRa | 912.5 MHz | 125 kHz, SF12 | -8 dBm | None |
| | Private and Speech, LoRa | 915.0 MHz | 500 kHz, SF8 | 11 dBm | None |
| | Texts, Sub-GHz | 915.0 MHz | 2,400 bit/s | -7.9 dBm | None |
| | Speech, Sub-GHz | 915.0 MHz | 100 kbit/s, 577 kHz Wide | 9.4 dBm | None |
| N. America, Amateur | Public, LoRa | 912.5 MHz | 125 kHz, SF12 | 22 dBm | None |
| | Everything Else | As in North America | | | |
| Europe | Public, LoRa | 869.525 MHz | 125 kHz, SF12 | 22 dBm | 360 s an Hour |
| | Private and Speech, LoRa | 869.525 MHz | 125 kHz, SF6 | 22 dBm | 360 s an Hour |
| | Texts, Sub-GHz | 433.92 MHz | 2,400 bit/s | 6.1 dBm | 360 s an Hour |
| | Speech, Sub-GHz | 433.92 MHz | 38.4 kbit/s | 6.1 dBm | 360 s an Hour |
| Australia | Public, LoRa | 919.0 MHz | 125 kHz, SF12 | 7 dBm | None |
| | Private and Speech, LoRa | 921.5 MHz | 500 kHz, SF8 | 14 dBm | None |
| | Texts, Sub-GHz | 433.92 MHz | 2,400 bit/s | 7.8 dBm | None |
| | Speech, Sub-GHz | 433.92 MHz | 38.4 kbit/s | 7.8 dBm | None |
| New Zealand | Public, LoRa | 919.0 MHz | 125 kHz, SF12 | 22 dBm | None |
| | Private and Speech, LoRa | 921.5 MHz | 500 kHz, SF8 | 22 dBm | None |
| | Sub-GHz | As in Australia | | | |

**Each region has the most power that we can defend:** the next step of the chip would break a limit below, or there is no next step. A test holds both. `None` in the last column means that
the app stops nothing there. It writes the airtime down everywhere, because it counts after a change to Europe.

**The power** that leaves the antenna is that of the chip, plus the gain of the antenna, plus a margin of 3 dB. The antenna of the LoRa cap has 3 dBi on its maker's page and 3.54 dBi in the
certificate for the EU, so the larger number counts. For those of the CC1101 cap there is no number, and 3 dBi are assumed. **The margin is our own choice,** and no limit of the tolerance that a maker promises. **How far the SX1262 is from the power that is set, nobody says.** Its
datasheet only has the accuracy of a step: from one setting to another the power changes by what it should, typically within 2 dB (table 3-9, TXACC, "RF output power step accuracy"). The CC1101 changes by about 1 dB with temperature and voltage in the examples of its datasheet, which are typical values too, at 868 and 915 MHz only (tables 11 and 12). The rest is for what
nobody has measured: the antenna on this cap, and the step from a laboratory's signal to ours. A chip further off than that could send more than the table says. **EIRP** is the power against an antenna that sends in all directions alike.

| Region | Use | EIRP with the Margin | Allowed EIRP | In Any 3 kHz | Allowed There |
| --- | --- | --- | --- | --- | --- |
| North America | Public, LoRa | -1.5 dBm | -1.2 dBm | | |
| | Private, LoRa | 17.5 dBm | 36 dBm, and 30 dBm before the Antenna | 7.4 dBm before the Antenna, Estimated | 8 dBm |
| | Texts, Sub-GHz | -1.9 dBm | -1.2 dBm | | |
| | Speech, Sub-GHz | 15.4 dBm | 36 dBm, and 30 dBm before the Antenna | 7.7 dBm before the Antenna, Estimated | 8 dBm |
| N. America, Amateur | Public, LoRa | 25 dBm before the Antenna | 40 dBm before the Antenna | | |
| Europe | LoRa | 28.5 dBm | 29.1 dBm | | |
| | Sub-GHz | 12.1 dBm | 12.15 dBm | | |
| Australia | Public, LoRa | 13.5 dBm | 30 dBm | 13.54 dBm, Estimated | 13.98 dBm |
| | Private, LoRa | 20.5 dBm | 30 dBm | 13.94 dBm, Estimated | 13.98 dBm |
| | Sub-GHz | 13.8 dBm | 14 dBm | | |
| New Zealand | LoRa | 28.5 dBm | 30 dBm | | |
| | Sub-GHz | 13.8 dBm | 14 dBm | | |

[limits.zig](src/limits.zig) checks this calculation, not a real cap, and that each signal lies inside its band when the crystal is off by as much as its datasheet expects: 30 ppm for the SX1262, and
40 ppm for the CC1101. The steps of the CC1101 are those that TI measured in its [design note DN013](https://www.ti.com/lit/an/swra151a/swra151a.pdf). The values for 3 kHz come from [a measurement of the cap at less power](#the-power-in-3-khz). These are the rules:

| Region | Rule | What It Allows |
| --- | --- | --- |
| USA | [47 CFR 15.247](https://www.ecfr.gov/current/title-47/section-15.247) (a)(2), (b)(3) and (e) | A digital signal at least 500 kHz wide may have 30 dBm. |
| USA | [47 CFR 15.205](https://www.ecfr.gov/current/title-47/section-15.205) and [15.209](https://www.ecfr.gov/current/title-47/section-15.209) | Harmonics in certain bands may have 500 µV/m at 3 m. [This also limits private channels](#why-not-more-in-north-america). |
| USA | [47 CFR 97.303](https://www.ecfr.gov/current/title-47/section-97.303), [97.305](https://www.ecfr.gov/current/title-47/section-97.305) and [97.313](https://www.ecfr.gov/current/title-47/section-97.313) | A licensed amateur may send data from 902 to 928 MHz with much more power, to other amateurs ([97.111](https://www.law.cornell.edu/cfr/text/47/97.111)), with a call sign in one of the ways that [97.119](https://www.law.cornell.edu/cfr/text/47/97.119) (b) lists, without hiding the content (97.113) and with no more power than the contact needs (97.313 (a)). |
| USA | [47 CFR 15.249](https://www.ecfr.gov/current/title-47/section-15.249) (a) | Any signal from 902 to 928 MHz may have 50 mV/m at 3 m, which is an EIRP of -1.2 dBm. |
| Canada | RSS-247 Issue 4, 6.3, and RSS-210 Issue 11, B.10 | They are the same two limits. |
| Canada | [RBR-4](https://ised-isde.canada.ca/site/spectrum-management-telecommunications/en/licences-and-certificates/regulations-reference-rbr/rbr-4-standards-operation-radio-stations-amateur-radio-service) Issue 3, Section 9 and Schedule 1 | It has the band for amateurs, from 902 to 928 MHz, and says when and in which languages they give their call sign. |
| EU | [Decision (EU) 2025/105](http://data.europa.eu/eli/dec_impl/2025/105/oj), entry 54 | 869.40 to 869.65 MHz: 500 mW, for 10 % of an hour. The power counts against a dipole (ERP), which is an EIRP 2.15 dB higher. |
| EU | The Same, Entry 44b | 433.05 to 434.79 MHz: 10 mW ERP, for 10 % of an hour. |
| EU | The Same, Entries 47 and 48 | 865 to 868 MHz, and 868 to 868.6 MHz: 25 mW ERP, for 1 % of an hour. Messages doesn't use them. |
| EU | ETSI EN 300 220-2 V3.3.1, Clause 4.2.3 and Table 4 | A channel lies completely inside one band. |
| Australia | [LIPD Class Licence 2025](https://www.legislation.gov.au/F2025L01047/asmade/2025-09-05/text/original/pdf), items 6 and 19, and clause 43 | 915 to 928 MHz: 1 W for a transmitter with digital modulation, however narrow, with a peak of 25 mW at most in any 3 kHz. 433.05 to 434.79 MHz: 25 mW. |
| New Zealand | General User Radio Licence for Short Range Devices, Licence 296531 in the [Register of Radio Frequencies](https://rrf.rsm.govt.nz/) | 915 to 928 MHz: 1 W. Special condition 23 adds what may fall outside, as EIRP in any 100 kHz: at most -49 dBm from 800 to 915 MHz, and -33 dBm from 928 to 1,000 MHz. Beyond that, other standards apply. 433.05 to 434.79 MHz: 25 mW. |

#### What the Certificates Cover

M5Stack has [a list of certificates](https://docs.m5stack.com/en/certification). They were read on Dec 23, 2026. A certificate says what a laboratory tested, and holds for that:

| Cap | Where | Certificate | Tested | Messages, Private | Messages, Public |
| --- | --- | --- | --- | --- | --- |
| LoRa | USA | [FCC ID 2AN3WM5CAPLORA1262](https://m5stack.oss-cn-shenzhen.aliyuncs.com/resource/certification/U214/FCC/FCC-ID.pdf) | A digital signal at 903.0 to 914.9 MHz, with 8 mW (9 dBm) before the antenna | 915.0 MHz and 12.6 mW (11 dBm) | 912.5 MHz and 0.16 mW (-8 dBm), but narrower than the 500 kHz of a digital signal |
| LoRa | EU | [B2602033](https://m5stack.oss-cn-shenzhen.aliyuncs.com/resource/certification/U214/CE/CE-Certificate.pdf) | 868.0 to 868.6 MHz, with 9.69 dBm ERP and an antenna of 3.54 dBi | 869.525 MHz and 23.4 dBm ERP | The Same as Private |
| LoRa | Canada, Australia | None Is Listed | | | |
| CC1101 | Everywhere | None Is Listed | | | |

**So no certificate covers private channels over LoRa in the USA, or anything that Messages sends over LoRa in the EU:** the frequency is another one, and the power is higher, 1.6 times in the USA and about 20 times in the EU. The limits of the rules are higher than what was tested, and by [our calculation](#regions) Messages keeps to them. That is an estimate and no certificate.

#### The Power in 3 kHz

In North America and Australia a wide signal may be strong as a whole, but only so much of it may be in any 3 kHz. **That limit decides how strongly private channels send there.** A copy of the [laboratory report for the USA](https://cdn.shopify.com/s/files/1/0935/3727/2132/files/2504A01367E-RF-00A_FCC_Part_15.247_LoRa-DTS_Report.pdf?v=1787119799#page=40) (2504A01367E-RF-00A, pages 40 to 43) has these values of the LoRa cap, with 500 kHz and the power level 9:

| What | Measured | What It Means for Us |
| --- | --- | --- |
| Width at 6 dB below the Top | 621 to 635 kHz | The rule wants 500 kHz. That fits, if our settings give the same width. |
| Whole Power | 8.26 to 8.92 dBm | We send with 11 dBm in North America and 14 dBm in Australia. |
| Peak in Any 3 kHz | 2.27 to 2.40 dBm | The highest is 6.6 dB below the 9 dBm that were set. |

If the peak grows with the power, it is 6.6 dB below what we set. With the margin of 3 dB:

| Region | The Sum | Allowed | One Step More |
| --- | --- | --- | --- |
| North America | 11 - 6.6 + 3 = 7.4 dBm | 8 dBm before the antenna | 8.4 dBm is too much. |
| Australia | 14 - 6.6 + 3.54 + 3 = 13.94 dBm | 25 mW, or 13.98 dBm, after the antenna | 14.94 dBm is too much. |

**These are estimates until someone measures our own signal.** The report calls its setting "power level 9", which we take as 9 dBm, and it doesn't give the spreading factor. It also matters what the peak is compared with. We take
the power that is set, as the app sets it too. The report's own whole power is a little lower, so against that the peak is 5.92 to 6.65 dB below. With the lowest of these, the sum is 8.08 dBm in North America and 14.62 dBm in Australia: 0.1 and
0.6 dB over the limit with the whole margin, and 2.9 and 2.4 dB under it without one. So the choice only decides how much of the margin is left. Europe has no such
limit for its band, so nothing changes there.

**Public in Australia** is 125 kHz wide with SF12. It moves so slowly that nearly all of it can be in 3 kHz for a moment. So we count all of it: 7 + 3.54 + 3 = 13.54 dBm of 13.98. A measurement could show that it is less, and then more would be possible.

**Speech over Sub-GHz in North America** has the signal that TI describes in its [design note DN006](https://www.ti.com/lit/an/swra123b/swra123b.pdf), table 2: 100 kbit/s, 577 kHz wide, and 4.7 dB less in 3 kHz than as a whole, as the average of five boards. So 9.4 + 3 - 4.7 = 7.7 dBm of 8. It is the strongest that the chip can send there.

**What it costs:** in open air 11 dBm reach about a quarter as far as 22 dBm, and 14 dBm about 40 %.
Between houses the difference is smaller. That is enough to chat nearby, which is what private channels are for.

#### Why Not More in North America

The rule of the USA also allows to average the 3 kHz over time. Our signal would then keep to the limit with 22 dBm, and other makers have such a certificate. **On this cap something else forbids it: its harmonics.** These are weak copies of the signal at multiples of its frequency, and some of them fall into bands that have to stay quiet. The same report has them, on pages 30 to 33:

| What | Field at 3 m |
| --- | --- |
| The Strongest One, at 7,315.75 MHz, with the Power Level 9 | 50.3 dBµV/m |
| What Is Allowed There | 54.0 dBµV/m |
| The Same with Our 11 dBm, if It Grows as Much as the Signal | 52.3 dBµV/m |
| With 13 dBm | 54.3 dBµV/m, Which Is Too Much |
| With 22 dBm | 63.3 dBµV/m, Which Is Too Much |

So 12 dBm are the end by this limit, and 11 dBm by the one above. **What would allow more:** a measurement of the harmonics at a higher power, or a cap with a better filter. A measurement of the peak in 3 kHz alone would give one more dB there. In Australia it could give about 3 dB: our own calculation of an ideal signal with SF8 has a peak
about 10 dB below the whole power, and not 6.6.

**Less power doesn't make a channel private.** It only keeps to the limit. The [encryption](#private-channels) keeps others from reading a text, and someone nearby can still notice that something is sent.

#### Near the Body

The [exposure report for the USA](https://cdn.shopify.com/s/files/1/0935/3727/2132/files/2504A01367E-RF_FCC_RF_Exposure_Report.pdf?v=1787119798#page=5) (2504A01367E-RF, page 5) finds that the cap needs no test at 5 mm from the body, with 9 dBm. It takes the power in milliwatts, divides it by the distance in millimetres and multiplies it with the root of the frequency in GHz. Up to 3.0 no
test is needed. **The report prints 2.5 for the cap, but its own formula with its 8 mW and 5 mm gives 1.5.** We don't know which number is wrong. For our signals the formula gives 2.5 with 11 dBm, 4.8 with 14 dBm, and with 22 dBm 29.5 in Europe, 30.2 in Public for amateurs and 30.3 in New Zealand,
rounded to whole milliwatts as the report does. These use the power that we set. The rule asks for the most power with the tolerance, so they are too low for a decision, and no test of our signals. **The 3.0 are the criterion of that report.** The USA has more than one, also for several senders in one device, in the two rules named below. So these numbers only compare our signals with the tested one. They can't show that it is safe to hold the device.

| Signal | Power of the Chip | What Is Known |
| --- | --- | --- |
| LoRa in Europe and New Zealand, and Public for Amateurs | 158 mW | Nobody has tested it near a person. |
| Private over LoRa in Australia, and in North America | 25 and 12.6 mW | The Same |
| Public over LoRa, and Texts over Sub-GHz, in North America | 0.16 mW each | The USA asks for no test up to 1 mW ([47 CFR 1.1307](https://www.law.cornell.edu/cfr/text/47/1.1307) (b)(3)(i)(A)). That means the most power that the sender can have, as an average over time, and several senders in one device need a look of their own. |
| The Others | 4 to 9 mW | Nobody has tested them near a person. |

The USA calls a device portable when its antenna is used within 20 cm of the user's body, and asks for a check of the exposure there ([47 CFR 2.1093](https://www.law.cornell.edu/cfr/text/47/2.1093)). That is where the 20 cm in our guide come from. **They are a precaution
and no tested distance, and nobody has found a safe distance for holding the device in the hands.** Hands on the keyboard are nearer. We couldn't read the maker's own manual for the approval.

#### What Nobody Has Measured

The calculation comes from datasheets and from the settings of the chips. We measured no cap. Someone with a measuring receiver has to find out:

| Region | Use | What Has to Be Measured |
| --- | --- | --- |
| North America | Private, LoRa | Whether the signal is at least 500 kHz wide where it has dropped by 6 dB. The chip is set to 500 kHz, which leaves nothing to spare. Also [the harmonics](#why-not-more-in-north-america) at more power, which could allow the most. |
| | Speech, Sub-GHz | The width, the most power in any 3 kHz and the harmonics, with the antenna. The numbers are from TI's boards. |
| | Public, LoRa, and Texts, Sub-GHz | The field at 3 m, with the antenna of the cap. A lower one than calculated would allow more power. |
| Europe | LoRa | The power with the antenna, and whether the signal stays inside the 250 kHz of its band. |
| | Sub-GHz | The power with the antenna. The maker gives no gain for it, and beyond the margin only 0.05 dB is left. A gain below the 3 dBi that we assume would allow more. |
| Australia | Private, LoRa | The most power in any 3 kHz, with the antenna. It could allow about 3 dB more too. |
| | Public, LoRa | The most power in any 3 kHz, with the antenna. It could allow more. |
| | Sub-GHz | The power with the antenna. |
| New Zealand | Public, LoRa | At 919.0 MHz with 125 kHz: the power with the antenna, and the EIRP in any 100 kHz on both sides, from 800 to 915 MHz (at most -49 dBm) and from 928 to 1,000 MHz (at most -33 dBm). |
| | Private and Speech, LoRa | The same at 921.5 MHz with 500 kHz. A test in [limits.zig](src/limits.zig) estimates only the noise of the chip at the two edges, from a few points in its datasheet. |

#### The Signals

**SF** is the spreading factor: a higher one reaches further and takes more time. The coding rate is 4/5.

- The frequencies of Public are those that the official apps use for the regions `US`, `EU_868` and `ANZ`. Of the four frequencies of the official Sub-GHz chat, each region
  has one.
- **868.0 MHz in Europe** lies on the border of two bands, and a channel has to lie completely inside one. So Messages uses 433.92 MHz there, which the official app offers too. A signal loses 6 dB less on the way than at 868 MHz,
  which makes up for the lower power, and it may take ten times as long. Private channels are on the same frequency, so the radio hears everything at once and one antenna is enough.
- **Public over LoRa in Australia** counts as a digital modulation, which is what LoRa is. The licence names no smallest width for that. Before Dec 26, 2026 we counted it as "any other" transmitter with 3 mW, which was stricter than the text asks for.
- **Speech over Sub-GHz** needs a faster signal than texts. In North America it is also a wide one, because only that may be strong. The other settings of the chip are those that TI's program SmartRF Studio 7 gives for these speeds. In 433 MHz it has none for 38.4 kbit/s, so those for 868 MHz are used, as the datasheet has the same numbers for both.
- **The region for amateurs** changes only Public over LoRa. The USA wants the call sign at the end of each contact, and at least every 10 minutes during it (97.119). Canada wants it at the beginning, at the end, and at least every 30 minutes (RBR-4, section 9). Messages puts it in front of every text in Public. A text keeps the name that was checked when it was written, however long it waits.
  **Nobody has established that this is an allowed way to give it.** The USA lists the ways in 97.119 (b): Morse code, English speech, a data emission with a specified digital code when the contact is in data, or an image. [97.309](https://www.law.cornell.edu/cfr/text/47/97.309) (a) names these codes: Baudot, AMTOR, ASCII, or a technique whose details are public. Canada wants it in English or French. Neither says anything about packets of LoRa, so the guide tells people to check this before they choose the region. If the signal counts as spread spectrum, [97.311](https://www.law.cornell.edu/cfr/text/47/97.311) (a) also limits contacts with other countries.
  **The check only knows the form of a call sign,** so it makes nobody an amateur. Amateurs write to amateurs, also when the other one answers with little power. The USA also asks for the least power that the contact needs, and there is no choice between 22 dBm here and -8 dBm in North America. Nobody may hide what is said, so private channels keep to the rules for everyone. They also may not use the band in a part of New Mexico and Texas around White Sands (97.303).
- A private channel over LoRa counts as a digital signal at least 500 kHz wide in the USA. The rule means the width where the power has dropped by 6 dB. **With our settings it wasn't measured.**
- **The official apps** follow their own table. The app LoRa sends its signal of 125 kHz with 22 dBm in `US`, `EU_868` and `ANZ`. By the table above its power fits in Europe and New Zealand, and with an amateur radio licence in North America. In Australia
  its whole power would fit, but not the 25 mW in any 3 kHz, as far as we can calculate. SubG Chat lets the user choose the power. By our calculation -10 dBm fit in North America, 5 dBm in Europe and 7 dBm in Australia and New Zealand. So the
  [hardware tests](../../docs/3-changing-qubix-os/6-hardware-tests.md#5-messages) only let an official app send where the values fit. SubG Chat [listens and answers](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/models/chat_model.cpp#L294-L329) with its saved values as
  soon as it opens, so the guide has them set before the cap is plugged in. The app LoRa sends nothing by itself.
- **The CC1101** can't send with exactly 2,400 bit/s. Its registers give 2,398.97, and its crystal may be 40 ppm slow. The airtime counts with 100 ppm less than that speed, and with every byte around the
  packet, so 360 s are never more on the air.
- **The hour** is counted by the minute, until the whole minute is an hour old. A transmission counts before it starts, in the minute in which it ends. A change of the region
  keeps the count, and so does a restart: see [Files and Settings](#files-and-settings).
- **The hour holds for the device and the band, not for one program.** Messages and its relay share a record, for one user. The app LoRa counts in its own memory and begins again at each start, SubG Chat doesn't count, and another user has another record. Nobody adds these up, so [the guide](../../docs/1-using-qubix-os/6-apps/15-messages.md#why-they-only-read-in-two-places) tells people to.
- The region Europe is made for the EU. Other countries of Europe have tables of their own, which weren't read.
- **New Zealand:** The numbers are those of the licence in the public register. The notice in the Gazette that belongs to it couldn't be opened, so someone should compare them.
- **Japan** has no region. The cap has a certificate for it with 5 mW at most, but the rule that says how long to listen before sending couldn't be read.
- A cap that you buy or build needs an approval of its own in many countries. The app can't check that.

### The Radio Chips

Both caps have their radio at the same place. The app looks for the CC1101 first, and then for the SX1262: the reset pin of the LoRa chip is the power pin of the
other cap, and a CC1101 cap without that pin can stop the display. That order holds with `QUBIX_MESSAGES_RADIO=lora` too, and with a word that it doesn't know no radio is touched. When a CC1101 answers then, the app puts it to sleep, turns the power off and says that it is the other cap.

Only one program can have a radio: the app locks the SPI device before it switches the power or resets a chip. When another one has it, the app says so and changes nothing.
GPS doesn't use SPI, so it works beside Messages.

The driver of the LoRa cap speaks with the **SX1262** over SPI at 2 MHz. Reset is GPIO26 and BUSY is GPIO22. It listens all the time. To send, it goes to standby, writes the
packet into the chip, starts, and listens again as soon as the chip says that the packet is gone.

**The antenna switch** of the cap hangs on pin P0 of a PI4IOE5V6408 at 0x43 on `/dev/i2c-1`, a chip with eight pins of its own. The driver changes only the bits of P0, in the registers for the level, the direction and the high impedance, and reads them back before it touches the radio. It does so again
when the radio is set up anew or changes its settings. There are two cases without a switch that is on:

| What Answers at 0x43 | What It Means |
| --- | --- |
| Nothing, or Another Chip, for Half a Second | It is the older cap, which has no switch. The radio works. |
| This Chip, but P0 Can't Be Read Back as On | The radio doesn't open, and nothing is sent. Without the antenna its power would have nowhere to go. |

When `/dev/i2c-1` can't be opened, nobody knows which of the two it is, so the radio doesn't open either. When the app ends or the radio doesn't start, P0 goes back to what it was, because the cap keeps its 5 V while GPS runs. After a crash the switch stays on until the cap has no power. The next start finds it on, and that does no harm.

The channel is busy while the chip hears the start of a packet, or a signal louder than -80 dBm. The chip checks each packet with a CRC of its own.

The receiver runs with its **high gain**, which costs 0.7 mA. By the datasheet it hears signals that are 3 to 4 dB weaker. After the setup `--check` reads the sync word, the gain and the clamp of the amplifier back from the chip, because a chip that isn't there would also seem to take commands.
Each packet comes with its **signal strength**. For LoRa it is that of the signal without the noise, so it can be lower than the noise itself.

The **CC1101** gets the settings of the official Sub-GHz chat: 2,400 bit/s, 25.4 kHz to each side, the sync word 0x12AD and a CRC. Two values differ, and
both still fit: it hears 81 kHz instead of 58, because the crystals of two caps are never quite equal, and it sends a preamble of 8 bytes instead of 2. Its memory
holds one packet, so the app reads it before the next one can come. For speech it changes the speed, the deviation and the filter: it hears 100 kHz with 38.4 kbit/s, and 541 kHz with 100 kbit/s. Each change begins with a reset, so that no setting of the other speed stays.

| Speech | Airtime for 160 ms over LoRa | Over Sub-GHz |
| --- | --- | --- |
| North America | 56.4 ms | 8.6 ms |
| Australia, New Zealand | 56.4 ms | 22.3 ms |
| Europe | 72.3 ms | 22.3 ms |

**Tried with a real LoRa cap** (Dec 26, 2026): `--check` read the sync word 0x12 or 0x34, the high gain and the clamp back. A change between Public and private channels took 23 ms. One packet of 67 bytes went out at 915.0 MHz with 11 dBm, the chip said that it was sent, and listened again. No other radio received it, and its power wasn't measured.

#### When the Chip Doesn't Answer

One look at a chip can fail, and the next one tries again without a word. Until it has worked the channel counts as busy, so nothing is sent. When every look fails for a second, and at least five of them, `receive` returns an error and the link stops. After that the driver leaves the chip alone until the whole setup
has succeeded (`Trouble`). These count as a failure:

- Linux couldn't pass a command on, or the SX1262 stays busy.
- All bits of the answer are the same. The line is like that when no chip is there.
- The chip has other settings than those of the driver, or rests while it should listen. It was reset then, such as by a cap that had no power for a moment. It would send on a frequency that nobody chose.

A packet over LoRa counts as heard only once its flag in the chip is cleared. Otherwise the next look would take it for a second one, and in Public nothing tells the two apart. When a look at the CC1101 fails while it reads the packet, the app goes on only if nothing has left the memory of the chip, and drops the rest otherwise.
One look takes eight packets at most, so that the keys never wait.

## Where This Comes From

"The official apps" are the two chat apps that M5Stack made for the caps. Both have the MIT licence, and none of their code is here.

| App | Repository | Version That Was Read | Package |
| --- | --- | --- | --- |
| **LoRa** | [CardputerZero/Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) | [1.0.5](https://github.com/CardputerZero/Cap-LoRa-1262/tree/v1.0.5) | `m5cardputerzero-cap-lora-1262` |
| **SubG Chat** | [CardputerZero/Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) | [1.0.3](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/tree/v1.0.3) | `m5cardputerzero-cap-cc1101-subg-chat` |

**Read in their source,** on Dec 22, 2026. There is no document of the formats, so the code is the only source:

| Fact | Where It Is |
| --- | --- |
| LoRa: Name, Reply and Text, and Their Limits | [lora_chat_protocol.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/models/lora_chat_protocol.hpp#L11-L93) |
| LoRa: 125 kHz and SF12 | [lora_radio_settings.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/lora/lora_radio_settings.hpp#L10-L14) |
| LoRa: The Regions, and the Frequency in the Middle of Each | [lora_radio_settings.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/lora/lora_radio_settings.hpp#L47-L95) |
| LoRa: Sync Word 0x34, Coding Rate and Preamble | [cap_lora_1262.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/lora/cap_lora_1262.hpp#L45-L49) |
| SubG Chat: Text, Acknowledgement and Damaged Packets | [chat_protocol.cpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/chat_protocol.cpp#L10-L115) |
| SubG Chat: 56 Bytes for a Text and 10 for a Name | [chat_protocol.hpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/chat_protocol.hpp#L12-L13) |
| SubG Chat: A Dot for Each Byte That Isn't Printable ASCII | [chat_model.cpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/models/chat_model.cpp#L236-L247) |
| SubG Chat: 240 ms before an Answer, and Five Attempts | [radio_worker.cpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/radio_worker.cpp#L23-L27) |
| LoRa: 22 dBm in `US`, `EU_868` and `ANZ` | [lora_radio_settings.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/lora/lora_radio_settings.hpp#L67-L95) |
| LoRa: It Counts Its Airtime and Keeps to a Tenth of the Hour in `EU_868`, from 1.0.3 On, in Memory and from Zero at Each Start. Nothing Like It Is in SubG Chat. | [lora_duty_cycle.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.5/src/lora/lora_duty_cycle.hpp) |
| SubG Chat: The Powers to Choose From | [radio_settings.hpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/radio_settings.hpp#L11) |
| SubG Chat: The Four Frequencies | [radio_settings.hpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/radio_settings.hpp#L10) |
| SubG Chat: Speed, Deviation and Filter | [cc1101.h](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/driver/cc1101.h#L20-L27) |
| SubG Chat: 2-FSK, Sync Word 0x12AD, Length and CRC | [cc1101.cpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.3/src/radio/driver/cc1101.cpp#L333-L357) |

**Older versions:**

| Fact | Where It Is |
| --- | --- |
| LoRa 1.0.1 only has 868.0 MHz. | [cap_lora_1262.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.1/src/lora/cap_lora_1262.hpp#L46) |
| LoRa 1.0.2 has 19 frequencies, from 868.0 to 922.5 MHz. None of them is that of a region here: 912.5, 869.525 and 919 MHz. | [lora_radio_settings.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.2/src/lora/lora_radio_settings.hpp#L9-L15) |
| LoRa 1.0.3 is the first with regions. Its format and radio settings are those of 1.0.5. | [lora_radio_settings.hpp](https://github.com/CardputerZero/Cap-LoRa-1262/blob/v1.0.3/src/lora/lora_radio_settings.hpp#L9-L61) |
| SubG Chat 1.0.1 only has 868.0 MHz. | [cc1101_chat_types.hpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.1/src/core/cc1101_chat_types.hpp#L62) |
| SubG Chat 1.0.2 is the first with four frequencies. Its format is that of 1.0.3. | [radio_settings.hpp](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/blob/v1.0.2/src/radio/radio_settings.hpp#L10) |
| The stock launcher had a LoRa page at 868.0 MHz. It has been off since version 0.6.90, and its code moved to the app LoRa. | [The change that turned it off](https://github.com/CardputerZero/launcher/commit/91876df), and [the one that removed it](https://github.com/CardputerZero/launcher/commit/9bbef1d) |

**Why 868.0 MHz stays out:** the first versions can only use this one frequency, for LoRa and for Sub-GHz. It is the only one that LoRa 1.0.2 has in common with them. The USA, Canada and Australia don't allow it, and in the EU it is the border of two bands. Messages could listen there and answer nothing, but then
texts would go one way only, and people would stay on a frequency that they shouldn't use. The stock launcher updates its apps, so the way out is short.
`--check` finds the official apps on the device and says whether their version fits, what to set there, and whether to write with them. The setting and the advice need the region of Messages, or `QUBIX_LORA_REGION`. Without a valid one it only says something about
the version, because the setting of another region would be wrong. The empty Public says the same: it names a setting once the user has confirmed the region with Enter, or chosen with L to listen there. Where the radio listens until then is only the best guess, so an empty Public names no setting for it:

| What Messages Knows | Where a Real Radio Listens | Can It Send? |
| --- | --- | --- |
| Nothing | North America | No |
| The Region of Last Time, from Before the Device Was Off | That One | No |
| `QUBIX_LORA_REGION`, Whatever the Last One Was | That One | No |
| **L** in Region | The One Chosen There | No |
| **Enter** in Region | The One Chosen There | Yes |

`--check` is a question about one region, so there the last one and `QUBIX_LORA_REGION` are enough for the setting. A test in [limits.zig](src/limits.zig) compares the advice with the rules.

**Tried with their code:** The files with the formats were built on a computer, and packets went both ways. Theirs read 12,000 public packets of ours, and ours
read 5,901 of theirs, all exactly as they were written. SubG Chat's code dropped all 13,433 parts of private packets as damaged.

**Tried over the air** (Dec 24, 2026): Texts in Public arrived between Messages and new versions of the official apps, over LoRa and over Sub-GHz. The region and the exact versions weren't noted. With version 1.0.1 on the other side it was tried, and neither heard the other: that is what 868.0 MHz leads to.

**Our own:** the private channels, their packets, the voice, and their radio settings. The limits of power and time come from [the law](#regions), not from the official apps.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.config/qubix/messages.conf` | It has the region, [the permission to send](#regions), your name, the channel in use, and the name and key of each private channel. Only the user can read it. The passwords aren't kept, and neither are texts and drafts. |
| `~/.config/qubix/messages-simulated.conf` | It is the same for the simulation, so that nothing that was tried there counts for a real radio. |
| `~/.local/state/qubix/messages-airtime-lora`, `messages-airtime-sub-ghz` | They have the airtime of the last hour, for each radio. The installed Qubix OS and a test copy share them, so they are always in the user's own home, whatever `QUBIX_HOME` and `XDG_STATE_HOME` say. Each user of the device has files of their own. A simulated radio has none. The minutes are those since the system started, so a new date doesn't matter. After a restart everything before counts as sent at the start. A file that has anything else than what Messages writes there is damaged, and counts as a full hour. No release had these files in another place, so nothing is moved from there. |
| `~/.local/state/qubix/cap` | It has the cap that was found last, for the lock screen. Messages writes it when it opens the radio, also with `--check`, and shares it like the files before. [Where Files Go](../../docs/2-making-apps/06-qubix-command.md#where-files-go) says what is in it. |
| `QUBIX_HARDWARE` | In an emulator no real radio is used unless it is `real`. With `none` the app on the device doesn't use it either. |
| `QUBIX_MESSAGES_RADIO` | It says which radio to use, `lora` or `sub-ghz`, also for the simulation. `sub_ghz` and `subghz` mean the same, and capitals don't matter. With the other cap the app has no radio, and the screen, `--check` and a game name only the cap that fits. That the LoRa cap is on in place of the CC1101 cap is known only when an app has found it since the device started, because its chip isn't asked then. With any other word it says so and looks for none. |
| `QUBIX_LORA_SIM`, `QUBIX_LORA_FAULTS` | They choose the simulated radio and its trouble. |
| `QUBIX_LORA_REGION` | It gives the region for one run: `north-america`, `europe`, `australia`, `new-zealand` or `north-america-amateur`. A real radio only listens there until the user confirms it on the screen, which also saves it. A simulation doesn't ask. With any other word nothing is sent. |
| `QUBIX_LORA_SETTINGS`, `QUBIX_LORA_SPI` | They give the settings of private channels in the simulation, and the SPI device. |
| `QUBIX_AUDIO_IN`, `QUBIX_AUDIO_OUT` | They stand in for the microphone and the speaker. |

The first lines of [main.zig](src/main.zig) show the values.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| A Text | 120 Bytes in Private Channels, 116 in Public over LoRa, 56 with the Name over Sub-GHz | A short packet arrives more often. The official apps set the other two. |
| Your Name | 10 Characters of ASCII | The official apps take no more. A longer user name is cut, and one with other characters, or `root`, isn't used. |
| A Turn | 30 s | Only one person can talk at a time, and a key can get stuck. |
| Kept Messages | 64 for All Channels | They are only in memory, until the app ends. |
| Private Channels | 8 | Every key is tried for each packet. |
| A Name, a Password | 16 Bytes, 8 to 63 Characters | The name has to leave room for the draft beside it. It can't be Public. A short password can be guessed. |

## When Something Fails

- **No radio:** Chat says what is missing, and `qubix-messages --check` prints each step.
- **No codec or microphone:** Talk says so. Texts still work.
- **No key:** With too little memory the channel isn't added, and a notice says it.
- **A damaged settings file** loses only its damaged lines.
- **A settings file that can't be read** stays as it is. The app starts without channels, name and region, says so, and saves nothing until it opens again and can read the file. So it can only send after the user has confirmed a region, for this run. `--check` and the relay say it too.
- **The end of a turn** that waits for a clear channel is for those who could hear it when Space went down. When the channel, the membership, the region or the settings of the radio change before it is out, it is thrown away, and a notice says so.
- **Speech of a channel that the user leaves** ends at once, with all that waits for the codec and the player. Back in the channel, the same turn goes on with its next packet.
- **A chip that doesn't finish** a packet is set to listen again after its time, and the text counts as not sent.
- **A chip that doesn't answer** for a second stops everything that sends, as [above](#when-the-chip-doesnt-answer). Chat and Talk name the key that sets it up again. In a game the relay ends and says why.
- **An antenna switch that doesn't turn on** opens no radio, in the app, in `--check` and in the relay. `--check` shows its registers before and after.
- **An unknown region** in `QUBIX_LORA_REGION` opens no radio, in the app and in `--check`. Without any region `--check` does look for the cap, and only receives.
- **A record of the airtime that can't be written** stops sending in a region with a limit.

## Run and Test

```sh
./qubix test messages
QUBIX_LORA_SIM=peer ./qubix run messages    # The emulator with a simulated peer, which follows you into each channel.
QUBIX_LORA_SIM=peer QUBIX_MESSAGES_RADIO=sub-ghz ./qubix run messages    # The same over Sub-GHz.
```

Voice needs `codec2` on your computer; on macOS, `brew install codec2` has it. `QUBIX_AUDIO_IN=speech.wav` stands in for the microphone, and
`QUBIX_LORA_FAULTS=loss=20,late=100,busy=10` adds trouble. **The peer talks aloud in a made-up voice,** also when nobody has said anything. `QUBIX_AUDIO_OUT=none` keeps it silent. Two copies hear each other when `QUBIX_LORA_SIM` names the same folder for both. Up to five can run at once. Take a new, empty folder for each try: the files of copies that have ended stay in it. The first byte of each file has the lock of its copy and is never read, because Windows keeps locked bytes from everyone else. Then come 8 random bytes, so that a copy with the number of an earlier one is heard from its first packet on.
The tests join channels with keys, send through a lossy link, replay recorded packets, and flip each bit of a locked one. The lock is checked with the example
of RFC 8439, and one key was compared with that of OpenSSL. Made-up chips answer both drivers, and fail at each step of their setup. The end of a turn is followed to listeners in every other channel, over both radios. **No device has received speech from another one over real caps yet.**

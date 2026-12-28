# Aircraft

Aircraft receives the radio messages of the aircraft nearby and shows them on a radar and in a list. [How to Use It](../../docs/1-using-qubix-os/6-apps/13-aircraft.md) ·
[Design and Decisions](../../docs/3-changing-qubix-os/4-apps/19-aircraft.md)

## The Receiver

The app needs a USB stick with the chip **RTL2832U**, and an antenna for 1090 MHz. The screen names the balanced choice. [Hardware](../../docs/3-changing-qubix-os/5-hardware.md#usb-receivers) has the facts and their sources, and
[the guide](../../docs/1-using-qubix-os/6-apps/14-radio.md#set-up-the-receiver) says how to connect one.

| Choice | Stick | Tuner | Why |
| --- | --- | --- | --- |
| Budget | Nooelec NESDR Mini 2 | R820T2 | It comes with a small antenna. Its frequency drifts more, and its socket for antennas is MCX. |
| Balanced | RTL-SDR Blog V3 | R820T2 or R860 | It is exact within about 1 ppm, has a metal case and an SMA socket, and is sold with antennas for both apps. |
| Newer | Nooelec NESDR SMArt v5 | R820T2 or R860 | It is exact within 0.5 ppm, and the maker promises less noise. |

**For Aircraft** buy the V3 `with Dipole Antenna Kit`, and take its two short rods, pushed together and upright. With the other two, [an antenna for 1090 MHz](../../docs/1-using-qubix-os/6-apps/14-radio.md#which-antenna-for-which-app) is better than their own. The same stick works for Radio, with a long antenna.

All three have a USB-A plug for the left USB-A port, with the side switch on **Host**. If one drops out, put a USB hub with its own power supply between them. No stick has been tried on this device yet.

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It chooses where the messages come from, starts the app, and has `--check`. |
| [src/mode_s.zig](src/mode_s.zig) | It checks and decodes one message. |
| [src/cpr.zig](src/cpr.zig) | It turns the short positions of the messages into latitude and longitude. |
| [src/traffic.zig](src/traffic.zig) | It has the table of aircraft with their trails. |
| [src/screen.zig](src/screen.zig) | It reads the messages on each tick, and draws the radar, the list and the details. |
| [src/samples.zig](src/samples.zig) | It writes the messages of nine invented aircraft. |
| [kit/rtl_sdr.zig](../../kit/rtl_sdr.zig) | It runs the program of the receiver, for this app and for Radio. |
| [kit/place.zig](../../kit/place.zig) | It has the place of the user, for the middle of the radar. |

## How It Works

Aircraft send **ADS-B** on 1090 MHz: short messages with their address, call sign, altitude, position and speed.

```text
rtl_adsb -> lines of text -> mode_s.zig -> cpr.zig -> traffic.zig -> screen.zig
            on a pipe        checksum,     position   table and      radar, list,
                             fields                   trails         details
```

1. The app starts `rtl_adsb`, from the Debian package `rtl-sdr`, without arguments. It runs the USB receiver and finds the messages in the signal.
2. `rtl_adsb` writes a line for each message, such as `*8D4840D6202CC371C32CE0576098;`. The digits are the 14 bytes of the message in hexadecimal.
3. Every 100 ms the app reads what waits in the pipe, without blocking. It has one thread. A line may come in pieces, but only from one start of `rtl_adsb`: what the last one left unfinished is dropped.
4. Each line changes one aircraft of the table, which is sorted by distance once a second. The screen is drawn twice a second.

### Messages

ADS-B uses the **extended squitter**, a message of 112 bits:

| Bits | Content |
| --- | --- |
| 5 | Downlink Format |
| 3 | Capability or Control Field |
| 24 | Address of the Aircraft |
| 56 | Data, Whose First 5 Bits Are the Type |
| 24 | Checksum |

Format 17 is decoded, and format 18 with the control fields 0, 1 and 6. The checksum is a CRC with the generator `0xFFF409`. A message with a wrong one is dropped, and no bit is repaired.

| Type | What Is Read |
| --- | --- |
| 1 to 4 | The call sign, with 6 bits for each letter, and the category of the aircraft are read. |
| 5 to 8 | The position, speed and track on the ground are read. |
| 9 to 18 | The position and the barometric altitude are read. The altitude has steps of 25 ft, or of 100 ft in the older Gillham code. |
| 19 | The speed, the track or heading, and the climb are read. |
| 20 to 22 | The position is read. The altitude is that of satellite navigation, and is left out. |

Other types only show that the aircraft is there.

### Positions

A position is sent in **CPR**, Compact Position Reporting: 17 bits each for latitude and longitude, which say only where in a zone the aircraft is. Messages take turns between two sets of zones, even and odd.

- **Without a known place,** an even and an odd message together give it. They may be 10 seconds apart, or 25 on the ground.
- **With a place from the last 60 seconds,** one message is enough.
- **On the ground** the zones are four times smaller, and a pair fits several places. The place of the user chooses between them. Without it such an aircraft has no position.

When a new place is farther from the last one than 2 km and 1 km for each second between them, one of the two is wrong. The app forgets both and waits for the next pair.

### In the Background

When the app leaves the front it ends `rtl_adsb`, so that another program can use the receiver, and starts it again when it is back. Its own clock goes on, so after a minute the table is empty.
[Radio](../radio/README.md#sharing-the-receiver) says how the two apps hand the receiver over.

## Files and Settings

| Name | What It Is For |
| --- | --- |
| `~/.config/qubix/place.conf`, `~/.local/state/qubix/last-fix` | They have the [place of the user](../../docs/3-changing-qubix-os/4-apps/18-satellites.md#the-users-place). |
| `~/.local/state/qubix/usb-receiver` | It has the name of the app that wants the receiver. |
| `QUBIX_ADSB` | It names a file of messages to play over and over, 200 lines a second. With `sample` the invented aircraft fly. |
| `QUBIX_RTL_ADSB` | It names a program to run in place of `rtl_adsb`. |
| `QUBIX_HARDWARE` | With `real` the app uses a receiver in the emulator too, and with `none` never. |

## Limits

| Limit | Reason |
| --- | --- |
| The table has room for 128 aircraft. | The memory is fixed. When it is full, the aircraft that was silent longest makes room. |
| An aircraft leaves 60 seconds after its last message. | A short gap is normal. |
| Its position is old after 15 seconds and goes after 60, whatever other messages come. | An old position mustn't look like a new one. |
| A trail has 24 points, at least 4 seconds apart. | It covers the last minute and a half. |
| A tick reads up to 128 KiB. | A program that never stops writing cannot block the keys. |
| A recorded file is read up to 1 MiB. The rest is left out, and the screen says so. | The buffer is fixed. |

## When Something Fails

[kit/rtl_sdr.zig](../../kit/rtl_sdr.zig) keeps the last 1,024 bytes of what `rtl_adsb` writes to its standard error, and recognises the messages of `librtlsdr` in them. So the screen can say whether the
package, the receiver or the permission is missing, or another program is using it. The app tries again every 5 seconds.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test aircraft` | It runs the tests, and then the app without a screen. |
| `zig build`, then `cd emulator && cargo run -- ../zig-out/bin/qubix-aircraft` | It shows the invented aircraft in the emulator. |
| `zig-out/bin/qubix-aircraft --check` | It does nothing in the emulator. Elsewhere it listens for ten seconds, and says what it finds of the receiver and how many messages came. |

The tests decode published example messages and compare the values. The samples write real messages with a checksum, so they pass the whole decoder. The stand-ins for the receiver are in the tests of the kit.

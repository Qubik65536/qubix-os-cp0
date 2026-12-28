# Radio

Radio plays FM broadcast, narrow FM and AM from a USB receiver, and shows the spectrum around the station. [How to Use It](../../docs/1-using-qubix-os/6-apps/14-radio.md) ·
[Design and Decisions](../../docs/3-changing-qubix-os/4-apps/20-radio.md)

## The Receiver

The app needs a USB stick with the chip **RTL2832U**, and an antenna for the band. The screen names the balanced choice. [Hardware](../../docs/3-changing-qubix-os/5-hardware.md#usb-receivers) has the facts and their sources, and
[the guide](../../docs/1-using-qubix-os/6-apps/14-radio.md#set-up-the-receiver) says how to connect one.

| Choice | Stick | Tuner | Why |
| --- | --- | --- | --- |
| Budget | Nooelec NESDR Mini 2 | R820T2 | It comes with a small antenna. Its frequency drifts more, and its socket for antennas is MCX. |
| Balanced | RTL-SDR Blog V3 | R820T2 or R860 | It is exact within about 1 ppm, has a metal case and an SMA socket, and is sold with antennas for both apps. |
| Newer | Nooelec NESDR SMArt v5 | R820T2 or R860 | It is exact within 0.5 ppm, and the maker promises less noise. |

**For Radio** buy the V3 `with Dipole Antenna Kit` or the v5 as a `Bundle`. FM needs a long antenna, about 73 cm: the two long rods of the kit, or the telescopic antenna of the bundle. The same stick works for Aircraft, [with a short antenna](../../docs/1-using-qubix-os/6-apps/14-radio.md#which-antenna-for-which-app).
A stick with a filter for 1090 MHz inside is only for Aircraft.

All three have a USB-A plug for the left USB-A port, with the side switch on **Host**. If one drops out, put a USB hub with its own power supply between them. No stick has been tried on this device yet.

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It chooses the source of the samples and the emphasis, and has `--check`. |
| [src/tuner.zig](src/tuner.zig) | It starts `rtl_tcp`, connects to it and tunes it. |
| [src/dsp.zig](src/dsp.zig) | It has the filters and demodulators. |
| [src/spectrum.zig](src/spectrum.zig) | It has the Fourier transform, and finds the level of the noise. |
| [src/chain.zig](src/chain.zig) | It joins the two, and has the squelch and the rows of the waterfall. |
| [src/speaker.zig](src/speaker.zig) | It hands the sound to the player at the right pace. |
| [src/seek.zig](src/seek.zig) | It looks for the next station. |
| [src/stations.zig](src/stations.zig) | It has the bands, the steps and the file of stations. |
| [src/screen.zig](src/screen.zig) | It has the keys and the screens, and passes the samples on. |
| [src/samples.zig](src/samples.zig) | It makes an invented band as the bytes of a receiver. |

## How It Works

The receiver sends raw samples, and the app computes the sound and the picture from them.

```text
rtl_tcp --TCP--> tuner --> channel filter --> demodulator --> squelch --> speaker --> pacat
        1.44 MHz    |      240 kHz            48 kHz                      48 kHz, mono
                    +----> Fourier transform --> spectrum, waterfall, noise, seek
```

A sample is a pair of bytes, **I and Q**, which say how strong the signal is and at which angle. All work happens in one thread, in blocks of 5 ms. A tick comes every 50 ms and takes what has arrived.

### The Connection to the Receiver

The app starts this program from the Debian package `rtl-sdr`, with a port that is free:

```sh
setpriv --pdeathsig KILL rtl_tcp -a 127.0.0.1 -p <port> -s 1440000 -n 4
```

`setpriv` makes Linux end `rtl_tcp` when the app is killed. `rtl_tcp` sends 12 bytes that start with `RTL0`, and then samples without end. A command to it is one byte and a
number of four bytes, the highest first. The app sends 1 for the frequency and 5 for the correction. It sends none for the gain, which the receiver sets itself.

The receiver is tuned 240 kHz below the station, away from the false signal in its middle. After each change the app drops 200 ms of samples, which are still from the frequency before.

The first 12 bytes can come in pieces. A new connection starts with an empty block, a new filter and an unknown noise, so that bytes of two connections never mix.

### From Samples to Sound

| Step | FM | NFM | AM |
| --- | --- | --- | --- |
| Channel Filter | 240 kHz | 240, Then 48 kHz | 240, Then 48 kHz |
| Kept on Each Side | 85 kHz | 7 kHz | 4.5 kHz |
| Demodulation | Change of the Angle | Change of the Angle | Length of the Pair |
| Full Strength | 75 kHz | 5 kHz | The Carrier |
| Sound Up To | 15 kHz | 3.4 kHz | 3.4 kHz |

- **The first filter** moves the station to the middle, and keeps every sixth sample.
- **De-emphasis** lowers the high notes that stations raise: with 50 µs for FM, or 75 µs when the time zone is in the Americas or South Korea, and from 300 Hz on for NFM.
- **The squelch** compares the channel with the noise beside it. It opens at its value, and closes when the signal stays more than 3 dB below that for 250 ms.

### The Speaker

The sound is uncompressed: signed 16-bit samples at 48 kHz in mono, on a pipe to a player. [kit/audio.zig](../../kit/audio.zig) starts `pacat`, or else `aplay`, and on macOS `ffmpeg`.

The player starts with 200 ms of silence. The clocks of the receiver and the speaker differ, so the app asks Linux once a tick how much waits in the pipe. To keep the least of each second between 40 and 160 ms, it adds or leaves out one
sample in 240.

### Spectrum and Seek

A Fourier transform of 1,024 samples runs for each block. The mean of 20 makes a row of the waterfall, ten a second. The noise is the level that a fifth of the spectrum stays below, times 1.35.

Seek reads the spectrum up to 600 kHz from its middle, and then tunes on. A station is a peak of at least 12 dB, or of the squelch if that is more. In a known band it goes around once, and elsewhere up to 25 MHz.

### In the Background

The sound goes on, and no rows are made. The noise is then measured once a second, for the squelch. Space ends `rtl_tcp` and the player.

### Sharing the Receiver

One program at a time can use the receiver. [kit/rtl_sdr.zig](../../kit/rtl_sdr.zig) does this for Radio and [Aircraft](../aircraft/README.md):

1. The app that comes to the front writes its name to `~/.local/state/qubix/usb-receiver`. When another name was there, it waits 1.2 seconds.
2. The other app reads the file four times a second. It sees the new name, ends its program and says who has the receiver.
3. When the first app lets go it deletes the file, and the other one starts again.

To end a program, the app sends `SIGTERM` every 100 ms, as `rtl_tcp` takes the first one only for the end of its connection. After 700 ms it sends `SIGKILL`.

## Files and Settings

| Name | What It Is For |
| --- | --- |
| `~/.config/qubix/radio.conf` | It has the last frequency, steps, squelches and stations. The app writes it when it leaves the front, quits, or changes a station, and only if something is new. |
| `TZ`, `/etc/localtime` | They give the time zone. |
| `QUBIX_SDR=sample` | It plays the invented band. |
| `QUBIX_RTL_TCP` | It names a program to run in place of `rtl_tcp`. |
| `QUBIX_HARDWARE` | With `real` the app uses a receiver in the emulator too, and with `none` never. |
| `QUBIX_AUDIO_OUT` | It chooses the player, or `off`. |

`radio.conf` has lines such as `station 145.500 nfm Calling Channel`. `correction` says by how many millionths the receiver is off, and is only set there.

You may edit the file while the app runs. The app compares it with what it read or wrote last:

- **When it comes to the front,** and when you open the stations, it reads a changed file again and says so. A dial that you have turned since stays.
- **When a station is saved, renamed or deleted** and the file was changed in the meantime, the app leaves it alone. Its own list goes into `radio-2.conf` beside it, or the next free number up to 99, and
  the app reads the other file. The screen says so until you press a key.

## Limits

| Limit | Reason |
| --- | --- |
| Frequencies go from 24 to 1,766 MHz. | Usual receivers have this range. |
| There is room for 64 stations, with names of up to 32 bytes. | The memory is fixed. |
| A tick takes up to half a second of samples. | The work never blocks the keys. |

## When Something Fails

- **Without a connection** after 8 seconds, or without samples for 2.5 seconds, the app ends `rtl_tcp`. It tries again every 5 seconds, and the screen says why.
- **Without a player** the picture goes on. The app tries again every 3 seconds.
- **With a mistake in `radio.conf`** the app reads up to that line at a start, names it in the list of stations, and never writes the file. If the mistake comes while the app runs, it keeps the stations that it has.
- **When `radio.conf` can't be read,** or is longer than 5 KiB, the app says so and never writes the file either. A missing file is a first start.
  In both cases the app reads the file again when it comes to the front.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test radio` | It runs the tests, and then the app without a screen. |
| `zig build`, then `cd emulator && cargo run -- ../zig-out/bin/qubix-radio` | It plays the invented band in the emulator. |
| `zig-out/bin/qubix-radio --check` | It does nothing in the emulator. Elsewhere it listens for five seconds at 98.5 MHz, and says how many samples came and how strong the signal is. |

The tests send the invented band through the whole chain and measure the tones in the sound. A small server stands in for `rtl_tcp`.

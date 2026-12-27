# Listener

Listener shows how strong radio signals are on six channels near 433 MHz, and lists short signals. It never transmits.
[How to Use It](../../docs/1-using-qubix-os/6-apps/16-listener.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/08-listener.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It turns the power on, opens the radio and runs `--check`. |
| [cc1101.zig](src/cc1101.zig) | It is the driver of the radio chip. |
| [radio.zig](src/radio.zig) | It chooses the chip or a recording. |
| [recording.zig](src/recording.zig) | It reads and plays a recording. Its first lines describe the format. |
| [bursts.zig](src/bursts.zig) | It finds short signals in the levels. |
| [readings.zig](src/readings.zig) | It writes the saved files. Its first lines describe the format. |
| [screen.zig](src/screen.zig) | It handles the keys and draws Levels, Scope and Bursts. |
| [sample.rec](src/sample.rec) | It is a sample recording, for the emulator and the tests. |

## How It Works

```text
antenna -> CC1101 -> SPI -> level in dBm -> history of 30 s -> Levels, Scope
                                               |-> bursts -> Bursts
```

1. The app opens `/dev/spidev0.1` and takes its [lock](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#one-app-at-a-time). **SPI** is the bus between
   the processor and the chip. It runs in mode 0 at 4 MHz. When another app has the lock, Listener stops here and changes nothing.
2. It turns on the [power of the cap](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#the-power-of-a-cap): the 5 V, GPIO26 for the power of the chips, and GPIO14, which
   leads the antenna to the CC1101 together with one of the chip's own pins. That pin chooses the filter for 433 MHz.
3. It checks the chip's version, `0x14` or `0x04`, and writes the settings for listening: on-off keying, and a receiver that is 203 kHz wide. The channels are 200 kHz
   apart, except 433.82 and 433.92 MHz with 100 kHz, so a signal on one of these two also shows on the other.
4. Every 100 ms it measures the channels.

### One Measurement

For each channel the driver stops the receiver, writes the frequency, starts it again, waits 3.5 ms until the level is steady, and reads the **RSSI**, the strength of
what is received. The chip gives it in half decibels, and the app turns it into **dBm**. That is a logarithmic scale: -50 is strong, and
-100 is about the noise. A value counts only when the chip says that it is receiving.

Levels and Bursts measure all six channels one after another, which takes about 21 ms. Scope measures only its own channel, so the others have a gap
for that time, and gaps are never filled. After a long pause only the newest sample is known, and the time before it is a gap.

### Bursts

A **burst** is a short signal, such as that of a remote control. It starts at the trigger of -75 dBm. It goes on while the level is at least -78 dBm, so a level
that trembles around the trigger gives one burst and not many. It ends after 200 ms below that, or when there was no sample for more than 300 ms.
Its length comes from the steady clock of the app, which nobody sets. The pulses in a burst come only from a recording, as
the driver reads levels and no data.

### Recordings

A recording is a text file with `channels`, then lines such as `rssi <ms> …` and `pulses <ms> <MHz> …`. The app checks the file first, and plays it again
from the start at its end. When it is longer than the limits below, the app plays what fits, and the screen and `--check` say what is left out.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/sub-ghz/reading-20261219-140730.txt` | It is what Enter saved from the view, as text. The name has the local time and the content UTC. A second one of the same second gets `-2`, and so on up to `-99`. |
| `~/.local/state/qubix/cap` | It has the cap that was found last, for the lock screen. The app writes it when the chip answers, also with `--check`. [Where Files Go](../../docs/2-making-apps/06-qubix-command.md#where-files-go) says what is in it. |
| `QUBIX_RADIO` | It names a recording. Without it, or with `cc1101`, the app uses the chip. |
| `QUBIX_HARDWARE` | `real` lets the app use the chip in the emulator on a Linux computer, and `none` keeps it away from the chip on the device. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| History | 300 Samples for Each Channel | That is 30 s, the width of Scope. |
| Peak | The Last 10 s | An old signal should not hide what is there now. |
| Bursts | 64 | The oldest makes room for a new one. |
| A Recording | 8 Channels, 128 Pulses in a Burst, 1 MiB | They have a fixed place in memory. |

## When Something Fails

- The screen says what is missing: the cap, its power, or the SPI device, for example `Put dtparam=spi=on in /boot/firmware/config.txt and restart.` The versions `0x00` and `0xFF` mean that no cap is there, and
  another one that it is another cap.
- After 20 ticks without a sample, which is 2 s, it says `The radio doesn't answer.` and stops asking. The list of bursts stays.
- A file that cannot be saved gives a line such as `Not Saved: ~/sub-ghz Is Read-Only`.
- Behind other apps Listener is paused and measures nothing, but keeps the cap. Another app for a radio cap then says that it is in use. At the end the chip is switched off and the pins get their old values, also after a crash.

## Run and Test

```sh
./qubix test listener       # The tests, and a run without a screen that plays sample.rec.
QUBIX_RADIO=../apps/listener/src/sample.rec ./qubix run listener    # The emulator. The path counts from emulator/.
qubix-listener --check      # On the device: the power, the chip and the first levels.
```

In the tests a stand-in for the chip has the registers of a CC1101 and answers on SPI. It also shows that the driver never sends the command to
transmit.

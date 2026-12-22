# Listener

Shows how strong radio signals are on six channels near 433 MHz. [Source](../../../apps/listener) · [how to use it](../../1-using-qubix-os/6-apps/16-listener.md)

| Levels | Scope | Bursts |
| --- | --- | --- |
| ![Six channels with 433.92 MHz selected](../../pictures/listener.png) | ![433.92 MHz over 30 seconds, with gaps where nothing was sampled](../../pictures/listener-scope.png) | ![The last five bursts with the third selected](../../pictures/listener-bursts.png) |

## What It Does Now

- **Levels** compares the channels 433.22, 433.42, 433.62, 433.82, 433.92 and 434.12 MHz, with a mark at the peak of each.
- **Scope** follows one channel over 30 seconds, one bar for each second. Bars that reach the trigger have the highlight colour.
  A second without a sample stays empty.
- **Bursts** lists short signals stronger than the trigger, -75 dBm: time, frequency, strength and age.
- **Enter** saves what you see as a text file such as `reading-20261219-140730.txt`. If that fails, the line at the bottom says why,
  such as `not saved: ~/sub-ghz is read-only`.
- The time inside a file is in UTC. The name of the file and the list have the local time.
- Without a radio the screen says what is missing: the power, the device file, or the right chip. A radio that is silent for 2
  seconds gives `The radio doesn't answer.`.

## Decisions

| Choice | Why |
| --- | --- |
| Levels and Scope share the channel, and the log keeps its selection. | You can look at the same signal in all three views. |
| The views go around with Z and C. | Each of the other two is one key away. |
| Gaps stay gaps. | Nothing was measured there. |

## How It Works

| File | What It Does |
| --- | --- |
| [cc1101.zig](../../../apps/listener/src/cc1101.zig) | The driver of the CC1101 cap: leads the antenna through the filter for 433 MHz, tunes, and reads the strength. The app turns the [power](../3-system/09-sound-light-and-radios.md) of the cap on. |
| [bursts.zig](../../../apps/listener/src/bursts.zig) | Finds bursts. One ends after 200 ms below the trigger. |
| [readings.zig](../../../apps/listener/src/readings.zig) | Writes the files. Its first lines describe the format. |
| [recording.zig](../../../apps/listener/src/recording.zig) | Plays recorded signals in place of the radio, such as `apps/listener/src/sample.rec`, named by `QUBIX_RADIO`. |
| [screen.zig](../../../apps/listener/src/screen.zig) | The three views. |

## Tested

- **Headless**, without a screen, with the recorded sample and a stand-in for the chip.
- **Not tried:** the cap. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Not built: reading the pulses of a burst from the CC1101. Only a recording has them.

**Next:** [NFC](09-nfc.md) · **Back:** [The Design of the Apps](README.md)

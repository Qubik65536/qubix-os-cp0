# Listener

Listener shows how strong radio signals are on six channels near 433 MHz. [Source](../../../apps/listener) · [How to Use It](../../1-using-qubix-os/6-apps/16-listener.md)

| Levels | Scope | Bursts |
| --- | --- | --- |
| ![Levels shows six channels, and 433.92 MHz is selected.](../../pictures/listener.png) | ![Scope shows 433.92 MHz over 30 seconds, with gaps where nothing was sampled.](../../pictures/listener-scope.png) | ![The last five bursts are listed, and the third is selected.](../../pictures/listener-bursts.png) |

## What It Does Now

- **Levels** compares the channels 433.22, 433.42, 433.62, 433.82, 433.92 and 434.12 MHz, with a mark at the peak of each.
- **Scope** follows one channel over 30 seconds, one bar for each second. Bars that reach the trigger have the highlight colour.
  A second without a sample stays empty.
- **Bursts** lists short signals stronger than the trigger, -75 dBm. It shows their time, frequency, strength and age.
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
| [cc1101.zig](../../../apps/listener/src/cc1101.zig) | It is the driver of the CC1101 cap. It leads the antenna through the filter for 433 MHz, tunes, and reads the strength. The app turns the [power](../3-system/09-sound-light-and-radios.md) of the cap on. |
| [bursts.zig](../../../apps/listener/src/bursts.zig) | It finds bursts. One ends after 200 ms below the trigger. |
| [readings.zig](../../../apps/listener/src/readings.zig) | It writes the files. Its first lines describe the format. |
| [recording.zig](../../../apps/listener/src/recording.zig) | It plays recorded signals in place of the radio, such as `apps/listener/src/sample.rec`, named by `QUBIX_RADIO`. |
| [screen.zig](../../../apps/listener/src/screen.zig) | It draws the three views. |

## Tested

- It was tested **headless**, without a screen, with the recorded sample and a stand-in for the chip.
- The cap **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Reading the pulses of a burst from the CC1101 isn't built. Only a recording has them.

**Next:** [NFC](09-nfc.md) · **Back:** [The Design of the Apps](README.md)

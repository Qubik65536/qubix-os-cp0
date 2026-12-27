# Listener

Listener shows how strong radio signals are on six channels near 433 MHz. [Source](../../../apps/listener) · [How to Use It](../../1-using-qubix-os/6-apps/16-listener.md)

| Levels | Scope | Bursts |
| --- | --- | --- |
| ![Levels shows six channels, and 433.92 MHz is selected.](../../pictures/listener.png) | ![Scope shows 433.92 MHz over 30 seconds, with gaps where nothing was sampled.](../../pictures/listener-scope.png) | ![The last five bursts are listed, and the third is selected.](../../pictures/listener-bursts.png) |

## What It Does Now

- **Levels** compares the channels 433.22, 433.42, 433.62, 433.82, 433.92 and 434.12 MHz, with a mark at the peak of each.
- **Scope** follows one channel over 30 seconds, one bar for each second. Bars that reach the trigger have the highlight colour.
  A second without a sample stays empty, also after the app was behind another one or the device was busy.
- **Bursts** lists short signals stronger than the trigger, -75 dBm. It shows their time, frequency, strength and age.
- **Enter** saves what you see as a text file such as `reading-20261219-140730.txt`. If that fails, the line at the bottom says why,
  such as `Not Saved: ~/sub-ghz Is Read-Only`.
- The time inside a file is in UTC. The name of the file and the list have the local time.
- Without a radio the screen says what is missing and what to connect: the cap, another cap in its place, the power, or the device file. What the chip answered stands below, smaller. A radio that is silent for 2
  seconds gives `The radio doesn't answer.`. While another app has the cap it says so, and changes nothing on the cap.
- In the emulator it doesn't look for a cap. A recording or `QUBIX_HARDWARE=real` changes that. When a recording is too long to be played whole, the screen says so.

## Decisions

| Choice | Why |
| --- | --- |
| Levels and Scope share the channel, and the log keeps its selection. | You can look at the same signal in all three views. |
| The views go around with Z and C. | Each of the other two is one key away. |
| Gaps stay gaps. A burst ends at a gap of more than 0.3 seconds. | Nothing was measured there, so nobody knows whether the signal went on. |
| Lengths and ages come from the steady clock, and only the time of day from the real one. | The network can set the real clock while Listener runs. A length from it could even be negative. |

## How It Works

[The README of the program](../../../apps/listener/README.md) explains the source files, the radio chip, how a level is measured, bursts and recordings.

## Tested

- It was tested **headless**, without a screen, with the recorded sample and a stand-in for the chip.
- The cap **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Reading the pulses of a burst from the CC1101 isn't built. Only a recording has them.

**Next:** [NFC](09-nfc.md) · **Back:** [The Design of the Apps](README.md)

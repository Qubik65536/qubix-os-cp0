# Scope

Scope shows a tuner, a waveform and a spectrum of what the microphone hears. [Source](../../../apps/scope) · [How to Use It](../../1-using-qubix-os/6-apps/24-scope.md)

| Tuner | Waveform | Spectrum |
| --- | --- | --- |
| ![The tuner reads 446 Hz as A4, 23 cents sharp.](../../pictures/scope.png) | ![A clipped tone of 440 Hz has flat peaks.](../../pictures/scope-wave.png) | ![The spectrum shows 446 Hz with its harmonics.](../../pictures/scope-spectrum.png) |

## What It Does Now

- **Tuner** names the nearest note, and how far off the sound is in cents. A cent is one hundredth of a semitone. It hears the
  range of a piano, from A0 to C8, and otherwise says `No Steady Pitch`. With several tones at once, it may name another one than you expect.
- **Waveform** shows the sound over time. Flat peaks mean that it is too loud for the input, which is called **clipping**.
- **Spectrum** shows how strong each frequency is, and holds a peak for one second.
- **F X** move the **gate** in steps of 6 dB, from -90 to -6 dBFS. dBFS counts down from the loudest value that a sample can have. A quieter sound gives
  `Below the Gate` in place of a note. The spectrum shows the gate as a dashed line.
- **A** chooses [a microphone](../3-system/09-sound-light-and-radios.md#outputs-and-microphones) for Scope alone, and opens it at once.
- The line of readings ends in `Live`, `Hold` or `Clip`.

## Decisions

| Choice | Why |
| --- | --- |
| Space freezes the samples, not the picture. | All three views then show the same moment. |
| The tuner uses the method YIN, which looks for the time after which the sound repeats. | It still works when the peaks are cut flat. |
| `Live`, `Hold` and `Clip` stand in the line of readings. | The title bar keeps the state of the device. |
| The app draws its plots itself. | The kit's chart has no logarithmic scale for frequencies, no grid and no held peak. |

## How It Works

The [README of Scope](../../../apps/scope/README.md) explains the code: the samples, how the tuner finds a pitch, the spectrum, and the limits.

## Tested

- It was tested **headless**, without a screen, with 440 Hz, 446 Hz, silence and a clipped tone.
- Known tones **haven't been tried** on the device. They are [to check](../5-hardware.md).

**Next:** [Tracker](15-tracker.md) · **Back:** [The Design of the Apps](README.md)

# Scope

## Design

| Tuner | Waveform | Spectrum |
| --- | --- | --- |
| ![446 Hz read as A4, 23 cents sharp](../../pictures/scope.png) | ![A clipped 440 Hz tone with flat peaks](../../pictures/scope-wave.png) | ![The spectrum of 446 Hz with its harmonics](../../pictures/scope-spectrum.png) |

**Built: the first version.** The tuner finds the pitch with the YIN method, from the lowest
note of a piano to the highest, A0 to C8; outside that range it says `No steady pitch`. The waveform
triggers on a rising edge and shows clipping, and the spectrum comes from an FFT with a Hann
window and a one-second peak hold. Space freezes all three views on the same samples, and
F/X move the gate, the noise threshold, in steps of 6 dB. Below it the frequency and the
note show `--`, and the tuner says `Below the gate`. The line of readings ends with the state,
`LIVE`, `HOLD` or `CLIP`, as the title bar keeps the device status; the spectrum shows the gate
as a dashed line and its level under the plot. The three plots are the app's own drawing,
as the kit's chart has no logarithmic frequency scale, grid or peak hold. Tested headless
with 440 Hz, 446 Hz, silence and a clipped tone.

Three full-screen views share the same microphone input. Press `Z` or `C`
to change views. Space freezes the current samples so you can inspect the same instant
in each view. Press Space again to resume.

| Sketch · Tuner | Sketch · Waveform | Sketch · Spectrum |
| --- | --- | --- |
| ![A tone 24 cents above A4](../../pictures/sketch-scope-tuner.png) | ![A clipped signal with flat peaks](../../pictures/sketch-scope-wave.png) | ![A 446 Hz peak and its harmonics](../../pictures/sketch-scope-spectrum.png) |

- **Tuner** shows the nearest note to the strongest frequency. A cent is one hundredth
  of a semitone. With several tones, the strongest one may be a harmonic.
- **Waveform** shows how the signal changes over time. Flat peaks can indicate clipping.
- **Spectrum** shows the level in each frequency band and briefly holds recent peaks.

Press `F` or `X` to raise or lower the noise threshold. Hide the note and frequency
below it. The level is in dBFS, decibels relative to the digital maximum.
Check the readings with [known signals on the device](../hardware.md#to-check).

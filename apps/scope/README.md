# Scope

Scope shows what the microphone hears as a tuner, a waveform or a spectrum.
[How to Use It](../../docs/1-using-qubix-os/6-apps/24-scope.md) · [Design](../../docs/3-changing-qubix-os/4-apps/14-scope.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It opens the microphone and starts the app. |
| [scope.zig](src/scope.zig) | It collects the samples, and has the three views and the keys. |
| [pitch.zig](src/pitch.zig) | It finds the pitch of the sound, and its note. |
| [fft.zig](src/fft.zig) | It splits the sound into its frequencies. |

## How It Works

```text
Microphone ─> parec ─> pipe ─> last 4,096 samples ─┬─> peak ───> clipping, gate
                                                   ├─> YIN ────> Tuner
                                                   ├─> trigger ─> Waveform
                                                   └─> FFT ────> Spectrum
```

### The Samples

[kit/audio.zig](../../kit/audio.zig) starts `parec`, a program of the sound service, or `arecord` without it. It sends PCM, plain samples: 48,000 a second, one
channel, 16 bits. The app keeps the last 4,096, which is 85 ms of sound.

A [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) every 50 ms takes all that has arrived and analyses it, for all three views at once. **Space** freezes the samples, once some have come. The ticks then come every
200 ms and still empty the pipe, so nothing old shows up later.

### Tuner

The tuner uses the method **YIN**. It compares the sound with a copy of itself that is moved by a growing time. Where the two differ least, the sound repeats, and that time is one
period. The app takes the first dip below 0.15 of the average difference, or else the deepest one below 0.4. A parabola through the points around it gives a value between
two samples, and later repeats make it more exact.

The note comes from equal temperament, twelve equal semitones in an octave, with A4 at 440 Hz. A **cent** is a hundredth of a semitone. Below 3 cents the app says `In Tune`.

### Waveform

The view shows 10 ms, or 480 samples. It starts where the sound rises through zero, which is the **trigger**, so a steady tone stands still. At least four samples close to the largest
value, 32,700 of 32,767, count as clipping.

### Spectrum

A **fast Fourier transform** (FFT) tells how strong each frequency is. A Hann window first fades the block at both ends, so that its edges add no frequencies of their own. The result has 2,048 steps of
about 11.7 Hz. They become 76 bars on a logarithmic scale from 40 Hz to 24 kHz, and each bar shows its loudest step. The scale goes from -80 to 0 dBFS, where 0 is the loudest possible sine. A
peak stays for one second and then falls by 30 dB a second.

### The Gate

A sound with a peak below the gate gets no note. The gate starts at -54 dBFS. After a change the frozen samples are analysed again.

### Behind Other Apps

The system pauses Scope, as it does most apps. See [How Apps Run](../../docs/3-changing-qubix-os/3-system/15-how-apps-run.md).

## Files and Settings

The app reads and writes no files, and forgets the gate at the end.

| Variable | What It Does |
| --- | --- |
| `QUBIX_AUDIO_IN` | It replaces the microphone: `tone:446`, `tone:440:clip`, `tone:220:bursts`, `silence` or a WAV file with 16 bits. |
| `QUBIX_AUDIO_DEVICE` | It names an ALSA device, which `arecord` then uses. ALSA is the sound system of the Linux kernel. |

## Limits

| Limit | Why |
| --- | --- |
| The tuner hears 27 to 5,000 Hz. | It is a little more than the range of a piano. The lowest note needs most of the 4,096 samples. |
| The tuner names one note. | YIN looks for one period. With several tones it may name another note than you expect. |
| A WAV file has up to 16 MB. | It is read into fixed memory, and played in a loop. |

## When Something Fails

- Without a microphone the app says `There is no sound to show.` and why, such as `Install pulseaudio-utils to record.` It tries again when it is opened again.
- A sound without a clear period, such as noise, gives `No Steady Pitch`.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=scope QUBIX_AUDIO_IN=tone:446 cargo run
```

The tuner shows A4 and 23 cents sharp.

`./qubix test scope` runs the tests, as `zig build test` does in this folder. They compare the FFT with the plain formula, and check the tuner in every octave of a piano, also with
harmonics, noise and clipping. A shell script stands in for `arecord`. Then the real program runs without a screen and shows a clipped tone in every view.

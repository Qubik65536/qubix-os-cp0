# Recorder

Recorder records notes from the microphone, and plays them back sentence by sentence. [Source](../../../apps/recorder) · [How to Use It](../../1-using-qubix-os/6-apps/06-recorder.md)

| Recording | Timed Notes |
| --- | --- |
| ![A new recording is at 0:07, with its waveform.](../../pictures/recorder.png) | ![In the packing list, Bring the spare battery is selected at 0:03.](../../pictures/timed-notes.png) |

## What It Does Now

- **Timed Notes** is the transcript: the sentences of a recording, each with its time. Enter plays from the selected one, and
  Enter again pauses.
- A recording that ends by itself is saved and says why: the card is full, the microphone stopped, or 30 minutes are over.
- Without the speech program or its model the recording still plays, and the screen says which one is missing. T looks for both again.
- Speech becomes text on the device, and nothing is ever downloaded.
- Holding R or Space counts as one press.
- It goes on recording behind other apps.
- A transcript that fails or is cancelled leaves the recording as it is.

## Decisions

| Choice | Why |
| --- | --- |
| The sound is saved first, and only then turned into text. | A failed transcript must not cost the recording. |
| Esc during a recording asks, and goes on recording meanwhile. **Keep** is selected, so Enter keeps recording. Esc again discards. | A stray Enter loses nothing. The first Esc already asked. |
| The first 100 ms are left out. | The microphone starts with a loud click. |
| A recording gets its name only when it is whole. One that a crash cut short is recovered at the next start. | You never see half a file. |

## How It Works

Recordings are WAV files with one channel, 16 bits and 16 kHz, named by their start, such as `2026-12-20-140712.wav`. The transcript has
the same name with `.txt`.

| File | What It Does |
| --- | --- |
| [recorder.zig](../../../apps/recorder/src/recorder.zig) | It draws the screens. |
| [recordings.zig](../../../apps/recorder/src/recordings.zig) | It has the folder, the list, and the hidden file of a recording that isn't finished. |
| [player.zig](../../../apps/recorder/src/player.zig) | It hands the sound to the player as it needs it, so a long recording starts at once. |
| [speech.zig](../../../apps/recorder/src/speech.zig) | It runs `whisper-cli`. The model is the line `speech-model` of `settings.conf`, or else the first of three files that its head lists. |
| [transcript.zig](../../../apps/recorder/src/transcript.zig) | It makes sentences from the timed pieces of the program. |

The sound goes through [kit/audio.zig](../../../kit/audio.zig): `parec` and `pacat` on the device, or `arecord` and `aplay` without them.

## Tested

- It was tested **headless**, without a screen, with tones and a stand-in for the speech program.
- Turning real speech into text **hasn't been tried**. How long it takes on the device and how much memory it needs is
  [to check](../5-hardware.md), so no model and no language is chosen yet.

**Next:** [Scope](14-scope.md) · **Back:** [The Design of the Apps](README.md)

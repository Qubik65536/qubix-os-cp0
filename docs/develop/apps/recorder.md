# Recorder

Records notes from the microphone, and plays them back sentence by sentence. [Source](../../../apps/recorder) · [how to use it](../../use/apps/recorder.md)

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](../../pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](../../pictures/timed-notes.png) |

## What it does now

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
| The sound is saved first, and only then turned into text | A failed transcript must not cost the recording |
| Esc during a recording asks, and goes on recording meanwhile. **Keep** is selected, so Enter keeps recording. Esc again discards | A stray Enter loses nothing. The first Esc already asked |
| The first 100 ms are left out | The microphone starts with a loud click |
| A recording gets its name only when it is whole. One that a crash cut short is recovered at the next start | You never see half a file |

## How it works

Recordings are WAV files with one channel, 16 bits and 16 kHz, named by their start, such as `2026-12-20-140712.wav`. The transcript has
the same name with `.txt`.

| File | What it does |
| --- | --- |
| [recorder.zig](../../../apps/recorder/src/recorder.zig) | the screens |
| [recordings.zig](../../../apps/recorder/src/recordings.zig) | the folder, the list, and the hidden file of a recording that isn't finished |
| [player.zig](../../../apps/recorder/src/player.zig) | hands the sound to the player as it needs it, so a long recording starts at once |
| [speech.zig](../../../apps/recorder/src/speech.zig) | runs `whisper-cli`. The model is the line `speech-model` of `settings.conf`, or else the first of three files that its head lists |
| [transcript.zig](../../../apps/recorder/src/transcript.zig) | makes sentences from the timed pieces of the program |

The sound goes through [kit/audio.zig](../../../kit/audio.zig): `parec` and `pacat` on the device, or `arecord` and `aplay` without them.

## Tested

- **Headless**, without a screen, with tones and a stand-in for the speech program.
- **Not tried:** turning real speech into text. How long it takes on the device and how much memory it needs is
  [to check](../hardware.md), so no model and no language is chosen yet.

Next: [Scope](scope.md) · [All apps](README.md)

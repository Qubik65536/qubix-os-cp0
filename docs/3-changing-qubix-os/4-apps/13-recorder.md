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
| Esc during a recording asks, and goes on recording meanwhile. **Keep** is selected, so Enter keeps recording. Esc again discards, and the hint says `Esc Discard`. | A stray Enter loses nothing. The first Esc already asked. |
| A held Esc only asks. It takes a new press to discard. | Holding Esc also goes Home, and that must not cost a take. |
| The first 100 ms are left out. | The microphone starts with a loud click. |
| A recording gets its name only when it is whole. One that a crash cut short is recovered at the next start. | You never see half a file. |
| Only a file with the name and the header of a take is recovered. | Someone may keep unfinished files of other programs in this folder. |

## How It Works

The [README of Recorder](../../../apps/recorder/README.md) explains the code: the recording format, the files, speech to text and its models, and the limits.

## Tested

- It was tested **headless**, without a screen, with tones and a stand-in for the speech program.
- Turning real speech into text **hasn't been tried**. How long it takes on the device and how much memory it needs is
  [to check](../5-hardware.md), so no model and no language is chosen yet.

**Next:** [Scope](14-scope.md) · **Back:** [The Design of the Apps](README.md)

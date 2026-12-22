# Recorder

## Design

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](../../pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](../../pictures/timed-notes.png) |

**Built: the first version.** Recordings are 16 kHz WAV files in `~/recordings`, named by
the local time they started and written whole before they appear, and a take cut short by a
crash is recovered. The first 100 ms are left out: the microphone starts with a loud click.
A take that ends by itself, because the card is full, the microphone stopped or 30 minutes
are over, is saved and says why. A take without any sound data leaves no recording. The list
shows the newest 200. Playing hands the player the samples as it needs them, so a long
recording starts at once. Timed Notes uses `whisper-cli` when it and a speech model are
installed and never downloads anything; without them the recording still plays, and the
screen says which one is missing. On the device the microphone is read with `parec` and
played with `pacat`, or `arecord` and `aplay` without them; in the emulator `QUBIX_AUDIO_IN`
gives a WAV file or a tone. It keeps recording in the background while another app is in
front. B lists the recordings, Z/C seek by five seconds and T starts the transcript again,
after looking for the program and the model anew. Esc during a take asks
with `kit.Confirmation` while it goes on recording: Keep starts selected, so Enter keeps
recording, and Esc again or Discard drops the take, because the question names Discard as
the answer Esc gives (`esc discard`). Until it is answered, R and Space save
nothing. Short messages, such as `Saved.`, show as a notification for
three seconds. While a transcript is made, a spinner turns beside the time it has taken.
Tested headless with tones and a stand-in for the speech program; no speech has been
transcribed yet.

Timed Notes lets you replay a sentence by selecting it in the transcript.
Press `R` or Space to start a recording. Press either key again to save.
Holding the key counts as one press, and each new press counts, even if the last release
never arrived. Esc asks before discarding a take.
The recorder saves the audio first, then automatically transcribes it on the device.

| Sketch · Recording | Sketch · Timed Notes |
| --- | --- |
| ![Waveform and elapsed time while recording a note](../../pictures/sketch-recorder.png) | ![Packing list with the sentence about the spare battery selected at 0:03](../../pictures/sketch-timed-notes.png) |

Press `F` or `X` to select a line and Enter to play from its timestamp. Enter pauses
playback. In the example, selecting the second line skips straight to “Bring the spare
battery.” Press `B` to browse saved recordings.

If transcription is cancelled, fails or needs a missing speech model, keep the audio
playable. Seek with `Z` and `C` and press `T` to retry transcription. The speech model
and supported languages remain open pending [device tests](../hardware.md#to-check).

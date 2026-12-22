# Recorder

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](../../pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](../../pictures/timed-notes.png) |

Recorder records sound from the microphone, such as a talk or an idea. With an extra program it also writes down what was
said; this is called **Timed Notes**.

## Keys

| Key | What It Does |
| --- | --- |
| **R** or **Space** | Start recording · stop and save. |
| **Enter** | Play or pause. |
| **Z C** | 5 seconds back or forward. |
| **F X** | Choose a line of text, to play from there. |
| **B** | The list of recordings: F X choose, Enter opens, Esc goes back. |
| **T** | Turn the speech into text. |
| **Esc** | Leave Recorder |

## How To

### Record

1. Press **R**. The time counts and the waves show the sound.
2. Press **R** again. The recording is saved and opens.

You can use other apps while it records. Hold Esc to go Home.

To throw a recording away, press **Esc** while it records. A question comes, and it goes on recording meanwhile. **Keep** is
selected. A second Esc discards it.

### Listen

1. Recorder opens with your newest recording. For another one press **B**, choose it and press **Enter**.
2. Press **Enter** to play and to pause.

### Turn Speech into Text

This needs a program and a model that don't come with Qubix OS. For people who know the command line:

1. Install `whisper-cli`, the program of the whisper.cpp project.
2. Make the folder `~/.local/share/whisper`, and put the model `ggml-base.en.bin` in it, or the smaller
   `ggml-tiny.en.bin`. Both understand English.
3. Record something. The text comes by itself afterwards. For an older recording press **T**.

Everything happens on the device. Esc cancels the work, and you can listen meanwhile.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `No speech-to-text program.` | `whisper-cli` is missing. Recording works without it. |
| `No speech model found.` | Put a model in the folder above. |
| `No speech found in this recording.` | Speak nearer to the microphone. |
| `The card is full: the take was saved.` | Recording has stopped, and what you had is saved. Delete files you don't need. |
| `Can't write to the recordings folder.` | Recorder can't use `~/recordings`. Your user has to be able to write there. |

## Good to Know

- **Files:** WAV files in `~/recordings`. Delete them in [Files](01-files.md).
- **Limits:** 30 minutes for one recording, about 58 MB. Then it is saved by itself. The list shows the newest 200.
- **If the device turns off** while it records, the next start of Recorder saves what is there.

## Not Yet

Turning real speech into text hasn't been tried yet.

**Next:** [Store](07-store.md) · **Back:** [The Apps](README.md)

# Recorder

| Recording | Timed Notes |
| --- | --- |
| ![A new recording is at 0:07, with its waveform.](../../pictures/recorder.png) | ![In the packing list, Bring the spare battery is selected at 0:03.](../../pictures/timed-notes.png) |

Recorder records sound from the microphone, such as a talk or an idea. With an extra program it also writes down what was
said; this is called **Timed Notes**.

## Keys

| Key | What It Does |
| --- | --- |
| **R** or **Space** | Start recording, or stop and save. |
| **Enter** | Play or pause. |
| **Z C** | Go 5 seconds back or forward. |
| **F X** | Choose a line of text, to play from there. |
| **B** | Open the list of recordings. There F X choose, Enter opens and Esc goes back. |
| **T** | Turn the speech into text. |
| **Esc** | Leave Recorder. |

## How To

### Record

1. Press **R**. The time counts and the waves show the sound.
2. Press **R** again. The recording is saved and opens.

You can use other apps while it records. Hold Esc to go Home.

To throw a recording away, press **Esc** while it records. A question comes, and it goes on recording meanwhile. **Keep** is
selected. Press Esc a second time to discard it. Holding Esc doesn't.

### Listen

1. Recorder opens with your newest recording. For another one press **B**, choose it and press **Enter**.
2. Press **Enter** to play and to pause.

### Turn Speech into Text

This needs a program and a model that don't come with Qubix OS. These steps are for people who know the command line:

1. Install `whisper-cli`, the program of the whisper.cpp project.
2. Make the folder `~/.local/share/whisper`, and put the model `ggml-base.en.bin` in it, or the smaller
   `ggml-tiny.en.bin`. Both understand English.
3. Record something. The text comes by itself afterwards. For an older recording press **T**.

Everything happens on the device. Esc cancels the work, and you can listen meanwhile.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There is no speech-to-text program.` | `whisper-cli` is missing. Recording works without it. |
| `There is no speech model.` | Put a model in the folder above. |
| `There is no speech in this recording.` | Speak nearer to the microphone. |
| `The card is full: the take was saved.` | Recording has stopped, and what you had is saved. Delete files you don't need. |
| `Recorder can't write to ~/recordings.` | Your user has to be able to write in this folder. |

## Good to Know

- **Files:** Recordings are WAV files in `~/recordings`. Delete them in [Files](01-files.md).
- **Limits:** One recording has up to 30 minutes, about 58 MB. Then it is saved by itself. The list shows the newest 200.
- **If the device turns off** while it records, the next start of Recorder saves what is there. It leaves
  unfinished files of other programs alone.

## Not Yet

Turning real speech into text hasn't been tried yet.

**Next:** [Store](07-store.md) · **Back:** [The Apps](README.md)

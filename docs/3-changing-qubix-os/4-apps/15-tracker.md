# Tracker

Tracker makes a loop of chip music on one screen. [Source](../../../apps/tracker) · [How to Use It](../../1-using-qubix-os/6-apps/23-tracker.md)

![The sample pattern is playing at step 05.](../../pictures/tracker.png)

## What It Does Now

- The grid has four parts, one in each row: Lead, Echo, Bass and Drum. Its 16 columns are the steps, in groups of four.
- The line below the grid names the selected step, its part, its note and its sound.
- `+` and `-` change a note by a semitone, from C1 to C7. In the drum row they go through kick, snare, hat and tom.
- It plays on behind other apps.
- The title has the name of the pattern and its speed, such as `tracker / p01 120 bpm`.

## Decisions

| Choice | Why |
| --- | --- |
| One screen has everything. | You see and change the whole loop at once. |
| The app makes its sound itself, always the same from the same pattern. | Tests can compare it. |
| The pattern is a small text file. | You can read it and change it by hand. |
| A file that can't be read whole stays as it is, and `--export` then writes nothing. | The app shows its sample then, and an export of another tune is no export. |

## How It Works

| File | What It Does |
| --- | --- |
| [pattern.zig](../../../apps/tracker/src/pattern.zig) | It has the pattern and its file. Its first lines describe the format. |
| [synth.zig](../../../apps/tracker/src/synth.zig) | It makes the sound at 44.1 kHz from two square waves, a triangle, and a drum of noise and a falling tone. The square waves are band-limited, so high notes stay clean. |
| [player.zig](../../../apps/tracker/src/player.zig) | It makes the sound a little ahead, and says which step is heard now. |
| [screen.zig](../../../apps/tracker/src/screen.zig) | It has the grid and the keys. |
| [wav.zig](../../../apps/tracker/src/wav.zig) | `qubix-tracker --export song.wav 8` writes the loop 8 times into a file. Without a number it writes it 4 times. |

## Tested

- The exported sound was measured.
- Listening to it on the device **hasn't been tried**.

**Next:** [Store](16-store.md) · **Back:** [The Design of the Apps](README.md)

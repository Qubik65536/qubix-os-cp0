# Tracker

Tracker makes a loop of chip music on one screen. [Source](../../../apps/tracker) · [How to Use It](../../1-using-qubix-os/6-apps/23-tracker.md)

![The sample pattern is playing at step 05.](../../pictures/tracker.png)

## What It Does Now

- The grid has four parts, one in each row: Lead, Echo, Bass and Drum. Its 16 columns are the steps, in groups of four.
- The line below the grid names the selected step, its part, its note and its sound.
- `+` and `-` change a note by a semitone, from C1 to C7. In the drum row they go through kick, snare, hat and tom.
- It plays on behind other apps.
- The title has the name of the pattern and its speed, such as `Tracker / P01 120 BPM`.

## Decisions

| Choice | Why |
| --- | --- |
| One screen has everything. | You see and change the whole loop at once. |
| The app makes its sound itself, always the same from the same pattern. | Tests can compare it. |
| The pattern is a small text file. | You can read it and change it by hand. |
| A file that can't be read whole stays as it is, and `--export` then writes nothing. | The app shows its sample then, and an export of another tune is no export. |
| `--export` refuses a name that is taken, unless `--replace` follows. | The file may be a recording that exists only once. A script that exports again says so in one word. |
| Tracker reads the file again when it comes to the front. If the file changes while you edit, your pattern goes into `p01-2.txt`, which only you can read. | The tempo is changed in Editor. Neither that change nor a note may get lost, and a question would stop the music. |
| `--replace` puts the new file in place only when it is complete. | A full card must not cost the old recording. |
| The pattern file is made by the first change, not by looking at the sample. | The home folder stays free of files that nobody asked for. |

## How It Works

The [README of Tracker](../../../apps/tracker/README.md) explains the code: the pattern file, the synthesizer, playing, and the export.

## Tested

- The exported sound was measured.
- Listening to it on the device **hasn't been tried**.

**Next:** [Store](16-store.md) · **Back:** [The Design of the Apps](README.md)

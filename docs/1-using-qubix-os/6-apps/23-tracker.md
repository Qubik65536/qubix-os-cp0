# Tracker

![The sample pattern plays at step 05.](../../pictures/tracker.png)

Tracker makes a short piece of music that repeats, a **loop**. It has three melody parts and a drum, with 16 steps each.

## Keys

| Key | What It Does |
| --- | --- |
| **F X** | Choose the part: Lead, Echo, Bass or Drum. |
| **Z C** | Choose the step. |
| **Enter** | Add a note, or take it away. |
| **+** · **-** | Make the note higher or lower. For the drum, change between kick, snare, hat and tom. |
| **Space** | Play or stop. |
| **Esc** | Stop and leave. **Hold** it to go Home while the loop plays on. |

## How To

### Make a Loop

1. Press **Space**. The loop plays, and a line shows the step that you hear.
2. Move to an empty step and press **Enter**. The note sounds each time the loop comes to it.
3. Press **+** or **-** until you like it. The bottom line names the note, such as `E5`.

Everything is saved at once.

### Change the Speed

1. Change a note, if you haven't yet. The file with your loop is made then.
2. Leave Tracker with **Esc**.
3. In [Files](01-files.md) open `tracker`, then `p01.txt`. It opens in [Editor](02-editor.md).
4. Change the number in the line `tempo 120`. It is in beats a minute, from 40 to 240.
5. Save with **Ctrl+S**, and open Tracker again.

### Make a Sound File of It

Type this in [Terminal](21-terminal.md):

```sh
/usr/lib/qubix/qubix-tracker --export song.wav
```

`song.wav` is then in your home folder. Move it into `Music` to hear it in [Music](04-music.md).

Tracker doesn't write over a file. Choose another name for the next one, or add `--replace` at the end of the line to replace it.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| You see `Error on Line` and a number. | You changed `p01.txt`, and that line has a mistake. Correct it. Tracker doesn't save over the file until then. |
| Terminal says `nothing exported` and `is already there`. | A file has this name. Choose another one, or add `--replace`. |

## Good to Know

- **File:** The loop is in `~/tracker/p01.txt`.
- **Limits:** Tracker has one loop. Notes go from C1 to C7.

**Next:** [Scope](24-scope.md) · **Back:** [The Apps](README.md)

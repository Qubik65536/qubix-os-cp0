# Tracker

![The sample pattern playing at step 05](../../pictures/tracker.png)

Tracker makes a short piece of music that repeats, a **loop**. It has three melody parts and a drum, with 16 steps each.

## Keys

| Key | What it does |
| --- | --- |
| **F X** | choose the part: Lead, Echo, Bass, Drum |
| **Z C** | choose the step |
| **Enter** | add a note, or take it away |
| **+** · **-** | the note higher · lower. For the drum: kick, snare, hat, tom |
| **Space** | play · stop |
| **Esc** | stop and leave. **Hold** it to go Home while the loop plays on |

## How to

### Make a loop

1. Press **Space**. The loop plays, and a line shows the step that you hear.
2. Move to an empty step and press **Enter**. The note sounds each time the loop comes to it.
3. Press **+** or **-** until you like it. The bottom line names the note, such as `E5`.

Everything is saved at once.

### Change the speed

1. Leave Tracker with **Esc**.
2. In [Files](files.md) open `tracker`, then `p01.txt`. It opens in [Editor](editor.md).
3. Change the number in the line `tempo 120`. It is in beats a minute, from 40 to 240.
4. Save with **Ctrl+S**, and open Tracker again.

### Make a sound file of it

Type this in [Terminal](terminal.md):

```sh
/usr/lib/qubix/qubix-tracker --export song.wav
```

`song.wav` is then in your home folder. Move it into `Music` to hear it in [Music](music.md).

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `Error on line` and a number | You changed `p01.txt`, and that line has a mistake. Correct it. Tracker doesn't save over the file until then |

## Good to know

- **File:** `~/tracker/p01.txt`.
- **Limits:** one loop. Notes go from C1 to C7.

Next: [Scope](scope.md) · Back to [The apps](README.md)

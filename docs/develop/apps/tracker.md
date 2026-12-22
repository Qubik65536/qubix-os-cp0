# Tracker

## Design

| Playing |
| --- |
| ![The sample pattern playing at step 05](../../pictures/tracker.png) |

**Built: the first version.** Four parts by 16 steps, saved in `~/tracker/p01.txt` after
each edit. The sound is made by the app: band-limited square waves, a triangle and a noise
drum, mixed so it never clips. On the device it plays through `pacat`; on macOS through
`afplay`. `tracker --export song.wav` writes the loop to a file. It keeps playing in the
background while another app is in front. `+` and `-` change a note by a semitone, or a drum
hit to the next or previous sound: kick, snare, hat and tom. The title names the pattern and
its tempo, `tracker / p01 120 bpm`, beside the device status. A file that can't be read
whole is left as it is, and `--export` then writes nothing. Tested by measuring the
exported sound; nobody has listened to it on the device yet.

Edit a repeating pattern on one screen. Each row is a musical part.
The 16 columns are steps in time, read from left to right in groups of four.
A filled cell plays a note or drum hit. The line below the grid shows the selected
step, part, pitch and sound.

![Sketch of the four-part step grid with E5 selected on the first step of the lead](../../pictures/sketch-tracker.png)

Use `F/X` to change parts and `Z/C` to move between steps. Enter adds or removes
a note. Press `+` or `-` to change the pitch by a semitone or choose a different
drum sound. Space starts or stops the loop. For example, raise the first note
three semitones from E5 to G5, then add a drum hit on step 06.

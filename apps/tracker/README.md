# Tracker

Tracker edits and plays a loop of chip music with four parts and 16 steps. It makes the sound itself.
[How to Use It](../../docs/1-using-qubix-os/6-apps/23-tracker.md) · [Design](../../docs/3-changing-qubix-os/4-apps/15-tracker.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app, or exports a WAV file. |
| [screen.zig](src/screen.zig) | It has the grid, the keys and the saving. |
| [pattern.zig](src/pattern.zig) | It has the notes, and reads and writes their file. |
| [synth.zig](src/synth.zig) | It makes samples from the pattern. |
| [player.zig](src/player.zig) | It feeds the samples to the sound, and says which step is heard now. |
| [wav.zig](src/wav.zig) | It writes the export. |
| [sample.txt](src/sample.txt) | It is the pattern that you hear at first. |

## How It Works

```text
p01.txt ─> pattern ─> synthesizer ─┬─> pipe ─> pacat ─> speaker
             ^                     └─> song.wav
            keys
```

### The Pattern File

```text
tempo 120
lead E5    --    G5    --    A5    G5    --    E5    D5    --    E5    G5    B5    --    --    A5
drum kick  --    hat   --    snare --    hat   kick  kick  --    hat   --    snare --    hat   --
```

- **`tempo`** is in beats a minute, from 40 to 240. Only the file can change it.
- **`lead`, `echo`, `bass` and `drum`** have 16 steps each. A missing part is silent.
- **A step** is a note from `C1` to `C7`, with `#` for sharp or `b` for flat, a drum (`kick`, `snare`, `hat` or `tom`), or `--` for a rest. It lasts a sixteenth note, so 125 ms at 120 beats a minute.
- **A line with `#`** at its start is a comment. The app does not keep your comments when it saves.

Each change is saved at once, into a new file that then takes the place of `p01.txt`. Before that the app compares `p01.txt` with what it last read or saved:

- **It has changed, and the app comes to the front:** The app reads it again.
- **It has changed since then:** The app puts its own pattern into `p01-2.txt`, or the next free number, and shows the file. Only you can read the copy, as `p01.txt` may be private.
- **It can't be read:** Nothing is saved.

### The Synthesizer

It makes 44,100 samples a second for one channel, with 16 bits. Each part has a simple wave and an **envelope**, which is how its loudness rises and falls.

| Part | Its Sound |
| --- | --- |
| Lead | It is a square wave that is high for 50% of the time. |
| Echo | It is a square wave that is high for 25% of the time. |
| Bass | It is a triangle wave. |
| Kick, Tom | They are a sine that falls, from 160 to 45 Hz and from 220 to 110 Hz. |
| Snare | It is noise with a triangle of 185 Hz. |
| Hat | It is noise that repeats every 93 values, so it sounds like metal. |

The sharp edges of a square wave have frequencies that are too high for the samples, and would come back as wrong tones. **PolyBLEP** rounds the edges a little to avoid that. The levels of the four parts
add up to 1, and the sum is made a tenth quieter, so the mix never clips. The same pattern always gives the same samples.

### Playing

While the app plays, a [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) comes every 20 ms. It writes samples until they are 60 ms ahead of the clock, so a change is heard almost at once. On Linux the clock starts when the player takes the first samples, as the start of the player would else make every sound later. If the app falls behind, it skips to now. Before each piece it looks whether the pipe has room. A player that doesn't read, as with a busy device, gets nothing more until it does, and the keys go on working. The
marker on the grid stands on the step that you hear: the clock less the delay of the player.

[kit/audio.zig](../../kit/audio.zig) starts the player, `pacat` or `aplay` on Linux. `afplay` on macOS takes only files, so there the app writes clips of 16 seconds. Each has a new name, only you can read it, and it goes when the sound ends.

It plays on behind other apps, and only stops drawing.

### Export

```sh
qubix-tracker --export song.wav 8
```

This writes the loop 8 times, or 4 times without a number, and opens no screen. Without a pattern file it writes the sample.
A file that is already there stays as it is, and the export ends with exit code 1. With `--replace` at the end the new file is written beside it and takes its place once it is complete. An export that fails leaves the old file, and no part of the new one.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/tracker/p01.txt` | It is the pattern. The first change of a note makes it. |
| `$TMPDIR/.qubix-clip-<number>.wav` | It is the clip for `afplay`, while it plays. |
| `QUBIX_HOME` | It gives another home folder. |
| `QUBIX_AUDIO_OUT` | It chooses the player: `pacat`, `aplay`, `play`, `afplay`, or `off` for silence. |

## Limits

| Limit | Why |
| --- | --- |
| There is one pattern of 16 steps. | The whole loop fits on one screen. |
| The file has less than 4,096 bytes. | It is read into fixed memory. |

## When Something Fails

- A file with a mistake gives `Error on Line 3`, with its line, below the grid. The app shows the sample then, and saves nothing, so your file stays as it is.
- Other faults of the file are `Can't Read File`, `File Too Long` and `Can't Save`. `File Changed, Yours Is P01-2` names the copy of your pattern.
- `--export` writes nothing when the pattern file has a problem. It says why and ends with exit code 1.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=tracker cargo run
```

This edits `~/tracker/p01.txt` in your own home folder.

`./qubix test tracker` runs the tests, as `zig build test` does in this folder. As the sound is always the same, they can measure its samples: the pitch, the loudness, and that no note clicks. Then the
real program runs without a screen, edits and plays silently, and two exports with mistakes and one onto an existing file must fail.

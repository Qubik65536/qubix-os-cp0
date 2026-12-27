# Recorder

Recorder records notes from the microphone, turns speech into text on the device, and plays a recording sentence by sentence.
[How to Use It](../../docs/1-using-qubix-os/6-apps/06-recorder.md) · [Design](../../docs/3-changing-qubix-os/4-apps/13-recorder.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It reads the settings and starts the app. |
| [recorder.zig](src/recorder.zig) | It has the screens, the keys and the recording. |
| [recordings.zig](src/recordings.zig) | It has the folder, the list, and the file of a recording in progress. |
| [player.zig](src/player.zig) | It plays a recording from any time. |
| [stretch.zig](src/stretch.zig) | It makes speech faster at the same pitch. |
| [transcriber.zig](src/transcriber.zig) | It writes down a recording piece by piece, and saves the text so far. |
| [speech.zig](src/speech.zig) | It finds and runs the program that turns speech into text. |
| [transcript.zig](src/transcript.zig) | It makes timed sentences from the output of that program. |
| [packing-list.txt](src/packing-list.txt) | It is the sample transcript of the pictures and tests. |

## How It Works

```text
Microphone ─> parec ─> pipe ─> .NAME.wav.part ─> NAME.wav ─> whisper-cli ─> NAME.txt
                                                     └─────> pacat ─> speaker
```

### Recording

[kit/audio.zig](../../kit/audio.zig) starts `parec --raw --format=s16le --channels=1 --rate=16000 --latency-msec=50`, a program of the sound service, or `arecord` without it. The microphone is only open
during a recording. A pause closes it, and going on starts it anew.

- **The samples are PCM**, plain numbers: 16,000 a second, one channel, 16 bits. Programs for speech expect this rate.
- **A [tick](../../docs/2-making-apps/07-how-an-app-works.md#time)** every 100 ms takes what has arrived, appends it to a hidden file and adds a bar to the waveform.
- **The first 100 ms** of a real microphone are left out, as it starts with a loud click.
- **Saving** writes the size into the WAV header, waits until the data is on the card, and renames the file. There is no compression, so a minute has about 1.9 MB.
- **The hidden file has a lock** (`flock`) until it is saved. It ends with its program, so a second Recorder can tell a recording in progress from one that a crash left.
- **After a crash** the hidden file is still there. The next start gives it a header and a name. It does so only for a file that is named as a take is, and that starts with exactly the header of one: PCM, one channel, 16,000 samples a second. Every other `.part` file stays as it is, also a take whose header a power cut has damaged.

### Playing

The player reads the file in pieces of 1,024 samples and fills the pipe of `pacat` or `aplay` on each tick, so a long recording starts at once. Z and C jump by 5 seconds, which
starts the player anew. So does another speed. The time on the screen comes from the ticks. On macOS `afplay` takes only whole files, so the rest of the recording is copied first, to a hidden file with a random number in its name, which only you can read. It is deleted when the playing ends.

- **Louder:** The loudest bar of the waveform is brought to 1 dB below full scale, by 18 dB at most.
- **Faster:** The app takes pieces of 20 ms, puts them closer together and fades each into the next. Each piece comes from the place within 10 ms that fits best to the one
  before. This is called WSOLA, waveform similarity overlap-add. It keeps the pitch, which leaving samples out doesn't.

### Speech to Text

After a recording is saved, the app runs `whisper-cli` from whisper.cpp, which works without a network:

```text
whisper-cli -m MODEL -f - -of /dev/null -np -bs 1 -l auto
```

- **`-f -`** takes the sound from a pipe. Each tick writes what the pipe has room for, so nothing is copied to the card.
- **`-bs 1`** follows one guess at a time instead of five. It takes less time and memory, for a few more mistakes.
- **`-l`** names the language or lets the program find it. A model for English alone gets no `-l`.
- **On Linux** the program gets the lowest priority, 19, and the highest value of `oom_score_adj`, 1000: when the memory is full, Linux ends it first.

**Pieces.** A recording goes to the program in pieces of up to 5 minutes, as it holds all its sound in memory. A rest of up to 30 seconds goes with the last piece, which then has up to 5 minutes and 30 seconds. A piece ends in the quietest 300 ms of its last 15 seconds,
so that a word is seldom cut. The program starts again for each piece and loads the model again.

**Sentences.** The program prints timed segments, such as `[00:00:03.000 --> 00:00:06.000]  Bring the spare battery.` The app joins them and splits the text again at `.`, `?` and `!` and at their
Chinese forms. Without one it splits at a space after 120 bytes, and at 160 bytes in any case. The time of
a sentence inside a segment is estimated from its place in the text. Notes about silence, such as `[BLANK_AUDIO]`, are left out.

**Saving.** The text is saved after each piece, when it is stopped and when the app ends. Its last line then says how far it goes: `[Unfinished] The text goes up to 00:05:00.000.` T goes on from there.
One transcript is made at a time. Starting another one stops the first, whose text is kept.

- **Going on** leaves every line of the file as it is, also what the user wrote there, and adds the new sentences at the end. The work ends as too long before the file has more than Recorder reads.
- **Before each save** the app reads the file again. If it isn't the version that the user saw or that the app saved last, it stays, and the new text goes into `NAME-2.txt`.
- **It also looks at the recording.** If another one has got its name, or the file has changed, the text goes into `NAME-2.txt`, and what this work had saved under the old name goes with it. A text of the user stays. When the recording is only gone, the text keeps the name.
- **If saving fails**, the text stays in memory and on the screen. T, a transcript of another recording and leaving the app try again first.
- **A text is whole** when the program took all of the sound and ends with code 0, each of its lines can be read, and its output and the sentences had room. A last line without its line break counts. No timed line at all is silence only if the program wrote nothing else.
- **A line that can't be read** ends the work, also in the middle. The text before it is kept, and T goes on from there. Empty lines and remarks such as `main: processing` don't count as damaged.

**The program** is the one that `QUBIX_WHISPER` names, else `whisper-cli` in `PATH`, else `~/.local/share/whisper/whisper-cli`.

**The model** is the file with what the program has learned. The app takes the first of these that it finds:

1. `QUBIX_WHISPER_MODEL`
2. The line `speech-model` in `~/.config/qubix/settings.conf`
3. The best one in `~/.local/share/whisper` or `/usr/local/share/whisper` that fits in the memory. The order is `base.en`, `base`, `tiny.en`, `tiny`, and of each first the full one, then `-q8_0`, then
   `-q5_1`, as in `ggml-tiny.en-q5_1.bin`.

**The memory** that a model needs is estimated: its size, and 200 MB for tiny or 250 MB for base, after the table of whisper.cpp. Free is what `MemAvailable` and `SwapFree` in `/proc/meminfo` say. With `ggml-tiny.en.bin`
the program took 150 MB for one minute on the device, and 270 MB for a piece of five minutes in a container.

**The language** is the line `speech-language` in the same file, such as `de`. Models with `.en` are then left out of the search, unless it is `en`. A model that you name yourself, the first two of the list, is taken in any case: one with `.en` gets no language and
takes everything for English.

The [user guide](../../docs/1-using-qubix-os/6-apps/06-recorder.md#turn-speech-into-text) says where to get the program and the models. The app never downloads one.

### Behind Other Apps

Recording, playing and the transcript go on. Only the drawing stops.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/recordings/2026-12-20-140712.wav` | It is a recording, named by the local time of its start. If a recording or a text has the name, `-2` follows. |
| `~/recordings/2026-12-20-140712.txt` | It is its transcript. |
| `~/recordings/.2026-12-20-140712.wav.part` | It is a recording in progress. |
| `QUBIX_WHISPER` | It names another program than `whisper-cli`. |
| `QUBIX_AUDIO_IN`, `QUBIX_AUDIO_OUT` | They replace the microphone and the player. |
| `QUBIX_AUDIO_DEVICE` | It names an ALSA device, which `arecord` then uses. ALSA is the sound system of the Linux kernel. |
| `QUBIX_HOME` | It gives another home folder. |

## Limits

| Limit | Why |
| --- | --- |
| A recording has up to 30 minutes, about 58 MB. | One that was forgotten must not fill the card. |
| The list shows the newest 200 recordings. | The list has a fixed size. Older files stay in the folder. |
| A transcript has up to 1,024 sentences and 48 KB of text, about an hour of speech. | The memory for it is fixed. The work then ends, a message says so, and the file says how far it goes. |
| A text file has up to 180,480 bytes, for reading and for writing. | The memory for it is fixed. That is twice the longest transcript, so there is as much room again for notes. |
| The first 64 KB of the program's output for a piece count. | The memory for it is fixed. Five minutes of speech are about 10 KB. With more, the text counts as cut short. |
| The program has 5 seconds to end after it has closed its output. | Then it is stopped, as nothing more can come of it. |
| WAV files with 16-bit PCM are shown, with one or two channels. | [kit/wav.zig](../../kit/wav.zig) reads no other format, and no header with an impossible sample rate. The guide says how to [convert those of the official app](../../docs/1-using-qubix-os/6-apps/06-recorder.md#bring-recordings-from-the-official-app). |
| A new name has up to 200 bytes. | A file name has up to 255, and an ending and a number may follow. |

## When Something Fails

- If the card is full or the microphone stops, the recording so far is saved, and a message says why.
- If the app is closed during a recording, it is saved.
- Without the program or a model, the recording still plays, and the screen says which one is missing. T looks for both again.
- A transcript that fails or is stopped with Esc keeps its text so far, and T goes on. A finished one that is written again stays until the new one is whole and has words.
- A `.txt` file is a transcript if one of its lines has times or the mark of an unfinished one, wherever that line is. An empty file is one too. Only this decides whether the list calls it notes, and whether T, N and D use it.
- Any other `.txt` file of the user with the name of a recording is never touched. The screen says so, and asks for another name.
- A `.txt` file over the limit isn't touched either. N and D then change only the recording, and a message says that the file stays.
- Something else than an ordinary file, such as a named pipe or a link to one, is no recording and no transcript. It is never opened, as that could wait for ever.
- Delete and a new name are for one certain recording and its text. If another program replaces or changes either of them before the answer, both stay and the folder is read again. The number, the size and the times of the sound's file are compared, and the content of the text. The text that Recorder itself saves meanwhile counts as the same.
- A rename never replaces a file. If the transcript can't follow, the recording gets its old name back.
- Without a player the time still runs, and a message says why there is no sound.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=recorder QUBIX_AUDIO_IN=tone:220:bursts cargo run
```

The tone is on for 1.5 seconds and off for 1.5 seconds, like short sentences. `QUBIX_AUDIO_IN` also takes a WAV file with 16 bits.

`./qubix test recorder` runs the tests, as `zig build test` does in this folder. They record tones into a temporary folder. Shell scripts stand in for the player and for `whisper-cli`.
Then the real program runs without a screen, records and plays.

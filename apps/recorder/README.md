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
| [speech.zig](src/speech.zig) | It runs the program that turns speech into text. |
| [transcript.zig](src/transcript.zig) | It makes timed sentences from the output of that program. |
| [packing-list.txt](src/packing-list.txt) | It is the sample transcript of the pictures and tests. |

## How It Works

```text
Microphone ─> parec ─> pipe ─> .NAME.wav.part ─> NAME.wav ─> whisper-cli ─> NAME.txt
                                                     └─────> pacat ─> speaker
```

### Recording

[kit/audio.zig](../../kit/audio.zig) starts `parec --raw --format=s16le --channels=1 --rate=16000 --latency-msec=50`, a program of the sound service, or `arecord` without it. The microphone is only open
during a recording.

- **The samples are PCM**, plain numbers: 16,000 a second, one channel, 16 bits. Programs for speech expect this rate.
- **A [tick](../../docs/2-making-apps/07-how-an-app-works.md#time)** every 100 ms takes what has arrived, appends it to a hidden file and adds a bar to the waveform.
- **The first 100 ms** of a real microphone are left out, as it starts with a loud click.
- **Saving** writes the size into the WAV header, waits until the data is on the card, and renames the file. There is no compression, so a minute has about 1.9 MB.
- **After a crash** the hidden file is still there. The next start gives it a header and a name. It does so only for a file that is named as a take is, and that starts with exactly the header of one: PCM, one channel, 16,000 samples a second. Every other `.part` file stays as it is, also a take whose header a power cut has damaged.

### Playing

The player reads the file in pieces of 1,024 samples and fills the pipe of `pacat` or `aplay` on each tick, so a long recording starts at once. Z and C jump by 5 seconds, which
starts the player anew. The time on the screen comes from the ticks. On macOS `afplay` takes only whole files, so the rest of the recording is copied to a hidden one first.

### Speech to Text

After a recording is saved, the app runs `whisper-cli` from whisper.cpp, which works without a network:

```text
whisper-cli -m MODEL -f RECORDING -np
```

The program prints timed pieces, such as `[00:00:03.000 --> 00:00:06.000]  Bring the spare battery.` The app joins them and splits the text again at `.`, `?` and `!`. The time of
a sentence inside a piece is estimated from its place in the text. One transcript is made at a time, and you can play the recording meanwhile.

**The model** is the file with what the program has learned. The app takes the first of these that it finds:

1. `QUBIX_WHISPER_MODEL`
2. The line `speech-model` in `~/.config/qubix/settings.conf`
3. `~/.local/share/whisper/ggml-base.en.bin`
4. `~/.local/share/whisper/ggml-tiny.en.bin`
5. `/usr/local/share/whisper/ggml-tiny.en-q5_1.bin`

The app never downloads one, and does not set a language, so the default of the program counts.

### Behind Other Apps

Recording, playing and the transcript go on. Only the drawing stops.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/recordings/2026-12-20-140712.wav` | It is a recording, named by the local time of its start. If the name is taken, `-2` follows. |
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
| A transcript has up to 256 sentences and 16 KB of text. | The memory for it is fixed. The rest is left out without a message. |
| The first 256 KB of the program's output count. | The memory for it is fixed. |

## When Something Fails

- If the card is full or the microphone stops, the recording so far is saved, and a message says why.
- If the app is closed during a recording, it is saved.
- Without the program or a model, the recording still plays, and the screen says which one is missing. T looks for both again.
- A transcript that fails or is cancelled with Esc changes nothing. T starts it again.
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

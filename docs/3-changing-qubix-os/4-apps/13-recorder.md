# Recorder

Recorder records notes from the microphone, and plays them back sentence by sentence. [Source](../../../apps/recorder) · [How to Use It](../../1-using-qubix-os/6-apps/06-recorder.md)

| Recording | Timed Notes |
| --- | --- |
| ![A new recording is at 0:07, with its waveform.](../../pictures/recorder.png) | ![In the packing list, Bring the spare battery is selected at 0:03.](../../pictures/timed-notes.png) |

## What It Does Now

- **Timed Notes** is the transcript: the sentences of a recording, each with its time. Enter plays from the selected one, and
  Enter again pauses.
- A recording that ends by itself is saved and says why: the card is full, the microphone stopped, or 30 minutes are over.
- Without the speech program or its model the recording still plays, and the screen says which one is missing. T looks for both again.
- Speech becomes text on the device, and the app never downloads anything. The sentences appear while the rest is written, and a
  long recording works in pieces, so its text can be stopped and continued.
- Enter pauses a recording, and the microphone is off meanwhile.
- N renames and D deletes a recording together with its transcript. Ctrl+C copies the text without its times.
- S plays 1.5 times or twice as fast at the same pitch, and a quiet recording is played louder.
- Holding R or Space counts as one press.
- A chooses [an output and a microphone](../3-system/09-sound-light-and-radios.md#outputs-and-microphones) for Recorder alone.
- It goes on recording behind other apps.
- A transcript that fails or is stopped leaves the recording as it is, and keeps the text so far.
- A text that can't be saved stays on the screen, and T saves it again. Esc says so once before Recorder ends.

## Decisions

| Choice | Why |
| --- | --- |
| The sound is saved first, and only then turned into text. | A failed transcript must not cost the recording. |
| Esc during a recording asks, and goes on recording meanwhile. **Keep** is selected, so Enter keeps recording. Esc again discards, and the hint says `Esc Discard`. | A stray Enter loses nothing. The first Esc already asked. |
| A held Esc only asks. It takes a new press to discard. | Holding Esc also goes Home, and that must not cost a take. |
| A pause turns the microphone off. | It saves the battery, and nobody has to wonder whether it still listens. |
| The first 100 ms are left out, also after a pause. | The microphone starts with a loud click. |
| Names come from the time, and N changes them later. No question for a name follows a recording. | The next thing to record may not wait. |
| A opens the page Audio from Timed Notes and from the list, but not during a take. The choice counts for the next take or the next play. (Jan 1, 2027) | A was free in both. Another microphone in the middle of a take would leave a gap and a click in it. |
| No tone marks the start or the end. | The microphone would record it. |
| Playing faster keeps the pitch, and stops at twice as fast. | Leaving samples out makes voices high, and beyond that speech is hard to follow. |
| Playing louder happens only while it plays, by up to 18 dB. | The file stays what the microphone heard, and a silent room doesn't roar. |
| The transcript is whisper.cpp's work, and the user installs it. | It is free, works offline, and is one program and one file. It is too large to come with the system. |
| The app takes the best model that fits in the free memory, and says so when none does. A second T tries anyway. | Linux would otherwise end a program in the middle of the work. The numbers are estimates, so the user decides. |
| The speech program has the lowest priority, and is the first to be ended when the memory is full. | The screen, the sound and other apps matter more than a text that can be written again. |
| The text is saved after every piece of about 5 minutes. | A flat battery costs minutes, not the work of an hour. |
| A finished text is replaced only after a question, and only by a whole one with words. | The user may have corrected it. |
| A text is replaced only while it is exactly the version that the user saw. If another one is there, the new text gets a number after its name, and the screen says so. | Another app may write in the same folder, and neither text can be made again for sure. |
| Delete and a new name are only for the recording and the text that were there when D or N was pressed. If either has changed, nothing is touched and the list is read again. | A question about one take must not delete another that has got its name. |
| If a recording is replaced while it is written down, its text gets a number after its name, and the screen says so. | The new recording would seem to have the words of the one before. |
| What the user wrote between the sentences stays when T goes on. | The new sentences only follow it. |
| Output that is cut short, or a recording that gives less sound than it should, isn't taken for silence. | A text without its end looks like a whole one. |
| Only the user can read a new recording and a new text. A text that is written again keeps the rights it has. | What is said into the device may be for nobody else, unless the user shares it. |
| A `.txt` file that isn't a transcript is never written, renamed or deleted. | It belongs to the user. |
| The whole file says whether it is a transcript: it has a line with times, or the mark of an unfinished one, anywhere. The list, the notes, T, N and D all ask the same function. | The user may write long notes before the first sentence, and the file still has to follow its recording. |
| A text file has up to 180 KB, for reading and for writing. The work ends where the next sentence wouldn't fit. | The memory is fixed, and Recorder must be able to open whatever it writes. There is room for a whole transcript and as much again of notes. |
| A larger file is left alone. N and D then change only the recording, and say that the file stays. | Recorder can't tell whose it is, and the recording itself can still be renamed and deleted. |
| Only ordinary files are opened. | A named pipe in the folder, or a link to one, would hold up the start until another program writes to it. |
| A new recording gets a name that neither a recording nor a text has. | A text that is left over would look like its transcript. |
| The selected sentence shows all its words. Speech without a full stop is split after about 120 letters. | Text that can't be read is of no use, and the screen has 7 lines. |
| A recording gets its name only when it is whole. One that a crash cut short is recovered at the next start. | You never see half a file. |
| Only a file with the name and the header of a take is recovered. | Someone may keep unfinished files of other programs in this folder. |
| A take that is being recorded has a lock, and a second Recorder leaves it alone. | It isn't a take that a crash cut short. The lock ends with its program. |
| Recordings of the official app aren't shown. The guide says how to copy them. | They are in another folder and another format, 32-bit float at 48 kHz. |

## How It Works

The [README of Recorder](../../../apps/recorder/README.md) explains the code: the recording format, the files, speech to text and its models, and the limits.

## Tested

- It was tested **headless**, without a screen, with tones and a stand-in for the speech program, on macOS and in a Debian 13 container for
  arm64. There the stand-in did have the lowest priority.
- **With the real `whisper-cli`** of the user guide, Recorder wrote down 13 seconds and 7 minutes of a computer's voice in that container, with the memory of the device. Each word was right. It was stopped after the first piece and
  went on from there. The program took 270 MB at most. With a model that is missing or broken it ends with code 3.
- **On the device** the program alone took 65 seconds for one minute, with 150 MB. Recorder itself hasn't written down anything there, and speech from the microphone hasn't been tried.
- The page Audio (Jan 1, 2027) was tested headless, in both themes, with invented devices. Nothing was plugged in on a device.
- The pause, faster playing and louder playing haven't been tried with the real microphone and speaker.

**Next:** [Scope](14-scope.md) · **Back:** [The Design of the Apps](README.md)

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
| **Enter** | Play or pause. While it records, pause the recording or go on with it. |
| **Z C** | Go 5 seconds back or forward. |
| **F X** | Choose a sentence, to play from there. |
| **S** | Play 1.5 times as fast, twice as fast, or as it was spoken. |
| **T** | Turn the speech into text. |
| **Ctrl + C** | Copy the text. |
| **N** | Give the recording a name. |
| **D** | Delete the recording. |
| **B** | Open the list of recordings. There F X choose, Enter opens, N and D work too, and Esc goes back. |
| **A** | Choose the output and the microphone. |
| **Esc** | Leave Recorder. |

## How To

### Record

1. Press **R**. The time counts and the waves show the sound.
2. Press **R** again. The recording is saved and opens.

You can use other apps while it records. Hold Esc to go Home.

For a break press **Enter**. `Paused` shows, and the microphone is off. Enter goes on in the same recording.

To throw a recording away, press **Esc** while it records. A question comes, and it goes on recording meanwhile. **Keep** is
selected. Press Esc a second time to discard it. Holding Esc doesn't.

### Listen

1. Recorder opens with your newest recording. For another one press **B**, choose it and press **Enter**.
2. Press **Enter** to play and to pause.
3. Press **S** to play faster. Voices stay as high as they are.

A quiet recording is played louder. The file stays as it is.

### Choose the Microphone and the Output

Press **A**. **Z** and **C** change between Output and Input, and **Enter** takes the selected one. It is only for Recorder, and counts for the next recording or the next time you play.
`System Default` is what you [chose in Settings](../5-settings.md#choose-the-output-and-the-microphone).

While it records, **A** does nothing. Earphones that you plug in then don't change the microphone.

### Name or Delete a Recording

- Press **N**, type a name and press **Enter**. The text of the recording gets the new name too.
- Press **D**, choose **Delete** with **C** and press **Enter**. The recording and its text are gone for good.
- A text file of your own with the same name, without the times of sentences, isn't the text of the recording. It keeps its name and is never deleted.
- If another program changes the recording or its text before you answer, Recorder touches neither. It shows what is there now, and you can press the key again.

### Read the Text

- The chosen sentence shows all of its words. While it plays, the choice follows the sound.
- **Ctrl + C** copies the whole text without the times, to paste it in another app such as Editor.
- The text is also in a file beside the recording, with the time of each sentence. You can add lines anywhere in it, also long notes at the start. They stay when **T** goes on with an unfinished text, and the file follows the recording.
- With your notes the file has room for 180 KB. That is about twice the longest text that Recorder makes by itself.

### Turn Speech into Text

Recorder uses [whisper.cpp](https://github.com/ggml-org/whisper.cpp), a program that other people made. It doesn't come with Qubix OS. It
needs a network only to be installed. After that everything happens on the device, and your sound is never sent anywhere.

Install it in Terminal:

1. Get a library that it needs. The download has about 0.1 MB.

   ```sh
   sudo apt install libgomp1
   ```

2. Get the program, version b5907 for 64-bit ARM. The download has 4.6 MB, and 11 MB on the card.

   ```sh
   mkdir -p ~/.local/share/whisper/download &&
   cd ~/.local/share/whisper/download &&
   curl -fLO https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-ubuntu-arm64.tar.gz &&
   echo "da2e86ac058e1db0281167355428665b82c0d92e4506d186a3894bec55ceefef  whisper-bin-ubuntu-arm64.tar.gz" | sha256sum -c &&
   tar -xzf whisper-bin-ubuntu-arm64.tar.gz -C .. --strip-components=1
   ```

   Copy all lines at once. `&&` runs the next line only if the one before it worked. `sha256sum` compares the file with the one that these steps were
   written for, and has to say `OK`. If it says `FAILED`, or `curl` shows an error, nothing is unpacked: do this step again.

3. Get a **model**, the file with what the program has learned. This one understands English and has 78 MB.

   ```sh
   mkdir -p ~/.local/share/whisper/download &&
   cd ~/.local/share/whisper/download &&
   curl -fLO https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin &&
   echo "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f  ggml-tiny.en.bin" | sha256sum -c &&
   mv ggml-tiny.en.bin ..
   ```

   The last line puts the model where Recorder finds it, and runs only after `OK`.

Then record something. The text comes by itself afterwards. For an older recording press **T**.

- **The first sentences** appear while the rest is still being written, and `Text 42%` says how far it is.
- **Esc** stops the work and keeps the text so far. **T** goes on from there.
- **You can listen** and use other apps meanwhile. When you leave Recorder the work stops, and its text is kept.

### Choose a Model

These files are in the [same place](https://huggingface.co/ggerganov/whisper.cpp/tree/main). A larger model makes fewer mistakes, but takes longer and
needs more memory. If you have several, Recorder takes the best one that fits in the free memory.

| Model | Languages | Size | Memory |
| --- | --- | --- | --- |
| `ggml-tiny.en-q5_1.bin` | English | 32 MB | About 230 MB |
| `ggml-tiny.en.bin` | English | 78 MB | About 280 MB |
| `ggml-tiny-q5_1.bin` | 99 Languages | 32 MB | About 230 MB |
| `ggml-tiny.bin` | 99 Languages | 78 MB | About 280 MB |
| `ggml-base.en-q5_1.bin` | English | 60 MB | About 310 MB |
| `ggml-base-q5_1.bin` | 99 Languages | 60 MB | About 310 MB |
| `ggml-base.en.bin` | English | 148 MB | About 400 MB |
| `ggml-base.bin` | 99 Languages | 148 MB | About 400 MB |

The memory is an estimate for five minutes of speech at a time, and a short recording needs less. The last part can have half a minute more. The device has 512 MB for everything, so `base` may be too large for it.
**On the device, `ggml-tiny.en.bin` takes about as long as the recording:** 65 seconds for one minute. The others weren't measured. The program and the models have the MIT licence, which allows any use.

### Use Another Language

1. Get a model without `.en` in its name.
2. The program finds out by itself what is spoken. To name the language, add a line with its code to `~/.config/qubix/settings.conf`, such as
   `speech-language de` for German, and open Recorder again.

Recorder then leaves out the models with `.en`. It doesn't do so when you chose the model yourself with a `speech-model` line: a model with `.en` takes everything for English.

### Bring Recordings from the Official App

The official app has its own folder, `~/Recordings` with a capital R. Its files have another format, 32-bit float at 48 kHz, which Recorder doesn't read. These lines in Terminal copy them into the folder of
Recorder as 16-bit files at 16 kHz:

```sh
sudo apt install ffmpeg &&
mkdir -p ~/recordings &&
sh -c 'cd ~/Recordings && for file in *.wav; do ffmpeg -nostdin -n -i "$file" -ac 1 -ar 16000 -c:a pcm_s16le ~/recordings/"$file"; done'
```

The originals stay as they are. `-n` leaves out a file whose name is already taken. Then open Recorder again.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There is no speech-to-text program.` | `whisper-cli` is missing. Recording works without it. Do steps 1 and 2 above. |
| `There is no speech model.` | Put a model in `~/.local/share/whisper`. For another language than English it is one without `.en`. |
| `Memory is short for this model.` | Close other apps, or take a smaller model. **T** a second time tries anyway. |
| `The speech program was stopped.` | The memory was probably full. Do the same. What was written so far is kept. |
| `The speech model can't be read.` | The download was probably cut short. Do step 3 again. |
| `The transcription failed.` | Run `~/.local/share/whisper/whisper-cli --help` in Terminal. If it names `libgomp.so.1`, do step 1. |
| `There is no speech in this recording.` | Speak nearer to the microphone. If you chose the microphone of a headset with **A**, its plug may have none: take the built-in one. |
| `Another text has this name.` | A file of yours has the name that the text would get. Rename the recording with **N**, then press **T**. If your file came while the text was being written, both are kept, and the screen says where the new one is. |
| `Another text is there. Both are kept.` | The same happened to a recording that isn't open. The new text is in `~/recordings`, with a number after the name. |
| `The text file is too large.` | The file beside the recording has more than 180 KB. Recorder leaves it as it is, so **N** and **D** change only the recording. To see the text again, move some of your notes to another file and open the recording again. |
| `The large text file keeps its name.` | You gave the recording a new name, and such a file still has the old one. Rename it in Files if you want to. |
| `Deleted. The large text file stays.` | You deleted the recording, and such a file is still in `~/recordings`. Delete it in Files if you don't need it. |
| `The text has changed.` | Another app changed the text since you opened the recording. You see the new version now. Press **T** again to go on. |
| `This is another recording now.` | Another program replaced the recording while its text was being written. The screen says in which file that text is. Press **T** to write down the new recording. |
| `Take replaced. Its text is kept.` | The same happened to a recording that isn't open. The text is in `~/recordings`, with a number after the name. |
| `The recording has changed.` | Another program changed or replaced the file since Recorder showed it. You see what is there now. Look at it, then press **N** or **D** again. |
| `The recording has gone.` | Another program deleted or renamed it. |
| `It has changed. Nothing is deleted.` | The recording or its text became another one while the question was open. Look at it, then press **D** again if you still want to delete it. |
| `It has changed. It keeps its name.` | The same happened while you typed a name. Press **N** again. |
| `Another text is there.` | Another program wrote a text for this recording while Recorder has a new one. If **Esc** shows, stop the work with it, else press **T**. The new text then gets a file of its own, and **D** and **N** work again. |
| `The text isn't saved. T tries again.` | The card may be full, or `~/recordings` can't be written. The text is still on the screen: press **T** to save it, or **Ctrl + C** to copy it. It is lost when you leave Recorder. |
| `Not saved: the text of Dec 20, 14:07.` | The same, for another recording. Open that one and press **T**. |
| `The text is cut short. T goes on.` | The speech program ended in the middle. What came before is kept, and **T** goes on from there. |
| `Cut short: the old text stays.` | You had a whole text already, and the new one isn't whole. Press **T** to try again. |
| `No speech found: the old text stays.` | The program heard nothing this time. Try another model. |
| `The end is left out: it is too long.` | A text has room for about an hour of speech, and its file for 180 KB with your notes. The rest of the recording still plays. If you have long notes in the file, move them to another one and press **T** to go on. |
| `The recording can't be read.` | The file is damaged or got shorter, or the card has a fault. Copy your recordings to a computer. |
| `The card is full: the take was saved.` | Recording has stopped, and what you had is saved. Delete files you don't need. |
| `Recorder can't write to ~/recordings.` | Your user has to be able to write in this folder. |

## Good to Know

- **Files:** Recordings are WAV files in `~/recordings`. New recordings and their texts can be read only by your user. A text that is there already keeps its rights.
- **Limits:** One recording has up to 30 minutes, about 58 MB. Then it is saved by itself. The list shows the newest 200.
- **If the device turns off** while it records, the next start of Recorder saves what is there. It leaves
  unfinished files of other programs alone, and a recording that a second Recorder is still making.
- **Your own corrections** in the text file stay. Before **T** writes a finished text again, Recorder asks. If you change the file after that, both versions are kept.
- **A name is only used once.** If a recording or a text has the name already, a new recording gets a number after it.

## Not Yet

- Turning speech into text was only tried with a computer's voice, which is clearer than a person at a microphone.
- Pausing, faster playing and louder playing haven't been tried with the real microphone and speaker.

**Next:** [Store](07-store.md) · **Back:** [The Apps](README.md)

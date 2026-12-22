# Music

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![A cassette with the title Night Bus, and the cover beside it](../../pictures/music-cassette.png) | ![The cover as the sleeve of a record](../../pictures/music-record.png) | ![A large cover, the title and a line for the time](../../pictures/music-minimal.png) |

Music plays the songs on the device. It can also be the speaker of a phone, a laptop or a tablet, over Bluetooth. The songs
in the pictures are invented.

## Keys

| Key | What It Does |
| --- | --- |
| **Space** | Pause · go on. |
| **Z** · **C** | The song before · the next one. After three seconds Z starts this song again. |
| **F** · **X** | Louder · quieter, for the whole device. |
| **Enter** | The list of songs. |
| **S** | The sources: songs here, or Bluetooth. |
| **V** | Another look: cassette, record or minimal. |
| **Fn+Q** · **Fn+W** · **Fn+E** | Pause or go on · the song before · the next one. They also work on Home and in other apps, while Music plays on. |
| **Esc** | Leave Music and stop the sound. **Hold** it to go Home while the music plays on. |

In the list of songs, **F X** move, **Enter** plays, **Space** pauses and **Esc** goes back.

## How To

### Put Songs on the Device

1. On a computer, use [ADB](../5-settings.md#use-the-device-from-a-computer) to copy a folder into `Music` in your home
   folder. Put the name of your own user where `ada` is:

   ```sh
   adb push "My Album" /home/ada/Music/
   ```

2. Open Music again. The new songs are in the list, in order of artist, album and track.

A picture called `cover.jpg`, `cover.png`, `folder.jpg` or `folder.png` beside the songs becomes their cover, if the song
has none inside.

### Play Music from a Phone or a Laptop

| Visible for Three Minutes | The Question |
| --- | --- |
| ![Bluetooth, visible 2:58, and the name to choose](../../pictures/music-visible.png) | ![Let Sample Laptop play music here? It must show the code 482 913 too](../../pictures/music-question.png) |

1. Turn Bluetooth on in [Quick Controls](../3-home-screen.md#quick-controls).
2. In Music press **S**, choose **Bluetooth** and press **Enter**. For three minutes others can see this device.
3. On the phone, open the Bluetooth settings and choose the name that Music shows.
4. A question comes with a code. If the phone shows the same code, press **Enter** for **Allow** here, and confirm on the
   phone. Esc refuses.
5. Play something on the phone. You hear it here. A song that plays here pauses.

Space, Z, C and the orange keys now act on the phone. A cover comes a few seconds after the song, if the phone gives covers. An iPhone does.
Next time, connect from the phone. It needs no new code.

### Disconnect a Phone

- **For now:** press **S**, choose **Bluetooth** and press **Enter**.
- **For good:** in [Settings](../5-settings.md#pair-a-bluetooth-device), Wireless, Bluetooth devices, press **Tab** on it and
  choose **Forget**.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `No songs yet.` or `There is no folder of music.` | Copy songs into `~/Music`, as above. |
| `Install ffmpeg to play music.` | Type `sudo apt install ffmpeg` in [Terminal](21-terminal.md). |
| `No sound: install pulseaudio-utils.` | Type `sudo apt install pulseaudio-utils` in Terminal. |
| `Can't play` And a Name | The file is damaged or of another kind. Music goes on with the next one. |
| `Bluetooth is off. Turn it on to receive music.` | Turn it on in Quick Controls. |
| `It shows no code. Is it yours?` | Press Allow only if you are connecting your own device right now. |
| `X takes no keys: use its own.` | X stands for the name of the phone. It plays, but you control it there. |
| The Music from a Phone Breaks Off | Restart the device once after you installed Qubix OS. It then lets Wi-Fi and Bluetooth take turns. |

## Good to Know

- **Kinds of files:** MP3, FLAC, Ogg, Opus, M4A and WAV, up to 5000 songs.
- **Covers** keep their own colours. A song without one shows a note.
- **Any app on the phone** can play here, also videos. Many apps send no title. Then you see the name of the app, or `Another app`.
- **Long names** move, so that you can read all of them.
- **In the Keyboard app** the orange keys act on the connected computer instead.
- **Headphones:** when you pull them out, a song pauses and a phone is muted, so that the speaker stays quiet. Space goes
  on. This hasn't been tried with real headphones.
- **Tried:** music from an iPhone over Bluetooth works, with covers and the orange keys. So does music from a Mac while [Keyboard](09-keyboard.md) types on it.
- **Files:** `~/.config/qubix/music.conf` keeps the look. You can delete the list of songs in
  `~/.local/state/qubix/music`. Music makes it again.

## Not Yet

You can't jump within a song, and there are no playlists.

**Next:** [Camera](05-camera.md) · **Back:** [The Apps](README.md)

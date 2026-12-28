# Music

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![The cassette has the title Night Bus, and the cover is beside it.](../../pictures/music-cassette.png) | ![The cover is the sleeve of a record.](../../pictures/music-record.png) | ![Minimal has a large cover, the title and a line for the time.](../../pictures/music-minimal.png) |

Music plays the songs on the device. It can also be the speaker of a phone, a laptop or a tablet, over Bluetooth. The songs
in the pictures are invented.

## Keys

| Key | What It Does |
| --- | --- |
| **Space** | Pause or go on. |
| **Z** · **C** | Play the song before or the next one. After three seconds, Z starts this song again. |
| **F** · **X** | Make the whole device louder or quieter. |
| **Enter** | Open the list of songs. |
| **S** | Choose the source: songs here, or Bluetooth. |
| **V** | Change the look: cassette, record or minimal. |
| **Fn+Q** · **Fn+W** · **Fn+E** | Pause or go on, play the song before, or play the next one. They also work on Home and in other apps, while Music plays on. |
| **Esc** | Leave Music and stop the sound. A connected phone pauses too, if it takes keys. **Hold** it to go Home while the music plays on. |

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
| ![Bluetooth is visible for 2:58, and Music shows the name to choose.](../../pictures/music-visible.png) | ![The question says Let Sample Laptop play music here? It must show the code 482 913 too.](../../pictures/music-question.png) |

1. Turn Bluetooth on in [Quick Controls](../3-home-screen.md#quick-controls).
2. In Music press **S**, choose **Bluetooth** and press **Enter**. For three minutes others can see this device.
3. On the phone, open the Bluetooth settings and choose the name that Music shows.
4. A question comes with a code. If the phone shows the same code, press **Enter** for **Allow** here, and confirm on the
   phone. Esc refuses.
5. Play something on the phone. You hear it here. A song that plays here pauses.

Space, Z, C and the orange keys now act on the phone. A cover comes a few seconds after the song, if the phone gives covers. An iPhone does.
Next time, connect from the phone. It needs no new code.

### Disconnect a Phone

- **For now:** Press **S**, choose **Bluetooth** and press **Enter**.
- **For good:** In [Settings](../5-settings.md#pair-a-bluetooth-device), Wireless, Bluetooth Devices, press **Tab** on it and
  choose **Forget**.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There are no songs yet.` or `There is no folder of music.` | Copy songs into `~/Music`, as above. |
| `Install ffmpeg to play music.` | Type `sudo apt install ffmpeg` in [Terminal](21-terminal.md). |
| `There is no sound. Install pulseaudio-utils.` | Type `sudo apt install pulseaudio-utils` in Terminal. |
| You see `Music can't play` and a name. | The file is damaged or of another kind. Music goes on with the next one. |
| `Bluetooth is off. Turn it on to receive music.` | Turn it on in Quick Controls. |
| `It shows no code. Is it yours?` | **No** is selected, because there is nothing to compare. Choose Allow with **C** only if you are connecting your own device right now. |
| `The headphones are out, but the sound may go on.` | Music couldn't mute the phone, and tries again every second. Press Space, or pause the music on the phone. |
| `The other device may still be heard.` | It takes no keys and couldn't be muted. Pause it there. |
| `X takes no keys: use its own.` | X stands for the name of the phone. It plays, but you control it there. |
| `The look isn't saved.` | It lasts until you leave Music. The disk may be full, or the file `~/.config/qubix/music.conf` can't be read or is too long. Delete the file in [Files](01-files.md), and press **V** again. |
| The music from a phone breaks off. | Restart the device once after you installed Qubix OS. It then lets Wi-Fi and Bluetooth take turns. |

## Good to Know

- **Kinds of files:** Music plays MP3, FLAC, Ogg, Opus, M4A and WAV, up to 5000 songs.
- **Covers** keep their own colours. A song without one shows a note.
- **Any app on the phone** can play here, also videos. Many apps send no title. Then you see the name of the app, or `Another App`.
- **Long names** move, so that you can read all of them.
- **In the Keyboard app** the orange keys act on the connected computer instead.
- **Headphones:** When you pull them out, a song pauses and a phone is muted. Music says so once it knows that the phone is quiet, and
  otherwise that the sound may go on. Space goes on. This hasn't been tried with real headphones, so don't rely on it where it must be quiet.
- **A phone that takes no keys** plays on after you leave Music. Disconnect it first.
- **Tried:** Music from an iPhone over Bluetooth works, with covers and the orange keys. So does music from a Mac while [Keyboard](09-keyboard.md) types on it.
- **Files:** `~/.config/qubix/music.conf` keeps the look. You can delete the list of songs in
  `~/.local/state/qubix/music`. Music makes it again.

## Not Yet

You can't jump within a song, and there are no playlists.

**Next:** [Camera](05-camera.md) · **Back:** [The Apps](README.md)

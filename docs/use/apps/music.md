# Music

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![A cassette with the title Night Bus, and the cover beside it](../../pictures/music-cassette.png) | ![The cover as the sleeve of a record](../../pictures/music-record.png) | ![A large cover, the title and a line for the time](../../pictures/music-minimal.png) |

Plays the songs on this device, and what a phone, a laptop or a tablet sends over Bluetooth. It
keeps playing when you hold Esc to go Home. The songs in the pictures are invented.

| Keys in the player | |
| --- | --- |
| Space | pause and go on |
| Z C | the song before and the next one; after three seconds Z starts this song again |
| F X | louder and quieter: the volume of the whole device |
| Enter | the songs: F X move, Enter plays, Space pauses, Esc goes back |
| S | the sources: Songs here and Bluetooth |
| V | the look: cassette, record or minimal |

**Your songs.** Put them in `~/Music`, in folders if you like. From a computer:

```sh
adb push "My Album" /home/ada/Music/    # with your own user's name
```

- **Files:** MP3, FLAC, Ogg, Opus, M4A and WAV, up to 5000 songs. The list is in order of artist, album and
  track, which come from the files. New songs show when you open Music again.
- **Covers** come from the song's file, or from a picture in its folder: `cover.jpg`, `cover.png`,
  `folder.jpg` or `folder.png`. They keep their own colours. A song without one shows a note.
- `Install ffmpeg to play music.` means that a program is missing: `sudo apt install ffmpeg` adds it.
  `No sound: install pulseaudio-utils.` is the same for the program that plays the sound.

**From another device.** Turn Bluetooth on first, in Settings, Wireless, or in
[Quick Controls](../home.md#quick-controls).

| Visible for three minutes | The question |
| --- | --- |
| ![Bluetooth, visible 2:58, and the name to choose](../../pictures/music-visible.png) | ![Let Sample Laptop play music here?](../../pictures/music-question.png) |

1. In Music press **S**, choose Bluetooth and press **Enter**. Others can now see this device for three
   minutes.
2. On the other device open its Bluetooth settings and choose the name that Music shows.
3. Compare the code on both screens. If it is the same, press **Enter** on **Allow** here, and confirm on the
   other device. **Esc** refuses.
4. Play something there. A song that plays here pauses. Space, Z and C now act on the other device.

Next time, connect from the other device; it needs no new code. Many devices send no cover over Bluetooth,
so Music shows the note. If the music breaks off, [install the package](../install.md) and restart the device once: it lets Wi-Fi and
Bluetooth take turns. To disconnect, press Enter on Bluetooth in the sources. To forget a device for good, open
Settings, Wireless, Bluetooth devices, press Tab on it and choose **Forget**.

**When you pull out the headphones,** a song pauses and another device is muted, so the speaker
stays quiet. Space goes on.

- **Files:** `~/.config/qubix/music.conf` keeps the look. The list of songs in
  `~/.local/state/qubix/music` can be deleted; Music makes it again.
- **Not yet:** you can't jump within a song, and there are no playlists. An iPhone paired but lost the
  connection when it played. The fix for that hasn't been tried yet.

# Music

Music plays the songs on the device, and what another device sends over Bluetooth. [Source](../../../apps/music) · [How to Use It](../../1-using-qubix-os/6-apps/04-music.md)

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![Night Bus stands on the label of a cassette, with its cover beside it.](../../pictures/music-cassette.png) | ![The cover is a sleeve with a record half out of it.](../../pictures/music-record.png) | ![The cover is on the left, and the title and the artist stand beside it.](../../pictures/music-minimal.png) |
| **In Orange** | **No Cover** | **From Another Device** |
| ![The cassette is in the orange theme, and the cover has the same colours as before.](../../pictures/music-cassette-orange.png) | ![A note on a tile stands in the place of the cover.](../../pictures/music-no-cover.png) | ![Glass Garden from Sample Laptop plays on the record, with its cover.](../../pictures/music-remote-record.png) |

All songs and covers in these pictures are invented.

## What It Does Now

- There are two **sources**: the songs in `~/Music`, and Bluetooth. Pause and skip act on the one that plays.
- There are three **looks**. On the **cassette** the reels turn and the tape winds from one to the other as the song plays. On the **record** the arm
  moves inwards. **Minimal** has a large cover, the title and the artist beside it, and a line for the time.
- A list shows up to 5000 songs with small covers, sorted by artist, album and track. It takes MP3, FLAC, Ogg, Opus, M4A and WAV.
- One song follows another without a gap.
- **From another device** you get the title, the artist, the time, the cover if the device gives covers, and the keys to pause and skip.
- The music goes on behind other apps, and the orange keys for the music work there too.

## Decisions

| Choice | Why |
| --- | --- |
| There are three looks, and V changes them. | They suit different moods, and one key is enough (chosen by the owner). |
| **A cover keeps its own colours and its whole picture.** Music only makes it smaller. | It is somebody's art, so the theme doesn't touch it (decided by the owner). |
| A song without a cover shows a plain note. | It must not look like a cover. |
| Long names move to the left, wait and start again, like the names under the tiles of Home. In the list only the selected row moves. | You can read the whole name, and only one thing in a list moves. |
| The record shows the name of the other device in place of the word Bluetooth. | The name says which one plays. |
| In Minimal the title has the normal letters, in the middle of the room beside the cover, under a short line in the highlight colour. | Twice as large, each letter was made of blocks and hard to read, and only ten fit on a line. The large font of the kit has no Chinese characters (found by the owner). |
| **The orange keys** for pause and skip reach Music on each of its screens, and behind other apps. | They have no other use here, and you shouldn't have to go back for them. |
| Sound counts as playing, also when the phone says `paused`. After 2 seconds the title is `Another App`. | An iPhone goes on telling about the paused song when another app plays. Music then showed `There are no songs yet.` over sound (found by the owner). |
| After a pause Music waits 30 seconds before it believes the sound. | A stream may go on for a moment after a pause. |
| Without a title, the name of the app on the phone is shown. | It is better than nothing, and the phone tells it. |
| Without songs on the device, a connected device shows at once, also when it is paused. | It says more than an empty list. |
| Keyboard keeps the orange keys while it is in front. | There they are for the computer that it controls. |
| Z in the first three seconds goes to the song before, and later to the start of this one. | Other players do the same. |
| Others see the device for 3 minutes, and only after Enter. | Nobody finds it by chance. |
| A new device needs your yes, and both screens show the same code. No answer for 55 seconds is a no. | Only your devices play here. |
| Music doesn't mark a device as trusted. | That would open every service to it. It may only send sound and take the keys for the music. |
| A song pauses when another device starts. | Two at once is noise. |
| A device that can't show a code starts on **No**. With a code, **Allow** is selected. Both take only a fresh key, after 0.6 seconds. | Without a code there is nothing to compare, so a quick Enter lets nobody in. |
| Pulling out the headphones pauses, or mutes the other device. | The speaker shouldn't start by surprise. |
| Music says that it is quiet only after `wpctl` has muted each Bluetooth stream. Otherwise it says that the sound may go on, and tries again every second until it works or the headphones are back. | The notice used to come before the mute, also when no stream was found. |
| Leaving Music pauses the other device, and then turns its sound on again, with up to three tries. | The sound shouldn't come from the speaker for a moment, and a stream must not stay muted for the next time. |
| Music never turns a radio on or off. It says when Bluetooth is off. | You may have a reason. |
| Without permission to use the hardware the other device is an invented one, whatever else is set. The address of a bus is no permission. | Music changes who may see the computer. The address is a variable of Linux that a desktop may set by itself. |

## How It Works

The [README of Music](../../../apps/music/README.md) explains the code: the programs that it starts, how songs follow without a gap, Bluetooth, the covers and the files.

## Tested

- **Headless:** The tests run with invented songs, stand-ins for BlueZ and `wpctl`, and an invented phone that gives covers. They also ran in a container of Debian 13
  with ffmpeg, PipeWire and a real D-Bus. There 5000 songs took about a second the first time, on a Mac.
- **On the device, on Dec 22, 2026, with an iPhone,** these were tested: the sound, the title and the cover in all three looks, a cover after each change of the song, long names, and the orange keys for
  pause and next, also on Home and in Calculator. While names scroll, Music took 9 to 23% of the processor.
- **On the device** MP3, FLAC and WAV played without a gap. Music from a Mac played while Keyboard typed on it.
- These **haven't been tried yet**: covers from other phones, the orange key for the song before, real headphones, for which the jack must report a switch to Linux, and songs from the Music folder by ear. The
  [hardware tests](../6-hardware-tests.md#8-music) have the steps.

## Ideas

- [NFC music cards](09-nfc.md) are to start their album here. Until then the card says `Play It in Music`.
- Jumping within a song and playlists are ideas too.

**Next:** [Camera](12-camera.md) · **Back:** [The Design of the Apps](README.md)

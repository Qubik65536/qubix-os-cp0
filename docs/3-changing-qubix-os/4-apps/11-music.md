# Music

Music plays the songs on the device, and what another device sends over Bluetooth. [Source](../../../apps/music) · [How to Use It](../../1-using-qubix-os/6-apps/04-music.md)

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![Night Bus stands on the label of a cassette, with its cover beside it.](../../pictures/music-cassette.png) | ![The cover is a sleeve with a record half out of it.](../../pictures/music-record.png) | ![The cover is on the left, and the title stands beside it in large letters.](../../pictures/music-minimal.png) |
| **In Orange** | **No Cover** | **From Another Device** |
| ![The cassette is in the orange theme, and the cover has the same colours as before.](../../pictures/music-cassette-orange.png) | ![A note on a tile stands in the place of the cover.](../../pictures/music-no-cover.png) | ![Glass Garden from Sample Laptop plays on the record, with its cover.](../../pictures/music-remote-record.png) |

All songs and covers in these pictures are invented.

## What It Does Now

- There are two **sources**: the songs in `~/Music`, and Bluetooth. Pause and skip act on the one that plays.
- There are three **looks**. On the **cassette** the reels turn and the tape winds from one to the other as the song plays. On the **record** the arm
  moves inwards. **Minimal** has a large cover, large letters and a line for the time.
- A list shows up to 5000 songs with small covers, sorted by artist, album and track. It takes MP3, FLAC, Ogg, Opus, M4A and WAV.
- One song follows another without a gap.
- **From another device** you get the title, the artist, the time, the cover if the device gives covers, and the keys to pause and skip.
- The music goes on behind other apps, and the orange keys for the music work there too.

## Decisions

| Choice | Why |
| --- | --- |
| There are three looks, and V changes them. | They suit different moods, and one key is enough (chosen by the owner). |
| **A cover keeps its own colours and its whole picture.** Music only makes it smaller. | It is somebody's art, so the theme doesn't touch it (decided by the owner). |
| A song without a cover shows a plain note. | It mustn't look like a cover. |
| Long names move to the left, wait and start again, like the names under the tiles of Home. In the list only the selected row moves. | You can read the whole name, and only one thing in a list moves. |
| The record shows the name of the other device in place of the word Bluetooth. | The name says which one plays. |
| In Minimal a title of three lines starts higher up. | Nothing touches the line for the time. |
| **The orange keys** for pause and skip reach Music on each of its screens, and behind other apps. | They have no other use here, and you shouldn't have to go back for them. |
| Sound counts as playing, also when the phone says `paused`. After 2 seconds the title is `Another app`. | An iPhone goes on telling about the paused song when another app plays. Music then showed `No songs yet` over sound (found by the owner). |
| After a pause Music waits 30 seconds before it believes the sound. | A stream may go on for a moment after a pause. |
| Without a title, the name of the app on the phone is shown. | It is better than nothing, and the phone tells it. |
| Without songs on the device, a connected device shows at once, also when it is paused. | It says more than an empty list. |
| Keyboard keeps the orange keys while it is in front. | There they are for the computer that it controls. |
| Z in the first three seconds goes to the song before, and later to the start of this one. | Other players do the same. |
| Others see the device for 3 minutes, and only after Enter. | Nobody finds it by chance. |
| A new device needs your yes, and both screens show the same code. No answer for 55 seconds is a no. | Only your devices play here. |
| Music doesn't mark a device as trusted. | That would open every service to it. It may only send sound and take the keys for the music. |
| A song pauses when another device starts. | Two at once is noise. |
| Pulling out the headphones pauses, or mutes the other device. | The speaker never starts by surprise. |
| Music never turns a radio on or off. It says when Bluetooth is off. | You may have a reason. |

## How It Works

### Songs

- **Playing.** Each song has its own `ffmpeg`, which writes samples to a pipe. [playback.zig](../../../apps/music/src/playback.zig) moves them on to
  `pacat` with each tick, about a second ahead. The next song gets its `ffmpeg` 15 seconds before the end of this one, because a start can take
  seconds on the device. A pause ends the player and keeps the last samples, so going on starts from what you really heard. `ffmpeg` may
  open only files, and only the kinds above.
- **The list.** [tags.zig](../../../apps/music/src/tags.zig) reads title, artist, album, track, length and the place of the cover itself. `ffprobe` would take
  too long, and only gets the files whose length can't be told. Anyone can write tags, so every length is checked. The list is kept in
  `~/.local/state/qubix/music/songs`, and later only new and changed files are read.
- **Limits:** The list takes up to 5000 songs from 2000 folders, up to 10 deep. Links that lead out of the folder are skipped. After ten files in a row that can't be played Music stops.
- **Covers.** The app reads a PNG of up to 1200 pixels a side itself. `ffmpeg` reads everything else, one at a time, within 20 seconds.
  [cover.zig](../../../apps/music/src/cover.zig) makes them smaller. 48 small covers stay in memory.

### Music from Another Device

WirePlumber, a part of the sound service PipeWire, already plays what another device sends (the Bluetooth
[A2DP sink role](https://pipewire.pages.freedesktop.org/wireplumber/daemon/configuration/bluetooth.html)). Music asks BlueZ, Linux's Bluetooth service, for
the rest over **D-Bus**, the socket on which such services take calls. `kit.dbus.Bus` never waits: answers come with a later tick.

| Step | What Music Does |
| --- | --- |
| You press Enter on Bluetooth. | It writes BlueZ's values of Discoverable, Pairable and their time limits to `~/.local/state/qubix/music/bluetooth`, then sets both for 180 seconds. BlueZ ends them if Music can't. |
| A device asks to pair. | BlueZ asks the object `/qubix/music/agent`, and Music shows the name and the code. |
| A device wants a service. | It allows sound and remote control, and nothing else. |
| A device connects, or you stop, leave or quit. | It puts the values back and deletes the file. A file that is there at the start means a crash, and is put back first. |

The title, the time and the keys use `MediaPlayer1` of BlueZ. The volume of the other device isn't touched.
[stream_mute.zig](../../../apps/music/src/stream_mute.zig) mutes only its stream, with `wpctl`.

**The cover** comes from the phone itself. BlueZ would need another program for it, so
[phone_cover.zig](../../../apps/music/src/phone_cover.zig) asks over sockets of its own, which any user may open:

1. The phone's list of services (SDP) says at which port it gives covers. Many devices give none, and then the note stays.
2. A connection to that port speaks OBEX, a small protocol for files. Only while it is open does BlueZ tell the name of each cover, so it stays open.
3. For each new name Music gets the small picture, a JPEG of 200 by 200 pixels.

The phone sends all of this, so every length is checked, and a picture may have up to 256 KB. It is kept in a file that only the user can read, in
`$XDG_RUNTIME_DIR/qubix`, and deleted when Music ends.

### The Orange Keys Behind Other Apps

The system sends them to the apps in the background as `media play`, `media next` and `media previous`.
[How apps run](../3-system/15-how-apps-run.md#the-keys-for-the-music) has the details.

### Headphones

[headphones.zig](../../../apps/music/src/headphones.zig) asks the input devices for the switch `SW_HEADPHONE_INSERT` with each tick. That the jack of the device has
one is still to be checked. Without it nothing pauses.

### In the Emulator

There is no Bluetooth. Enter in the sources lets an invented laptop ask after three seconds. With an empty Music folder the emulator has eight invented
songs with tunes and covers. Songs of your own play there if `ffmpeg` is installed.

## Tested

- **Headless:** 63 tests run with invented songs, a stand-in for BlueZ and an invented phone that gives covers. They also ran in a container of Debian 13
  with ffmpeg, PipeWire and a real D-Bus. There 5000 songs took about a second the first time, on a Mac.
- **On the device, on Dec 22, 2026, with an iPhone,** these were tested: the sound, the title and the cover in all three looks, a cover after each change of the song, long names, and the orange keys for
  pause and next, also on Home and in Calculator. While names scroll, Music took 9 to 23% of the processor.
- **On the device** MP3, FLAC and WAV played without a gap. Music from a Mac played while Keyboard typed on it.
- These **haven't been tried yet**: covers from other phones, the orange key for the song before, real headphones, and songs from the Music folder by ear. The
  [hardware tests](../6-hardware-tests.md#8-music) have the steps.

## Ideas

- [NFC music cards](09-nfc.md) are to start their album here. Until then the card says `Play it in Music`.
- Jumping within a song and playlists are ideas too.

**Next:** [Camera](12-camera.md) · **Back:** [The Design of the Apps](README.md)

# Music

## Design

**Built on Dec 22, 2026.** Playing songs, all three looks and one song following another without a gap were
tried on the device, and so was becoming visible; receiving from another device wasn't yet. **Music** plays
the songs on the device, and it plays what another device sends over Bluetooth: a laptop, a phone, a tablet or another computer. The app calls these
two its **sources**.

**The player** opens first. It shows the cover, the title, the artist, the time and the volume. It has three
looks, and `V` changes from one to the next and names it. Music keeps the look for the next time.
All songs and covers in these pictures are invented.

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![Night Bus on the label of a cassette, with its cover beside it](../../pictures/music-cassette.png) | ![The cover as a sleeve with a record half out of it](../../pictures/music-record.png) | ![The cover on the left, and the title in large letters beside it](../../pictures/music-minimal.png) |
| **In orange** | **No cover** | **From another device** |
| ![The cassette in the orange theme, with the same colours in the cover](../../pictures/music-cassette-orange.png) | ![A note on a tile in the place of the cover](../../pictures/music-no-cover.png) | ![Glass Garden from Sample Laptop on the record](../../pictures/music-remote-record.png) |

| Look | What it shows |
| --- | --- |
| Cassette | The title is on the label of a tape. Its reels turn, and the tape winds from one to the other as the song plays. The cover is beside it. |
| Record | The cover is a sleeve with a record half out of it. The record turns and the arm moves inwards. |
| Minimal | The cover fills the left side. Beside it are the title in large letters, the artist and a thin line for the time. The volume shows only while you change it. |

| Key | In the player |
| --- | --- |
| Space | pause and go on |
| Z and C | the song before and the next one |
| F and X | volume |
| Enter | the songs |
| S | the sources |
| V | the look |

Z in the first three seconds goes to the song before, and later to the start of this one. The songs
play in the order of the list, one after the other without a gap, and stop at its end.

Nothing moves while the music is paused, and nothing is drawn while the app isn't in front.
The music goes on when you go Home, and the [app switcher](../system/app-switcher.md) shows that it plays.

**The songs** are a list with a small cover, title, artist and length for each. They come from the Music
folder of the user and the folders in it, sorted by artist, album and track. The folder is
`~/Music`, or the one that the desktop has set. The files are MP3, FLAC, Ogg, Opus, M4A and WAV.
Music reads up to 5000 songs in up to 2000 folders, 10 deep. It says when there are more. It skips
links that lead out of the folder. A file that can't be played is named and skipped, and after ten of
those in a row Music stops.

![The list of songs with small covers in their own colours, and Night Bus selected](../../pictures/music-songs.png)

Playing needs `ffmpeg`, which the stock device has. Without it Music says what to install.

**Covers** always keep their own colours and their whole picture (decided on Dec 22, 2026). Music only makes
them smaller, and never recolours, dots or cuts them. One that isn't square gets empty space beside it. The
cover comes from the music file, or from a picture in the same folder. Over Bluetooth many devices send
only the title and the artist. A song without a cover shows a plain placeholder in the colours of the theme,
which doesn't pretend to be a cover.

**The sources** are Songs here and Bluetooth.

| Visible to others | A new device asks |
| --- | --- |
| ![Bluetooth, visible for 2:58, and the name to choose on the other device](../../pictures/music-visible.png) | ![Let Sample Laptop play music here? It must show the code 482 913 too](../../pictures/music-question.png) |

- Enter on Bluetooth makes the device visible to others for 3 minutes, and only then. It says how
  to connect: open Bluetooth on the other device and choose this one's name.
- Bluetooth is as before once a device has connected, when you press Enter again, when you go Home,
  when you quit, and at the next start if Music crashed.
- A new device can play only after you allow it. Both screens show the same code. No answer for 55
  seconds means no. The bond with a device that you refuse is removed, and it can't ask again
  until you make this one visible again.
- An allowed device may send music and take the keys for pause and skip, and nothing else. Music
  doesn't mark it as trusted, as that would open every service to it.
- A song that plays here pauses when the other device starts. The keys for pause and skip then
  act on the other device.
- Unplugging the headphones pauses the song, and mutes a stream from another device, so the
  speaker never starts by surprise. Space goes on.
- Music never turns a radio on or off. When Bluetooth is off, blocked or not there, it says so.

Tested with invented songs and a stand-in for Bluetooth, and in a container of Debian 13 with ffmpeg,
PipeWire, a real D-Bus and a stand-in for BlueZ, Linux's Bluetooth service. **To try on the device:**
the sound, a real laptop and phone, the unplugged headphones, and how much of the processor it takes
([hardware tests](../hardware-tests.md#8-music)).

The [Bluetooth A2DP sink role](https://pipewire.pages.freedesktop.org/wireplumber/daemon/configuration/bluetooth.html)
does the receiving. *Planned:* [NFC music cards](nfc.md#design) start their album here. Until then the card says so: Music
may play in the background already, so the system has to hand it the album.

## How it works

[Music](../../../apps/music) starts one `ffmpeg` for each song. It writes samples to a pipe, and
[playback.zig](../../../apps/music/src/playback.zig) moves them on to `pacat` on each tick. It reads about a second
ahead. The next song gets its `ffmpeg` 15 seconds before the end of this one, as a start can take seconds on
the device, so there is no gap. A pause ends the player at once and keeps the last samples, so going on starts
from what was really heard. ffmpeg may open only files and only the formats of music.

**The list.** [tags.zig](../../../apps/music/src/tags.zig) reads title, artist, album, track, length and the
place of the cover itself, as `ffprobe` would take too long for each song; that only gets the files whose
length it can't tell. Tags come from anyone, so every length is checked. The list is kept in
`~/.local/state/qubix/music/songs`, and later starts read only files with a new size or date. In a container
on a Mac 5000 songs took about a second the first time.

**Covers.** A PNG up to 1200 pixels a side is read in the app, and everything else by `ffmpeg`, one at a
time, within 20 seconds. [cover.zig](../../../apps/music/src/cover.zig) scales by averaging and never changes a colour.
48 small covers stay in memory.

**Bluetooth.** WirePlumber already plays what another device sends. Music only asks BlueZ, Linux's Bluetooth
service, over **D-Bus**, the socket on which such services take calls. `kit.dbus.Bus` connects, signs in as the
user, sends calls and gives answers and signals on a later tick; it never waits. It also takes calls: BlueZ asks the
object `/qubix/music/agent` whether a new device may pair.

| Step | What Music does |
| --- | --- |
| Enter on Bluetooth | writes the values of Discoverable, Pairable and their time limits to `~/.local/state/qubix/music/bluetooth`, then sets both for 180 seconds. BlueZ ends them itself if Music doesn't |
| A device asks | shows its name and code; the answer goes back to BlueZ |
| A service is asked for | allows the audio and remote control services only |
| Connected, stopped, left or quit | puts the four values back and deletes the file. A file that is there at the start means a crash, and is put back first |

The title, the time and the keys use BlueZ's `MediaPlayer1`. Its volume isn't touched.
[stream_mute.zig](../../../apps/music/src/stream_mute.zig) mutes only the stream whose name has `bluez_input`, with
`wpctl set-mute`.

**Headphones.** [headphones.zig](../../../apps/music/src/headphones.zig) asks the input devices for the switch
`SW_HEADPHONE_INSERT` on each tick. That the jack of the device has it is an assumption, to be checked there. Without
one, nothing pauses.

In the emulator there is no Bluetooth: Enter in the sources lets an invented laptop ask after three seconds. With an
empty Music folder the emulator has eight invented songs with tunes and covers made by the app. Songs of your
own play there if `ffmpeg` is installed.

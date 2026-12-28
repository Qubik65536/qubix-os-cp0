# Music

Music plays the songs in the user's Music folder. It also controls what another device plays here over Bluetooth.
[How to Use It](../../docs/1-using-qubix-os/6-apps/04-music.md) · [Design](../../docs/3-changing-qubix-os/4-apps/11-music.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It finds the folders and starts the app. |
| [screen.zig](src/screen.zig) | It has the screens and the keys, and joins all other parts. |
| [library.zig](src/library.zig), [tags.zig](src/tags.zig) | They find the songs and read their tags. |
| [playback.zig](src/playback.zig) | It decodes the songs and feeds the player. |
| [cover.zig](src/cover.zig) | It loads covers and makes them smaller. |
| [receiver.zig](src/receiver.zig) | It speaks with BlueZ, the Bluetooth service of Linux. |
| [phone_cover.zig](src/phone_cover.zig) | It gets covers from a phone. |
| [stream_mute.zig](src/stream_mute.zig), [headphones.zig](src/headphones.zig) | They mute the other device, and notice when headphones are pulled out. |
| [look.zig](src/look.zig), [cassette.zig](src/cassette.zig), [record.zig](src/record.zig), [minimal.zig](src/minimal.zig) | They draw the three looks. |
| `src/sample_*.zig` | They invent songs and a laptop for the emulator and the tests. |

## How It Works

```text
Song file ─> ffmpeg ─> pipe ─> ring buffer ─> pipe ─> pacat ─> speaker

Phone ─ Bluetooth ─> BlueZ ─> WirePlumber and PipeWire ─────> speaker
                       └─ D-Bus: title, time, keys, pairing ─> Music
```

The app has one thread, and nothing in it waits. On each [tick](../../docs/2-making-apps/07-how-an-app-works.md#time) every part does what is possible at once. Ticks come every 100 ms while
music plays, and more often while a part is busy. Behind other apps they come every 200 ms, nothing is drawn, and the system passes on
[the orange keys](../../docs/3-changing-qubix-os/3-system/15-how-apps-run.md#the-keys-for-the-music).

### The List of Songs

The library reads the folder in slices of 12 ms. It takes the endings `mp3`, `flac`, `ogg`, `opus`, `m4a` and `wav`, and skips hidden files and all links. `tags.zig` reads the
**tags**, such as the title, itself: ID3, the comments of FLAC and Ogg, MP4 atoms and RIFF chunks. `ffprobe` is slower, so it only gets files that do not tell their length. A
cache keeps the list. A file whose size and time are the same as there is not read again.

### Playing a Song

Each song gets its own `ffmpeg`, which decodes MP3, FLAC, Vorbis, Opus, AAC or WAV:

```text
ffmpeg -nostdin -v quiet -protocol_whitelist file -format_whitelist mp3,flac,ogg,mov,mp4,m4a,wav,w64,aac,aiff
       -i file:SONG -map 0:a:0 -f s16le -ar 48000 -ac 2 pipe:1
```

- **The output is PCM**, plain samples: 48,000 a second, two channels, 16 bits. The whitelists keep a playlist with the name of a song from opening other files.
- **The ring buffer** holds 2 seconds. It keeps what was sent last, so about 1.2 seconds wait ahead.
- **There is no gap.** The `ffmpeg` of the next song starts 15 seconds before the end of this one, and its samples follow in the same ring.
- **A pause** ends the player at once. The song then goes on from what was really heard, which the app works out from the pipe and the delay of the player.
- **The start** has 200 ms of silence, because the amplifier of the device swallows the first sound.

### Covers

A cover is the picture in the file, or `cover` or `folder` with `.jpg`, `.png` or `.jpeg` beside it. The app reads a PNG of up to 1,200 pixels a side and 3 MB itself. `ffmpeg`
converts the others to PPM, a format without compression, one at a time.

### Music from Another Device

**The sound never passes through Music.** The phone sends it with A2DP, the Bluetooth profile for stereo sound. The phone and the sound service agree on the codec, and WirePlumber
plays it. Music asks BlueZ for the rest over D-Bus, the socket on which services of Linux take calls:

1. **Visible.** Enter saves four values of BlueZ in a file, with the address of the adapter, then makes the device discoverable and pairable for 180 seconds. If BlueZ refuses one of these, everything is put back.
2. **Pairing.** The app is an **agent**, the program that BlueZ asks. BlueZ calls `/qubix/music/agent` with the code, and the user has 55 seconds to answer.
3. **Services.** The agent allows only those for sound and remote control, `110a` to `110f`.
4. **Playing.** `MediaPlayer1` gives the title and the time, and takes the keys. `MediaTransport1` tells whether sound arrives.
5. **The end.** The four values are put back when a device connects, and when you stop, leave or quit. One that BlueZ refuses is tried again, four times in all. The file goes only when all four are back. One that is still there at the next start is put back first, on the same adapter.

### The Cover from the Phone

`phone_cover.zig` opens L2CAP sockets, the packet connections of Bluetooth, which need no root:

1. It asks SDP, the phone's list of services, for the port of its covers.
2. It connects there with OBEX, a small protocol for files, and stays connected. BlueZ tells the names of the covers only meanwhile.
3. For each new name it gets the thumbnail, a JPEG of 200 x 200 pixels.

### Mute and Headphones

`wpctl set-mute` mutes only the streams of phones, those with `bluez_input` in `wpctl status -n`. The app counts them as muted once each command has ended well. No stream, an error or no answer
for 2 seconds is a failure, and is tried again after a second. The headphones are the switch `SW_HEADPHONE_INSERT` of an input device. Whether
the device has one is still to be checked. Without it nothing pauses.

## Files and Settings

| Path | What It Is |
| --- | --- |
| `~/Music` | It has the songs. `XDG_MUSIC_DIR` or `~/.config/user-dirs.dirs` can name another folder, and `QUBIX_MUSIC` wins over both. |
| `~/.local/state/qubix/music/songs` | It is the cache of the list. One that makes no sense, or has a path that is too long for this system, is left out, and the folder is read again. |
| `~/.local/state/qubix/music/bluetooth` | It has the four values of BlueZ until all of them are back. |
| `~/.config/qubix/music.conf` | It has the look, such as `look = record`. |
| `$XDG_RUNTIME_DIR/qubix/phone-cover-N.jpg` | It is the last cover of the phone. Only the user can read it, and it is deleted at the end. |

The variables for tests are in [Samples for Hardware That Isn't There](../../docs/3-changing-qubix-os/4-apps/README.md#samples-for-hardware-that-isnt-there).

## Limits

| Limit | Why |
| --- | --- |
| The list has up to 5,000 songs from 2,000 folders, 10 deep. | The memory for it is fixed. |
| A tag has up to 160 bytes, and a file gets up to 400 reads. | Anyone can write tags, and a broken file must not hold up the list. |
| A picture for `ffmpeg` has 20 seconds and 50 million pixels. | One bad picture must not stop the others. |
| A cover from a phone has up to 256 KB. | The phone decides what it sends. |

## When Something Fails

- Without `ffmpeg` the app says `Install ffmpeg to play music.`
- A song that gives no sound for 20 seconds, or cannot be decoded, is skipped. After ten in a row the music stops.
- The sources say why Bluetooth is missing. The app looks again every 5 seconds.
- A volume that can't be changed or saved says so. Music writes only the volume and mute into the settings of the system, and only after a change here.
- A look that can't be saved says so. A `music.conf` that can't be read, or has more than 256 bytes, stays as it is, and the look lasts until Music ends.
- If the other device can't be muted, Music says that the sound may go on.
- A phone gets four tries for its covers, with 10 seconds for each answer. Without one, a note stands in its place.

## Run and Test

```sh
zig build                             # In the repository.
cd emulator
QUBIX_OPEN=music cargo run            # QUBIX_MUSIC=/home/ada/songs gives another folder.
```

An empty folder gives eight invented songs. The Bluetooth of the computer, the headphone jack and `wpctl` are only used there with `QUBIX_HARDWARE=real`. **Music then changes who may see your computer and pair with it.** To try it with a Bluetooth service of your own, also set
`DBUS_SYSTEM_BUS_ADDRESS` to the socket of its bus, such as `unix:path=/tmp/bus`. Alone this variable changes nothing, because a desktop may set it for every program. The path has up to 103 bytes on macOS and 107 on Linux.
When it is longer or nothing listens there, Bluetooth is missing, and Music never takes another bus instead. **Bluetooth** in the sources lets an invented laptop ask after three seconds.

`./qubix test music` runs the tests, as `zig build test` does in this folder. A stand-in for D-Bus plays BlueZ, a shell script plays `wpctl`, and an invented phone gives covers. Then
the real program runs without a screen or sound, with keys from its standard input.

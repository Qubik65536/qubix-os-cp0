# GPS

GPS reads a GPS receiver on the serial port, shows position, speed and satellites, and records tracks as GPX files.
[How to Use It](../../docs/1-using-qubix-os/6-apps/11-gps.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/06-gps.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It turns the power on, opens the port and runs `--check`. |
| [nmea.zig](src/nmea.zig) | It reads the receiver's sentences. |
| [track.zig](src/track.zig) | It has the points of a track and its statistics. |
| [gpx.zig](src/gpx.zig) | It writes a track as a file. |
| [screen.zig](src/screen.zig) | It handles the keys, the time that passes, and the pages. |
| [walk.nmea](src/walk.nmea) | It is a sample walk, for the emulator and the tests. |

## How It Works

```text
receiver -> /dev/serial0 -> lines -> live values -> screen
                                         |-> track -> ~/tracks/track-….gpx
                                         |-> last fix, for other apps
```

1. The app opens `/dev/serial0` and locks it with `flock`, so that no other app takes some of the bytes. It sets **115,200 baud**, 8 data bits, no parity, 1 stop bit,
   without flow control. It turns off the port's echo, which would send each line back, and never writes to the receiver.
   Before that it remembers the settings of the port, and gives them back when it lets go of the port: at its end, after an error, and before it opens the port again. A small helper,
   the step `port` of the same program, does this when the app crashes or is killed.
2. It turns on the [power of the cap](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#the-power-of-a-cap): `ext_5v_out` on, and where they exist `grove_5v_out` on
   and `grove_fun` off.
3. Every 250 ms it reads what has come, puts it together into lines, and gives each line to `nmea.zig`.
4. Once RMC and GGA have the same time, the app keeps the fix, and adds a point while it records. Receivers send the two in either order.

### NMEA Sentences

**NMEA 0183** is the text format of GPS receivers. A sentence is a line such as `$GNRMC,…*5A`. The two digits at the end are the **checksum**, the XOR of all
characters between `$` and `*`. A line without a right checksum changes nothing. When the end of a line is lost, the sentence after it on the same line still counts.

| Sentence | What the App Takes from It |
| --- | --- |
| RMC | Time, Date, Position, Speed and Course |
| GGA | Altitude, Satellites in Use, and HDOP |
| GSA | A Fix with or without Height, PDOP and VDOP |
| GSV | Satellites in View, Counted for Each System and Added Up |

Receivers may also send GLL, VTG and ZDA. They repeat what RMC has, so the app doesn't use them.

The two letters before the name are the system, such as `GP` for GPS or `GB` for BeiDou.
When RMC is not valid or has no position, or GGA has the quality 0, there is no **fix**, which is a known position, and the live values go away.
The same happens 5 seconds after the last RMC. Without GGA the values of GGA go away, and the position stays.

A field that can't be right, such as a latitude without `N` or `S`, a quality that is no number, or February 30, counts as missing.

### Tracks

- The distance is added up from every fix, in metres east and north of the first point. A lost fix starts a new stretch, and the gap adds nothing.
- Time goes by the clock of the receiver. When that goes back, or forward by more than 10 minutes, a new stretch starts too, and no time is added. A sentence without a date
  has the date of the last one, or that of the next day when midnight has passed.
- The track holds 4,096 points. When it is full, every second point goes, and from then on only half as many new ones are kept, down to one of 64 fixes. So a long track keeps its
  shape, its newest point is always there, and there is room for each new stretch.
- The file is **GPX 1.1**, an XML format that map programs read. Each stretch is a `trkseg`, and each point has latitude, longitude, altitude and the time in UTC.

The track is written when the recording stops, also when the app is closed or the system ends. The file has the mode `0600`, so other users of the device can't read it.

A **draft** covers what goes wrong. It is the same file in the state folder of the app, written under another name first, so that there is always a whole one.

- **While it records,** GPS writes the draft every 5 minutes. A crash or a power cut costs what came after the last one.
- **When `~/tracks` can't be written,** GPS writes the draft at once. The track stays on the screen until it is saved or discarded.
- **At the next start,** GPS moves its drafts to `~/tracks` and says so. A draft that can't go there stays.
- **A draft is locked** while its GPS runs. The lock ends with the process, so another GPS that starts leaves the draft of a running one alone. A state folder that knows no locks keeps its
  drafts, and GPS says so. One where nothing can be deleted keeps them too, so that a track isn't saved again at each start.
- **Each recording has its own draft.** When the name is taken by a draft that still waits, the new one gets `-2`, and so on up to `-99`.

### In the Background

The app has `background = yes`, so it goes on reading and recording behind other apps. Only one program can read the port. So GPS keeps its last fix
in a file for the others, as [The User's Place](../../docs/3-changing-qubix-os/4-apps/18-satellites.md#the-users-place) says. A recording that is played back is not kept.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/tracks/track-20261219-120000.gpx` | It is a track, named by the local time at which it started. A second one of the same second gets `-2`, and so on up to `-99`. |
| `~/.local/state/qubix/gps/` | It has the drafts of tracks that aren't in `~/tracks` yet. |
| `~/.local/state/qubix/last-fix` | It has the last fix. |
| `QUBIX_HARDWARE` | With `none`, as in the emulator, GPS neither switches power nor opens `/dev/serial0`, and `--check` says so. |
| `QUBIX_GPS` | It names another port, or a file of sentences. It counts in the emulator too, as you chose it. GPS doesn't switch the power of such a port. A port is locked too, and keeps the speed that the system has set while GPS reads it. It also gets back its settings. A file is played one second at a time, and starts over at its end. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Points of a Track | 4,096 | They have a fixed place in memory. |
| One Sentence | 20 Fields | The app needs none after these. |
| A File in `QUBIX_GPS` | 1 MiB | It has a fixed place in memory. Of a longer one GPS plays the lines that fit, and says so. |
| Width of the Trail | 40 m or More | Otherwise the noise of a receiver at rest would look like a walk. |

## When Something Fails

- After 5 s without a sentence the screen says `No Data`, and the track gets a gap. If no sentence ever came, it says `There is no GPS.`, what to connect, and that nothing comes from the port, or `The GPS can't be read.` after
  more than 64 bytes. With `console=` for this port in `/proc/cmdline` it says `The port isn't free.`
- When no new position comes for 5 s, the live values go away and the track gets a gap, also when other sentences still come.
- When the port or file in `QUBIX_GPS` isn't there or can't be read, the screen names it. Enter tries again.
- When the port cannot be opened, it says `The port of the GPS can't be used.` and why, for example that `enable_uart=1` is missing in `/boot/firmware/config.txt`. When another app has the lock, it
  says `The GPS is in use.`
- In these cases Enter turns the power off, if no other app needs it, and starts again at step 1.
- A track that cannot be saved gives a notification with the reason, such as `Not saved. ~/tracks is read-only.` A file that fails part way is removed. The track stays, and Enter tries again.
- When there is no room for a draft either, Esc asks before it leaves, as the track would be lost.
- In the emulator without `QUBIX_GPS`, it says `There is no GPS here.`

## Run and Test

```sh
./qubix test gps       # The tests, and a run without a screen that plays walk.nmea.
QUBIX_GPS=../apps/gps/src/walk.nmea ./qubix run gps    # The emulator. The path counts from emulator/.
qubix-gps --check      # On the device: the port, the power and each kind of sentence. Quit GPS first.
```

The tests use the sample walk, which has five seconds without a fix, a pipe and a pseudo-terminal in place of the port, folders that cannot be written, and lines of random
characters. They also read a saved GPX file back.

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

1. The app turns on the [power of the cap](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#the-power-of-a-cap): `ext_5v_out` on, and where they exist `grove_5v_out` on
   and `grove_fun` off.
2. It opens `/dev/serial0` at **115,200 baud**, 8 data bits, no parity, 1 stop bit, without flow control. It turns off the port's echo, which would send
   each line back, and never writes to the receiver.
3. Every 250 ms it reads what has come, puts it together into lines, and gives each line to `nmea.zig`.
4. A GGA sentence ends the second: the app then keeps the fix, and adds a point while it records.

### NMEA Sentences

**NMEA 0183** is the text format of GPS receivers. A sentence is a line such as `$GNRMC,…*5A`. The two digits at the end are the **checksum**, the XOR of all
characters between `$` and `*`. A line without a right checksum changes nothing.

| Sentence | What the App Takes from It |
| --- | --- |
| RMC | Time, Date, Position, Speed and Course |
| GGA | Altitude, Satellites in Use, and HDOP |
| GSV | Satellites in View, Counted for Each System and Added Up |

HDOP says how well the satellites are spread, and lower is better. The two letters before the name are the system, such as `GP` for GPS or `GB` for BeiDou.
When RMC is not valid or GGA has the quality 0, there is no **fix**, which is a known position, and the live values go away.

### Tracks

- The distance is added up from every fix, in metres east and north of the first point. A lost fix starts a new stretch, and the gap adds nothing.
- The track holds 4,096 points. When it is full, every second point goes, and from then on only half as many new ones are kept. So a long track keeps its shape, and
  its newest point is always there.
- The file is **GPX 1.1**, an XML format that map programs read. Each stretch is a `trkseg`, and each point has latitude, longitude, altitude and the time in UTC.

The track is written only when the recording stops. If the app is ended before that, the track is lost.

### In the Background

The app has `background = yes`, so it goes on reading and recording behind other apps. Only one program can read the port. So GPS keeps its last fix
in a file for the others, as [The User's Place](../../docs/3-changing-qubix-os/4-apps/18-satellites.md#the-users-place) says. A recording that is played back is not kept.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/tracks/track-20261219-120000.gpx` | It is a track, named by the local time at which it started. A second one of the same second gets `-2`, and so on up to `-99`. |
| `~/.local/state/qubix/last-fix` | It has the last fix. |
| `QUBIX_GPS` | It names another port, or a file of sentences. A port keeps the speed that the system has set. A file is played one second at a time, and starts over at its end. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Points of a Track | 4,096 | They have a fixed place in memory. |
| One Sentence | 20 Fields | A longer one is damaged. |
| A File in `QUBIX_GPS` | 1 MiB | It is read as a whole. |
| Width of the Trail | 40 m or More | Otherwise the noise of a receiver at rest would look like a walk. |

## When Something Fails

- After 5 s without a sentence the screen says `No Data`, and the track gets a gap. If nothing ever came, it says `The GPS says nothing.`
- When the port cannot be opened, it says `There is no GPS.` and why, for example that `enable_uart=1` is missing in `/boot/firmware/config.txt`.
- A track that cannot be saved gives a notification with the reason, such as `Not saved. ~/tracks is read-only.` A file that fails part way is removed.

## Run and Test

```sh
./qubix test gps       # The tests, and a run without a screen that plays walk.nmea.
QUBIX_GPS=../apps/gps/src/walk.nmea ./qubix run gps    # The emulator. The path counts from emulator/.
qubix-gps --check      # On the device: the port, the power and the first sentences.
```

The tests use the sample walk, which has five seconds without a fix, a pipe in place of the port, folders that cannot be written, and lines of random
characters. They also read a saved GPX file back.

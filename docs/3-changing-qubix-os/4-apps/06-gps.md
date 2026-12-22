# GPS

GPS shows position, speed and satellites, and records tracks. [Source](../../../apps/gps) · [How to Use It](../../1-using-qubix-os/6-apps/11-gps.md)

![GPS records a walk, with the trail on the left and motion readings on the right.](../../pictures/gps.png)

## What It Does Now

- The trail and the distance stay on the left. **Z C** change only the six readings on the right.
- **Motion** has speed, altitude, course, average and peak speed, and elevation gain. **Position** has latitude,
  longitude, altitude, course, HDOP and the time in UTC. HDOP says how well the satellites are spread, and lower is better.
  **Trip** has the averages of the track, its points and its gaps.
- Satellites in view are the sum of all systems, such as GPS and BeiDou.
- After 5 seconds without a sentence from the receiver, the screen says `NO DATA`.
- A track is named by the local time at which it started, such as `track-20261219-120000.gpx`. If it can't be saved, a notification
  says why, such as `Track not saved: ~/tracks is read-only`. A recording without a point isn't saved.

## Decisions

| Choice | Why |
| --- | --- |
| Tracks are GPX 1.1 files (Dec 20, 2026). | Map and fitness programs read [GPX](https://www.topografix.com/GPX/1/1/). |
| A lost fix is a gap: the trail stops, the live readings go away, and the gap counts neither for distance and average speed nor for elevation. The elapsed time goes on. | The statistics come only from points that were recorded. |
| A track has at most 4,096 points. When it is full, every second one goes, and from then on every second new one is kept. | A long track keeps its whole shape. The distance still counts every fix. |
| Esc while recording saves the track and stays. Only the next Esc quits. | You see the name of the file. |
| GPS only listens. It turns the echo of the port off and writes nothing to the receiver. | An echo would send every sentence back to it. |
| Only a sentence with a right checksum counts. | One that was cut short changes nothing. |
| It keeps its last fix in a file for other apps. | Only one program can read the port. See [the user's place](18-satellites.md#the-users-place). |
| It goes on in the background. | You can use another app during a walk. |

## How It Works

The receiver sends **NMEA sentences**, lines of text, on `/dev/serial0` at 115,200 baud.

| File | What It Does |
| --- | --- |
| [main.zig](../../../apps/gps/src/main.zig) | It turns the power on and opens the port. |
| [nmea.zig](../../../apps/gps/src/nmea.zig) | It reads the sentences RMC, GGA and GSV. |
| [track.zig](../../../apps/gps/src/track.zig) | It has the points of a track and its statistics. |
| [gpx.zig](../../../apps/gps/src/gpx.zig) | It writes the file. Each stretch with a fix is a `trkseg`, so a gap stays a gap. A file that fails part way is removed. |
| [screen.zig](../../../apps/gps/src/screen.zig) | It draws the pages and the trail. |

If the system ends the app during a recording, the track is lost.

`QUBIX_GPS` names another port, or a file that is played back one second at a time, such as the recorded walk in
`apps/gps/src/walk.nmea`. A port named like this keeps the speed that the system has set.

## Tested

- It was tested **headless**, without a screen, with the recorded walk. This covers the pages, the gaps, saving, and recording behind Editor.
- A real receiver **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

**Next:** [Messages](07-messages.md) · **Back:** [The Design of the Apps](README.md)

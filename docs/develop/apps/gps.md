# GPS

## Design

![GPS recording a walk: the trail on the left, motion readings on the right](../../pictures/gps.png)

**Built: the first version.** The `gps` tile opens it. It powers the receiver and reads its
NMEA sentences from `/dev/serial0` at 115200 baud, the receiver's speed. `QUBIX_GPS` names
another serial port, or a file to play back a second at a time,
such as the recorded walk in `apps/gps/src/walk.nmea`. The three pages, the trail, the
statistics and the gap rules below are built and tested with that walk. GPS keeps recording
in the background: hold Esc, use another app, and come back with the
[app switcher](../system/app-switcher.md). A test runs exactly that through the system, with Editor in
front. On GPS's own screen, Esc while recording stops and saves it and shows the
notification; the next Esc quits. Not yet tried with the cap. The screen is built from the
kit's elements; the trail is the app's own drawing. A recording that stops, by Enter or Esc, is
saved as described below; a test saves the walk and reads the file back.

On a serial port, GPS only listens: it turns the port's echo off and writes nothing. A port
that `QUBIX_GPS` names keeps the speed the system has set. Only a sentence with a correct checksum counts, so one cut short
changes nothing. Satellites in view are the sum of every system, such as GPS and BeiDou. After
5 seconds without a sentence, GPS shows `NO DATA`, and what the receiver last said ends as
with a lost fix. A receiver that has said nothing since the start gets `The GPS says nothing.`
and what to check.

**Saving a track (decided Dec 20, 2026).** When recording stops, the track is saved as a
[GPX 1.1](https://www.topografix.com/GPX/1/1/) file in `~/tracks`, named by the local time
the recording started, such as `track-20261219-120000.gpx`. Map and fitness programs read
GPX. Each stretch with a fix is a `trkseg`, so a gap stays a gap, and each point has its
latitude, longitude, altitude and UTC time, from the receiver's date and time. A
notification says `Saved track-20261219-120000.gpx` or, in plain words, why it wasn't saved,
such as `Track not saved: ~/tracks is read-only`. A file that fails part way is removed. A
recording with no point isn't saved. A track keeps at most 4096 points: when they fill up, it
keeps every second one, and from then on every second new fix, the step doubling each time, so
a long track keeps its whole shape. The last fix is always kept, and the distance counts every
fix. A track ended by the system, rather than by Enter or Esc, is lost.

Open on **Motion**. Press Enter to start or stop recording. Use
`Z` and `C` to cycle through three pages of six readings on the right.
Only the readings and page title change. Keep the trail and distance on
the left. Above them, show the recording state, elapsed time, GPS fix and
satellites used out of those in view.

| Sketch · Motion | Sketch · Position | Sketch · Trip |
| --- | --- | --- |
| ![Current speed, altitude, course, average speed, peak speed and elevation gain](../../pictures/sketch-gps-track.png) | ![Latitude, longitude, altitude, course, HDOP and UTC time](../../pictures/sketch-gps-position.png) | ![Average and peak speed, elevation gain and loss, recorded points and gaps](../../pictures/sketch-gps-trip.png) |

Motion shows the direction of travel as a course in degrees. Position includes
[HDOP](https://help.fieldsystems.trimble.com/sps/help-status-position.htm),
which describes how satellite geometry affects horizontal precision. Lower
is better. Calculate trip statistics from the recorded points.

If the fix is lost, clear the live readings and count one gap. Resume the
trail at the next valid point. Exclude the gap from distance, average speed
and changes in elevation. Elapsed time keeps running.

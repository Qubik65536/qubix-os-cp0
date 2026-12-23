# GPS

GPS shows position, speed and satellites, and records tracks. [Source](../../../apps/gps) · [How to Use It](../../1-using-qubix-os/6-apps/11-gps.md)

![GPS records a walk, with the trail on the left and motion readings on the right.](../../pictures/gps.png)

## What It Does Now

- The trail and the distance stay on the left. **Z C** change only the six readings on the right.
- **Motion** has speed, altitude, course, average and peak speed, and elevation gain. **Position** has latitude,
  longitude, altitude, course, HDOP and the time in UTC. HDOP says how well the satellites are spread, and lower is better.
  **Trip** has the averages of the track, its points and its gaps.
- Satellites in view are the sum of all systems, such as GPS and BeiDou.
- After 5 seconds without a sentence from the receiver, the screen says `No Data`.
- A track is named by the local time at which it started, such as `track-20261219-120000.gpx`. If it can't be saved, a notification
  says why, such as `Not saved. ~/tracks is read-only.`. A recording without a point isn't saved.
- After a failed save `Unsaved` stands at the top. **Enter** tries again, **D** asks and discards, and **Esc** leaves. The next start tries
  to save the track again.

## Decisions

| Choice | Why |
| --- | --- |
| Tracks are GPX 1.1 files (Dec 20, 2026). | Map and fitness programs read [GPX](https://www.topografix.com/GPX/1/1/). |
| A lost fix is a gap: the trail stops, the live readings go away, and the gap counts neither for distance and average speed nor for elevation. The elapsed time goes on. | The statistics come only from points that were recorded. |
| A track has at most 4,096 points. When it is full, every second one goes, and from then on every second new one is kept. | A long track keeps its whole shape. The distance still counts every fix. |
| Esc while recording saves the track and stays. Only the next Esc quits. | You see the name of the file. |
| A track that can't be saved stays, and there is no new recording until it is saved or discarded. | A walk can't be done again, but a full card can be emptied. |
| Discarding has its own key and a question with Keep selected. Esc never discards. | Esc and Enter are pressed without looking. |
| A draft in the state folder has the track until it is saved, also every 5 minutes while it records. | Closing the app, a crash or a power cut must not cost a walk. More often would wear out the card, as a long track has half a megabyte. |
| Only the user can read tracks and drafts. | They show where someone lives and goes. |
| In the emulator GPS doesn't touch the hardware by itself. | The computer may have a serial port with something else on it. |
| GPS only listens. It turns the echo of the port off and writes nothing to the receiver. | An echo would send every sentence back to it. |
| Only a sentence with a right checksum counts. | One that was cut short changes nothing. |
| It keeps its last fix in a file for other apps. | Only one program can read the port. See [the user's place](18-satellites.md#the-users-place). |
| It goes on in the background. | You can use another app during a walk. |

## How It Works

[The README of the program](../../../apps/gps/README.md) explains the source files, the port, the NMEA sentences, the track file and the sample walk.

## Tested

- It was tested **headless**, without a screen, with the recorded walk. This covers the pages, the gaps, saving, a folder that
  can't be written, drafts, and recording behind Editor.
- A real receiver **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

**Next:** [Messages](07-messages.md) · **Back:** [The Design of the Apps](README.md)

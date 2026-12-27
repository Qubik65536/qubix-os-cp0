# GPS

GPS shows position, speed and satellites, and records tracks. [Source](../../../apps/gps) · [How to Use It](../../1-using-qubix-os/6-apps/11-gps.md)

![GPS records a walk, with the trail on the left and motion readings on the right.](../../pictures/gps.png)

## What It Does Now

- The trail and the distance stay on the left. **Z C** change only the six readings on the right.
- **Motion** has speed, altitude, course, average and peak speed, and elevation gain. **Position** has latitude,
  longitude, altitude, course, HDOP and the time in UTC. **Trip** has the averages of the track, its points and its gaps.
  **Receiver** has PDOP, HDOP and VDOP, the date in UTC, and how many sentences came and how many lines were damaged.
- PDOP, HDOP and VDOP say how well the satellites are spread, for the whole position, for the place on the map and for the altitude. Lower is better.
- The status line says `2D Fix` or `3D Fix`, or only `Fix` when the receiver doesn't say which.
- Satellites in view are the sum of all systems, such as GPS and BeiDou.
- After 5 seconds without a sentence from the receiver, the screen says `No Data`. After 5 seconds without a new position its values go away, also when
  other sentences still come.
- When no sentence ever came, the screen says what is missing and what to connect, or that what arrives can't be read, or that the system uses the port as its console. The name of the port stands below, smaller.
  There, and when the receiver can't be opened, **Enter** tries again.
- A track is named by the local time at which it started, such as `track-20261219-120000.gpx`. If it can't be saved, a notification
  says why, such as `Not saved. ~/tracks is read-only.`. A recording without a point isn't saved.
- After a failed save `Unsaved` stands at the top. **Enter** tries again, **D** asks and discards, and **Esc** leaves. The next start tries
  to save the track again.

## Decisions

| Choice | Why |
| --- | --- |
| Tracks are GPX 1.1 files (Dec 20, 2026). | Map and fitness programs read [GPX](https://www.topografix.com/GPX/1/1/). |
| A lost fix is a gap: the trail stops, the live readings go away, and the gap counts neither for distance and average speed nor for elevation. The elapsed time goes on. | The statistics come only from points that were recorded. |
| A position counts for 5 seconds. After that it's a lost fix, whatever else the receiver sends. | A receiver sends one each second, and a loose cable costs one or two. After five the device can be somewhere else, and an old position would look like the present one. |
| A track has at most 4,096 points. When it is full, every second one goes, and from then on every second new one is kept, down to one of 64. | A long track keeps its whole shape. The distance still counts every fix. One of 64 is about one a minute, and with a larger step the start of a new stretch could be missing. |
| Esc while recording saves the track and stays. Only the next Esc quits. | You see the name of the file. |
| A track that can't be saved stays, and there is no new recording until it is saved or discarded. | A walk can't be done again, but a full card can be emptied. |
| Discarding has its own key and a question with Keep selected. Esc never discards. | Esc and Enter are pressed without looking. |
| A draft in the state folder has the track until it is saved, also every 5 minutes while it records. | Closing the app, a crash or a power cut must not cost a walk. More often would wear out the card, as a long track has half a megabyte. |
| Each recording has its own draft, which no other one replaces. | After the clock went back, two recordings can start in the same second. |
| Only the user can read tracks and drafts. | They show where someone lives and goes. |
| In the emulator GPS doesn't touch the hardware by itself. | The computer may have a serial port with something else on it. |
| GPS only listens. It turns the echo of the port off and writes nothing to the receiver. | An echo would send every sentence back to it. |
| Only a sentence with a right checksum counts. | One that was cut short changes nothing. |
| A point needs the RMC and the GGA of the same moment, in either order. | Receivers differ in which of them comes first. With only one order, each point of the others would have the altitude of the next second. |
| Only RMC and GGA say whether there is a fix. GSA adds whether it has a height. | Each satellite system sends its own GSA, and one of them may have no satellite in use. The fix of the others goes on. |
| When the clock of the receiver goes back, or jumps by more than 10 minutes, the track starts a new stretch and no time is added. A midnight without a date is the next day. | A receiver puts its clock right after the first fix. That isn't a day more, and the moving time, the stretches and the times in the file have to agree. |
| The port gets back the settings that it had, also after a crash. A helper that waits for the end of the app does that. | Another program, or the login shell, may use the port afterwards with settings of its own. |
| The draft of a running GPS is locked, and nobody else saves it. | Two copies of GPS can run at once. The second one took the draft of the first for that of a crash. |
| Only an ordinary file with the name of a draft is one. Anything else is skipped, such as a named pipe or a link. | Opening a pipe waits for another program, and GPS would never show its first screen. |
| GPS locks the port. | Two programs on one port each get only some of the bytes. That would spoil a recording without a word. The official app locks it too. A port in `QUBIX_GPS` is locked in the same way, and a file isn't, as many can read it. |
| A console on the port is named only when no sentence comes. | GPS may work beside it, so it isn't refused. |
| Enter tries again when there is no receiver. | GPS stays open in the background, so you can turn on the power in Settings and come back. |
| It keeps its last fix in a file for other apps. | Only one program can read the port. See [the user's place](18-satellites.md#the-users-place). |
| It goes on in the background. | You can use another app during a walk. |

## How It Works

[The README of the program](../../../apps/gps/README.md) explains the source files, the port, the NMEA sentences, the track file and the sample walk.

## Tested

- It was tested **headless**, without a screen, with the recorded walk. This covers the pages, the gaps, saving, a folder that
  can't be written, drafts, and recording behind Editor.
- It ran in a Linux container with a simulated serial port that sent GGA first. This covered `--check`, the lock, data that can't be read, Enter after the
  power was missing, and a saved track.
- **On the device, on Dec 27, 2026:** The GPS of the LoRa Cap sent 73 sentences in 5 s, and none was damaged. The port and the power are as before after GPS was closed, and also after its program was killed.
- The cap was indoors and found no place. A walk with it **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

**Next:** [Messages](07-messages.md) · **Back:** [The Design of the Apps](README.md)

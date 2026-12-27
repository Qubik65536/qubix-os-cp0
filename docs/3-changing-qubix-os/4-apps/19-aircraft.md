# Aircraft

Aircraft shows the aircraft around you, from the messages that they send. [Source](../../../apps/aircraft) · [How to Use It](../../1-using-qubix-os/6-apps/13-aircraft.md)

| Radar | List | Details | Radar in the Orange Theme |
| --- | --- | --- | --- |
| ![Nine aircraft are around the place in the middle, and one is selected.](../../pictures/aircraft.png) | ![The list has the call sign, altitude, speed, distance and age of five aircraft.](../../pictures/aircraft-list.png) | ![The details show the altitude, speed, track, distance and direction of SAMPLE02.](../../pictures/aircraft-details.png) | ![The same radar is shown in the orange theme.](../../pictures/aircraft-orange.png) |

**It has not been tried with a real receiver.**

## What It Does Now

- It shows what aircraft send as **ADS-B** on 1090 MHz: address, call sign, altitude, place and speed.
- It has room for 128 aircraft with their trails.
- The emulator shows invented aircraft, and never starts a real receiver by itself.
- When something is wrong, the screen says what and what to do: the package isn't installed, there is no receiver, no permission, another program has it, or it was
  unplugged. Without a receiver it names [the stick to use](20-radio.md#decisions), the antenna, the port and the side switch. The app tries again every 5 seconds, so plugging the receiver in is enough.
- When Radio had the receiver, Aircraft says `Radio lets go of the receiver.` and starts about a second later.

## Decisions

These are all from Dec 22, 2026.

| Choice | Why |
| --- | --- |
| `rtl_adsb` from Debian's package `rtl-sdr` runs the receiver. | It is the smallest that Debian 13 has for arm64, under 1 MB. `readsb` is there too, but is a whole decoder with a server. Other software for the same receiver can share the package. |
| It has no network source. | It shows what this antenna hears, and works anywhere. |
| Only messages with a right checksum count, and none is repaired. | A repaired message can be a wrong one, and would draw an aircraft that isn't there. Each sends several times a second anyway. |
| The altitude is the one of the barometer. | All aircraft share it. Published sources disagree about the unit of the rarer altitude by GPS, so messages with that one give a place without altitude. |
| Distances are in km, altitude in metres and speed in km/h. The details also have feet and knots. | One unit fits a row. Aviation's units are a key press away. |
| R changes the range in five steps from 25 to 400 km, and starts at 100. | Five steps cover a window and a hill. F and X stay for choosing, as in every list. |
| The selection stays with the aircraft, not with the row. | The list sorts itself by distance while you read it. |
| An aircraft goes after 60 seconds without a message. Its age shows from the first second. | A gap behind a house is normal. A minute at 900 km/h is 15 km. |
| A position has an age of its own. After 15 seconds it is drawn pale and without the line ahead, the texts say `Was` or `~`, and after 60 it goes. | Other messages of the aircraft can go on without it, and an old position then looked like a new one. |
| One in the air without a direction is a circle, and one on the ground a dot. | Both were dots, so one in the air looked as if it had landed. |
| The guide says that it is for watching and not for navigation. | It hears only some aircraft, and none of what it shows is checked. |
| Without a place the list works, and the radar asks for one. | Call signs and altitudes need no middle. |
| Behind another app it stops the receiver, and starts it again in front. | It needs power and much of the processor, and another app may want it. |

## How It Works

The [README of the app](../../../apps/aircraft/README.md) says how it works: the messages, the checksum, the positions and the receiver.

## Tested

- It was tested **headless**, without a screen, with published example messages. An independent decoder reads the sample flights the same way.
- **In a container** with Debian 13 for arm64, the real `rtl_adsb` without a receiver gives `There is no USB receiver.` A stand-in that sends 500 messages a second works, also when it
  is unplugged and comes back. The app then took 1.8 MB of memory and under 1 % of a Mac's processor.
- **On the device** it says that `rtl-sdr` is missing, and how to install it.
- A real receiver **hasn't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Sending anything, other people's data, and a history of flights aren't planned.

**Next:** [Radio](20-radio.md) · **Back:** [The Design of the Apps](README.md)

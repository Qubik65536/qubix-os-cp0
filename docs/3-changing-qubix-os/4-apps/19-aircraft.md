# Aircraft

Shows the aircraft around you, from the messages that they send. [Source](../../../apps/aircraft) · [how to use it](../../1-using-qubix-os/6-apps/13-aircraft.md)

| Radar | List | Details | Radar in the Orange Theme |
| --- | --- | --- | --- |
| ![Nine aircraft around the place in the middle, one selected](../../pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](../../pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](../../pictures/aircraft-details.png) | ![The same radar in the orange theme](../../pictures/aircraft-orange.png) |

**It has not been tried with a real receiver.**

## What It Does Now

- It shows what aircraft send as **ADS-B** on 1090 MHz: address, call sign, altitude, place and speed.
- It has room for 128 aircraft with their trails.
- When something is wrong, the screen says what and what to do: the package isn't installed, there is no receiver, no permission, another program has it, or it was
  unplugged. The app tries again every 5 seconds, so plugging the receiver in is enough.
- When Radio had the receiver, Aircraft says `radio lets go of the receiver.` and starts about a second later.

## Decisions

All from Dec 22, 2026.

| Choice | Why |
| --- | --- |
| `rtl_adsb` from Debian's package `rtl-sdr` runs the receiver. | It is the smallest that Debian 13 has for arm64, under 1 MB. `readsb` is there too, but is a whole decoder with a server. Other software for the same receiver can share the package. |
| It has no network source. | It shows what this antenna hears, and works anywhere. |
| Only messages with a right checksum count, and none is repaired. | A repaired message can be a wrong one, and would draw an aircraft that isn't there. Each sends several times a second anyway. |
| Altitude is the one of the barometer. | All aircraft share it. Published sources disagree about the unit of the rarer altitude by GPS, so messages with that one give a place without altitude. |
| Distances are in km, altitude in metres and speed in km/h. The details also have feet and knots. | One unit fits a row. Aviation's units are a key press away. |
| R changes the range in five steps, 25 to 400 km, with 100 at the start. | Five steps cover a window and a hill. F and X stay for choosing, as in every list. |
| The selection stays with the aircraft, not with the row. | The list sorts itself by distance while you read it. |
| An aircraft goes after 60 seconds without a message. Its age shows from the first second. | A gap behind a house is normal. A minute at 900 km/h is 15 km. |
| Without a place the list works, and the radar asks for one. | Call signs and altitudes need no middle. |
| Behind another app it stops the receiver, and starts it again in front. | It needs power and much of the processor, and another app may want it. |

## How It Works

`rtl_adsb` turns the signal into lines such as `*8D4840D6202CC371C32CE0576098;`, some hundred a second where many fly. The app decodes them itself:

| File | What It Does |
| --- | --- |
| [mode_s.zig](../../../apps/aircraft/src/mode_s.zig) | Checks the checksum and reads one message: call sign, altitude, place, speed. |
| [cpr.zig](../../../apps/aircraft/src/cpr.zig) | Turns the short places of the messages, **CPR**, into latitude and longitude. |
| [traffic.zig](../../../apps/aircraft/src/traffic.zig) | Keeps the aircraft with their trails. |
| [screen.zig](../../../apps/aircraft/src/screen.zig) | The radar, the list and the details. |
| [samples.zig](../../../apps/aircraft/src/samples.zig) | Flies nine invented aircraft and writes their messages, so that samples pass the whole decoder. |
| [kit/rtl_sdr.zig](../../../kit/rtl_sdr.zig) | Runs the receiver, together with [Radio](20-radio.md). |

A CPR place says only where in a zone an aircraft is. Two messages of the two kinds together give the zone. Later one is enough, near the last place. On the ground the zones
are smaller, and [your place](18-satellites.md#the-users-place) chooses between them. A place that would need more than any aircraft's speed is dropped.

## Tested

- **Headless**, without a screen, with published example messages. An independent decoder reads the sample flights the same way.
- **In a container** with Debian 13 for arm64: the real `rtl_adsb` without a receiver gives `No USB receiver.` A stand-in that sends 500 messages a second works, also when it
  is unplugged and comes back. The app then took 1.8 MB of memory and under 1 % of a Mac's processor.
- **On the device** it says that `rtl-sdr` is missing, and how to install it.
- **Not tried:** a real receiver. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Not planned: sending anything, other people's data, and a history of flights.

**Next:** [Radio](20-radio.md) · **Back:** [The Design of the Apps](README.md)

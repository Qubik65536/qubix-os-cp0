# Aircraft

## Design

| Radar | List | Details |
| --- | --- | --- |
| ![Nine aircraft around the place in the middle, one selected](../../pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](../../pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](../../pictures/aircraft-details.png) |

| Orange, the radar | Orange, a sky of Satellites |
| --- | --- |
| ![The same radar in the orange theme](../../pictures/aircraft-orange.png) | ![The same pass in the orange theme](../../pictures/satellites-sky-orange.png) |

**Built on Dec 22, 2026; tested headless, not yet with a real receiver.** On the device it says that `rtl-sdr` is
missing, and how to install it. The `aircraft` tile
opens it. It shows aircraft that send **ADS-B**: their address, call sign, altitude, place and speed on 1090
MHz, for everyone to hear. The decoder is Qubix's own, tested with published example messages. An independent
decoder reads the sample flights the same way. In a container with Debian 13 for arm64, the real `rtl_adsb` without a
receiver leads to `No USB receiver.`, and a stand-in that sends 500 messages a second works, also when it
is unplugged and comes back.

| Choice | Why |
| --- | --- |
| `rtl_adsb` from Debian's package `rtl-sdr` runs the receiver | It is the smallest that Debian 13 has for arm64, under 1 MB. `readsb` is there too, but is a whole decoder with a server. Other software for the same receiver can share the package |
| It has no network source | It shows what this antenna hears, and works anywhere |
| Only messages with a right checksum count, and none is repaired | A repaired message can be a wrong one, and would draw an aircraft that isn't there. Each sends several times a second anyway |
| Altitude is the one of the barometer | It is what all aircraft share. Published sources disagree about the unit of the rarer altitude by GPS, so messages with that one give a place without altitude |
| Rings and distances in km, metres and km/h; details also in feet and knots | One unit fits a row. Aviation's units are a key press away |
| R changes the range from 25 to 400 km, 100 at the start | Five steps cover a window and a hill. F/X stay for choosing, as in every list |
| The selection stays with the aircraft, not with the row | The list sorts itself by distance while it is read |
| An aircraft goes after 60 seconds without a message; its age shows from the first second | A gap behind a house is normal. A minute at 900 km/h is 15 km |
| Without a place the list works, and the radar asks for one | Call signs and altitudes need no middle |
| Behind another app it stops the receiver | It needs power and much of the processor, and another app may want it. It starts again with the app in front |

When something is wrong the screen says what and what to do: the package isn't installed, no receiver, no permission,
another program uses it, or it was unplugged. The app tries again every 5 seconds, so plugging it in is enough. The
part that does this, `kit.rtl_sdr`, is shared with [Radio](radio.md#design). When Radio had the receiver, Aircraft says
`radio lets go of the receiver.` and starts about a second later.

*Not planned:* sending anything, other people's data, and a history of flights.

## How it works

`rtl_adsb` turns the signal into lines such as `*8D4840D6202CC371C32CE0576098;`, some hundred a second
where many fly, and [Aircraft](../../../apps/aircraft) does the rest:

| File | What it does |
| --- | --- |
| [mode_s.zig](../../../apps/aircraft/src/mode_s.zig) | checks the CRC and reads one message: call sign, altitude, place, speed |
| [cpr.zig](../../../apps/aircraft/src/cpr.zig) | turns the short places of the messages, **CPR**, into latitude and longitude |
| [traffic.zig](../../../apps/aircraft/src/traffic.zig) | keeps up to 128 aircraft with their trails |
| [samples.zig](../../../apps/aircraft/src/samples.zig) | flies nine invented aircraft and writes their messages, so that samples pass the whole decoder |

A CPR place says only where in a zone an aircraft is. Two messages of the two kinds together give the zone (*global*),
and later one is enough, near the last place (*local*). On the ground the zones are smaller, and the user's place
chooses between them. A place that would need more than any aircraft's speed is dropped.
With 500 messages a second the app takes 1.8 MB of memory and under 1 % of a Mac's processor.

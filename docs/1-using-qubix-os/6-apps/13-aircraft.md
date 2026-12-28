# Aircraft

| Radar | List | One Aircraft |
| --- | --- | --- |
| ![The radar shows aircraft around the place in the middle, and one is selected.](../../pictures/aircraft.png) | ![The list has the call sign, altitude, speed, distance and age of five aircraft.](../../pictures/aircraft-list.png) | ![The page shows the altitude, speed, track, distance and direction of SAMPLE02.](../../pictures/aircraft-details.png) |

Aircraft shows the planes around you, with their height, speed and direction. Most planes send this by radio about twice a
second, which is called [ADS-B](../../glossary.md#radio-and-sound). The app only receives, and uses no network. The flights in
the pictures are invented.

> [!IMPORTANT]
> **It is for watching, not for navigation.** Positions can be missing, late or wrong, and not every aircraft sends one. Never fly, or
> decide anything about safety, by it.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Change between the radar and the list. |
| **F X** · **Enter** | Choose an aircraft, or see all about it. |
| **R** | Change the range of the radar: 25, 50, 100, 200 or 400 km. |
| **P** | Set your place. |
| **Esc** | Go back. |

## How To

### Start

You need a USB stick that receives radio, and an antenna for 1090 MHz. The **RTL-SDR Blog V3** `with Dipole Antenna Kit` has both: take its two **short** rods, push them together, and put one up and one down. The long ones are for FM in Radio.
[Radio](14-radio.md#set-up-the-receiver) also has a budget choice and a newer one, and says [which antenna they need](14-radio.md#which-antenna-for-which-app).

1. [Set up the receiver](14-radio.md#set-up-the-receiver). It is the same stick as for Radio, in the left USB-A port and with the side switch on **Host**. Nobody has tried it on this device yet.
   If it drops out, see [its power](14-radio.md#set-up-the-receiver).
2. Open Aircraft. After some seconds the list fills.
3. Press **P** and [set your place](12-satellites.md#set-your-place). The radar needs it for its middle.

### Read the Radar

You are in the middle, and north is at the top.

| The Mark | What It Means |
| --- | --- |
| An Arrow | It points where the aircraft flies. The trail behind it is where it was, and the line ahead is where it will be in a minute. |
| A Pale Arrow Without a Line | Its position is more than 15 seconds old. It isn't there any more. |
| A Circle | It flies, but didn't say in which direction. |
| A Dot | It is on the ground. |
| A Mark on the Rim | It is farther away than the range. |

**Old positions:** An aircraft can go on sending its height or name while its position doesn't arrive. Then the radar says `Was 48 km NE`,
and the list has a `~` before the distance. After a minute the position goes, and the aircraft is only in the list. One that is silent for a minute goes
from the list, too.

### Find It in the Sky

Choose an aircraft and press **Enter**. **Look** says how high above the horizon and in which direction it is. When it says `Old Place`, wait
for the next position.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| You see `It listens on 1090 MHz.` and nothing more. | Nothing has arrived yet. Put the antenna at a window or outside. |
| `Where are you?` | Set your place. The list works without it. |
| An aircraft is only in the list. | It doesn't send its position, or none has arrived for a minute. |
| `Another app has the receiver.` | Only one app can use it: the one that you opened last. Close Radio. |
| You see another message about the receiver. | See [Radio](14-radio.md#if-it-doesnt-work). |

`/usr/lib/qubix/qubix-aircraft --check` in Terminal listens for ten seconds and says what it finds.

## Good to Know

- **How far it hears** depends on the antenna. At a window it may be 50 km, and on a hill 300 km.
- **Rules:** Receiving these messages is allowed in many countries, but not in all, and some limit what you may pass on. Look up those of
  the country where you are.
- **It stops listening** while another app is in front, so that other programs can use the receiver.

## Not Yet

It hasn't been tried with a real receiver.

**Next:** [Radio](14-radio.md) · **Back:** [The Apps](README.md)

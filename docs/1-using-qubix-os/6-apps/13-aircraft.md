# Aircraft

| Radar | List | One Aircraft |
| --- | --- | --- |
| ![Aircraft around the place in the middle, one selected](../../pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](../../pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](../../pictures/aircraft-details.png) |

Aircraft shows the planes around you, with their height, speed and direction. Most planes send this by radio about twice a
second, which is called [ADS-B](../../glossary.md#radio-and-sound). The app only receives, and uses no network. The flights in
the pictures are invented.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Radar or list. |
| **F X** · **Enter** | Choose an aircraft · all about it. |
| **R** | The range of the radar: 25, 50, 100, 200 or 400 km. |
| **P** | Your Place |
| **Esc** | Go Back |

## How To

### Start

You need a USB receiver with a chip called **RTL2832U**, and an antenna for 1090 MHz.

1. [Set up the receiver](14-radio.md#set-up-the-receiver). It is the same one as for Radio.
2. Open Aircraft. After some seconds the list fills.
3. Press **P** and [set your place](12-satellites.md#set-your-place). The radar needs it for its middle.

### Read the Radar

You are in the middle, and north is at the top. Each arrow points where the aircraft flies, with its trail behind it. A dot is
one on the ground. A mark on the rim is one that is farther away than the range.

An aircraft gets paler when nothing arrives from it, and goes away after a minute.

### Find It in the Sky

Choose an aircraft and press **Enter**. **Look** says how high above the horizon and in which direction it is.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Listening on 1090 MHz.` and nothing more. | Nothing has arrived yet. Put the antenna at a window or outside. |
| `Where are you?` | Set your place. The list works without it. |
| An aircraft is only in the list. | It doesn't send its position. |
| `Radio has the receiver.` | Only one app can use it: the one that you opened last. Close Radio. |
| Another message about the receiver. | See [Radio](14-radio.md#if-it-doesnt-work) |

`/usr/lib/qubix/qubix-aircraft --check` in Terminal listens for ten seconds and says what it finds.

## Good to Know

- **How far it hears** depends on the antenna. At a window it may be 50 km, and on a hill 300 km.
- **It stops listening** while another app is in front, so that other programs can use the receiver.

## Not Yet

It hasn't been tried with a real receiver.

**Next:** [Radio](14-radio.md) · **Back:** [The Apps](README.md)

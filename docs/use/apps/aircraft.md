# Aircraft

| Radar | List | One aircraft |
| --- | --- | --- |
| ![Aircraft around the place in the middle, one selected](../../pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](../../pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](../../pictures/aircraft-details.png) |

Aircraft shows the planes around you, with their height, speed and direction. Most planes send this by radio about twice a
second, which is called [ADS-B](../../words.md#radio-and-sound). The app only receives, and uses no network. The flights in
the pictures are invented.

## Keys

| Key | What it does |
| --- | --- |
| **Z C** | radar or list |
| **F X** · **Enter** | choose an aircraft · all about it |
| **R** | the range of the radar: 25, 50, 100, 200 or 400 km |
| **P** | your place |
| **Esc** | go back |

## How to

### Start

You need a USB receiver with a chip called **RTL2832U**, and an antenna for 1090 MHz.

1. [Set up the receiver](radio.md#set-up-the-receiver). It is the same one as for Radio.
2. Open Aircraft. After some seconds the list fills.
3. Press **P** and [set your place](satellites.md#set-your-place). The radar needs it for its middle.

### Read the radar

You are in the middle, and north is at the top. Each arrow points where the aircraft flies, with its trail behind it. A dot is
one on the ground. A mark on the rim is one that is farther away than the range.

An aircraft gets paler when nothing arrives from it, and goes away after a minute.

### Find it in the sky

Choose an aircraft and press **Enter**. **Look** says how high above the horizon and in which direction it is.

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `Listening on 1090 MHz.` and nothing more | Nothing has arrived yet. Put the antenna at a window or outside |
| `Where are you?` | Set your place. The list works without it |
| An aircraft is only in the list | It doesn't send its position |
| `Radio has the receiver.` | Only one app can use it: the one that you opened last. Close Radio |
| Another message about the receiver | See [Radio](radio.md#if-it-doesnt-work) |

`/usr/lib/qubix/qubix-aircraft --check` in Terminal listens for ten seconds and says what it finds.

## Good to know

- **How far it hears** depends on the antenna. At a window it may be 50 km, and on a hill 300 km.
- **It stops listening** while another app is in front, so that other programs can use the receiver.

## Not yet

It hasn't been tried with a real receiver.

Next: [Radio](radio.md) · Back to [The apps](README.md)

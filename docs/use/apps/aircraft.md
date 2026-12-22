# Aircraft

| Radar | List | One aircraft |
| --- | --- | --- |
| ![Nine aircraft around the place in the middle, one selected](../../pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](../../pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](../../pictures/aircraft-details.png) |

Shows the aircraft around you. Most aircraft send their position by radio about twice a second, on 1090
MHz; this is called **ADS-B**. The app only receives, and uses no network. The flights in the pictures are invented.

| Keys | |
| --- | --- |
| Z C | radar or list |
| F X · Enter | choose an aircraft · all about it |
| R | the range of the radar, 25 to 400 km |
| P | your place, the same as in Satellites |

**What you need:** a USB receiver with an **RTL2832U** chip and an antenna for 1090 MHz.

1. In Terminal: `sudo apt install rtl-sdr`. It takes under 1 MB.
2. Set the side switch to **Host**, and plug the receiver into the USB-A port.
3. Open Aircraft. Press **P** once and set your place, so that the radar has a middle.

On the radar you are in the middle, north is at the top, and each arrow points where the aircraft flies, with
its trail behind it. A dot is one on the ground. The list works without a place too, but then shows no distance.
An aircraft goes away a minute after its last message.

- **What you hear** depends on the antenna. At a window it may be 50 km, and on a hill 300 km. Some
  aircraft don't send a position, and stand only in the list.
- When something is missing the screen says what to do. `/usr/lib/qubix/qubix-aircraft --check`
  in Terminal listens for ten seconds and says what it finds.
- While another app is in front, Aircraft stops the receiver, so that other programs can use it.
- **It hasn't been tried with a real receiver.**

# Satellites

| Next passes | The sky |
| --- | --- |
| ![Four passes to see by eye, with time, directions and highest elevation](../../pictures/satellites.png) | ![A pass from the north-west to the south, now 25 degrees high](../../pictures/satellites-sky.png) |

Says when satellites come over you in the next 24 hours, and where to look. The satellites in the
pictures are invented.

| Keys | |
| --- | --- |
| Z C | change the list: **By eye**, **Radio** or **All** |
| F X · Enter | choose a pass · open its sky |
| P | your place |
| U | the data: how old it is, and fetch it |
| in the sky: Z C · F X | the pass before or after · another frequency |

**The first time**

1. Press **P**. Choose **GPS** to use the last position that the [GPS](gps.md) app had, or **By hand**
   and type it, such as `51.4779 -0.0015`: north and east are positive. Your place stays on the device.
2. Press **U**, then **Enter**. Satellites asks celestrak.org for three lists: the brightest satellites,
   amateur radio and weather. This needs a network, and the program `curl`: `sudo apt install curl` adds it if it is
   missing. After that the app works without a network.
3. Esc goes back. The passes are there after some seconds.

**By eye** lists only what you can really see without binoculars: the satellite is in sunlight, your
sky is dark, and it climbs to at least 30 degrees. The two space stations are bright enough to be listed
lower too. Clouds and street lights are up to you. The eye on the right marks such a pass in all lists.

**The sky** shows the pass as a line across a round map. North is at the top and east on the right; the
middle is straight above you. The bright part of the line is where you can see the satellite. During the pass a dot
shows where it is now, and **Now** says how high and in which direction to look.

**Radio** lists satellites with a known frequency. A satellite that comes closer sounds
higher, and one that leaves sounds lower: the **Doppler shift**. **Tune** is the frequency
to set on your receiver now.

- **How old the data is** stands at the top right of the list. Orbits change, so times drift by seconds in days and by
  minutes in weeks. From 7 days on it says `Old data`. Fetch it again then.
- **Fetching** is possible every 2 hours, which CelesTrak asks for. When it refuses, the app waits 2 hours
  too. The request says nothing about you or your place.
- **Your own satellites:** put elements in `own.txt`, as CSV or as two-line elements, and frequencies in
  `radios.txt` with lines such as `25544 145.800 voice`. Both go into `~/.local/share/qubix/satellites`.
- **The clock must be right.** `Clock is behind` means that it is earlier than the data.

# Radio

| FM broadcast | Narrow FM | Stations |
| --- | --- | --- |
| ![98.500 MHz over a spectrum and a waterfall](../../pictures/radio.png) | ![145.500 MHz with the line of the squelch](../../pictures/radio-narrow.png) | ![Three saved stations, then the bands](../../pictures/radio-stations.png) |

Plays radio stations, and shows what is on the air beside them. It uses the same USB receiver as
[Aircraft](aircraft.md), and only receives. The stations in the pictures are invented.

| Keys | |
| --- | --- |
| Z C | tune down or up; hold to go on |
| B N | seek the station before or after |
| 0 to 9 | type a frequency, such as `98.5`, then Enter |
| Space | stop or play |
| Enter | your stations and the bands |
| F X | squelch: silence below this strength; 0 is off |
| M · S | FM, NFM or AM · the size of a step |
| W | see more or less of the band |

**What you need:** a USB receiver with an **RTL2832U** chip and an antenna.

1. In Terminal: `sudo apt install rtl-sdr`. It takes under 1 MB.
2. Set the side switch to **Host**, and plug the receiver into the USB-A port.
3. Open Radio. It starts at 98.5 MHz the first time, and later at the station you had last. Press **N** to find a
   station.

**FM** is for broadcast. **NFM**, narrow FM, is for handheld radios, and **AM** for aircraft. A frequency that you
type in one of the four bands sets this for you.

- **Save a station:** tune to it, press Enter, then N, and type a name. In the list, R renames and D deletes.
  There is room for 64.
- **Frequencies** go from 24 to 1766 MHz.
- **It plays on** while you use other apps. Hold Esc to leave it open. Esc on its first screen quits it.
- **Radio and Aircraft** can't use the receiver at the same time. The app that you opened last has it. Radio goes on
  by itself when you leave Aircraft.
- **File:** `~/.config/qubix/radio.conf` has your stations, one in each line, such as `station 98.500 fm Example`.
  Close Radio before you edit it. The number after `correction` is for a receiver whose stations all stand beside
  their frequency, in millionths (ppm).
- **What you may listen to** differs by country, and so does what you may tell others about it. Look up the rules
  where you are.
- When something is missing the screen says what to do. `/usr/lib/qubix/qubix-radio --check` in Terminal listens for
  five seconds and says what it finds.
- **Not yet:** stereo, station names sent by the station, single sideband, a gain set by hand, and recording. **It
  hasn't been tried with a real receiver.**

# Radio

| FM Broadcast | Narrow FM | Stations |
| --- | --- | --- |
| ![Radio shows 98.500 MHz over a picture of the signals around it.](../../pictures/radio.png) | ![Radio shows 145.500 MHz, with the dashed line of the squelch.](../../pictures/radio-narrow.png) | ![The list has three saved stations, then the bands.](../../pictures/radio-stations.png) |

Radio plays radio stations, and shows the signals beside them. It needs a USB receiver, and it only receives. The stations in
the pictures are invented.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Tune down or up. Hold to go on. |
| **B N** | Look for the station before or after. |
| **0** to **9** | Type a frequency, then **Enter**. |
| **Space** | Stop or play. |
| **Enter** | Open your stations. |
| **F X** | Raise or lower the [squelch](../../glossary.md#radio-and-sound). Radio is silent while the signal is weaker than this. 0 is off. |
| **M** | Change the kind of signal: FM, NFM or AM. |
| **S** | Change the size of a step. |
| **W** | Show more or less of the band. |
| **Esc** | Leave Radio. |

| Key in Your Stations | What It Does |
| --- | --- |
| **F X** · **Enter** | Choose a station, or tune to it. |
| **N** · **R** · **D** | Save the station you hear, rename a station, or delete it. |
| **Esc** | Go back. |

## How To

### Set Up the Receiver

You need a USB stick that receives radio, and an antenna for the band that you want to hear. [Aircraft](13-aircraft.md) uses the same stick. **If you aren't sure, take the RTL-SDR Blog V3 with its antennas.**
All three have the chip RTL2832U and a USB-A plug, and none can send. Search for these names on Amazon, in the United States or in Canada:

| Choice | Stick | What You Get | Antenna | Its Power |
| --- | --- | --- | --- | --- |
| **Budget** | Nooelec NESDR Mini 2 | It is enough for FM stations and Aircraft. Its frequency drifts as it gets warm, so narrow signals such as amateur radio need a small correction now and then. | One comes with it. It is for FM, and has a small MCX plug. Other antennas need an adapter. | The maker gives no number for this one. |
| **Balanced** | RTL-SDR Blog V3 | Its frequency stays right within about 1 part in a million, and its metal case keeps it cooler. It has the usual SMA plug for antennas. | Take the one `with Dipole Antenna Kit`: The two long antennas are for FM, and the two short ones for Aircraft. | It typically takes 270 to 280 mA. |
| **Newer** | Nooelec NESDR SMArt v5 | It is twice as exact, 0.5 parts in a million, and slimmer. The maker promises less noise than the V3 has. Nobody has compared them on this device. | Take the `Bundle`: The telescopic antenna is for FM. | It takes 270 to 330 mA. |

For FM stations and Aircraft the antenna and its place matter more than the stick. Prices change, and the V3 can cost as little as the Mini 2, so compare them with the antenna. The V3 and the v5 are also sold alone, without one.

1. Connect the device to the internet. Type this in [Terminal](21-terminal.md), and your password when it asks. It takes less
   than 1 MB.

   ```sh
   sudo apt install rtl-sdr
   ```

2. Set the side switch to **Host**.
3. Screw the antenna to the stick, and plug the stick into the left USB-A port.

| About the Stick | What to Know |
| --- | --- |
| **Its Power** | The numbers above are from the makers. M5Stack doesn't say how much the port can give, and nobody has tried a stick on this device yet. If it drops out, put a USB hub with its own power supply between them. |
| **Another Stick** | Others with the chip RTL2832U should work too, also the RTL-SDR Blog V4. The software knows the V4 from version 2.0.2 on, which is the one that you install here. **Don't buy the RTL-SDR Blog V4L:** It needs newer software, and receives nothing without it. |
| **One with USB-C** | The RTL-SDR Blog V3 is also sold with a USB-C socket, marked `USB-C` in its name. It comes without a cable. Use a data cable from USB-A to USB-C for the left USB-A port, or one from USB-C to USB-C for the left USB-C port, which is on the same USB hub inside the device. Nobody has tried either. A cable that only charges doesn't do. |

### Find a Station

1. Open Radio. The first time it starts at 98.5 MHz, and later at the station you had last.
2. Press **N**. It stops at the next strong station. Any key stops it earlier.

If you know the frequency, type it, such as `98.5`, and press **Enter**. A number over 1766 is in kHz, such as `145500`. The line below says
which frequency it is, such as `This is 145.500 MHz.`

### Save a Station

1. Tune to it and press **Enter**. Your stations open.
2. Press **N**, type a name and press **Enter**.

### Listen to Something Other Than Broadcast

> [!IMPORTANT]
> **First look up the rules of the country where you are.** They say what you may listen to, and what you may record, use or pass
> on. In some countries listening to aircraft, police or other people's calls is forbidden. Broadcast stations are meant for everyone.

1. Press **Enter** and choose one of the bands below your stations, such as **2 m Amateur**.
2. Tune with **Z** and **C**, or type a frequency.
3. Raise the squelch with **F** until the noise stops. You then hear only signals.

**Airband** opens at 118 MHz, its lower end. `Emergency Channel` appears at 121.5 MHz. Aircraft in danger call there, so the band
doesn't open on it.

**FM** is for broadcast, **NFM** (narrow FM) for handheld radios, and **AM** for aircraft. In these bands Radio sets it by
itself.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `rtl-sdr isn't installed.` | Install it, as in step 1 above. |
| `There is no USB receiver.` | Plug it into the left USB-A port, and set the side switch to **Host**. It starts by itself. |
| `The receiver may not be used.` | Type `sudo usermod -aG plugdev $USER` in Terminal, and restart the device. |
| `The receiver is in use.` | Close the other program, or unplug the receiver and plug it in again. |
| `Aircraft has the receiver.` | Only one app can use it: the one that you opened last. Close Aircraft. |
| `The receiver is gone.` | See whether it is still plugged in. It starts again by itself. If this comes back, use a USB hub with its own power supply. |
| `The receiver doesn't start.` | Type `rtl_test` in Terminal. It says more. |
| `There is no strong station here.` | Use a better antenna, or go to a window. |
| `It has to be from 24 to 1766 MHz.` | The receiver can't tune to this frequency. |
| You see `Line`, a number and `of radio.conf has a mistake.` | Correct that line in [Editor](02-editor.md). Radio changes nothing in the file until then, and reads it when you come back. |
| `radio.conf can't be read.` | Your stations are still in the file, and Radio changes nothing in it. Repair it, such as its permissions, and go back to Radio. |
| `radio.conf was read again.` | The file was changed, such as in Editor. You now have the stations that are in it. |
| `radio.conf was changed elsewhere.` and the name of another file | The file was changed while you saved, renamed or deleted a station in Radio. Both are kept: your list is in the other file. Copy what you need into `radio.conf` with [Editor](02-editor.md). |

`/usr/lib/qubix/qubix-radio --check` in Terminal listens for five seconds and says what it finds.

## Good to Know

- **It plays on** while you use other apps: hold Esc to go Home. After you leave Aircraft it goes on by itself.
- **The rules differ by country.** See [Listen to Something Other Than Broadcast](#listen-to-something-other-than-broadcast).
- **Limits:** Radio keeps 64 stations, and tunes from 24 to 1766 MHz.
- **File:** `~/.config/qubix/radio.conf` has one station in each line, such as `station 98.500 fm Example`. You can
  edit it while Radio is open. If all stations stand a little beside their frequency, change the number after `correction`, and stop and start Radio with **Space**. It counts in
  millionths (ppm).

## Not Yet

- Radio has no stereo, no names sent by the stations, no single sideband, no gain set by hand, and no recording.
- It hasn't been tried with a real receiver.

**Next:** [Messages](15-messages.md) · **Back:** [The Apps](README.md)

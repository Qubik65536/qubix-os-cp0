# Radio

Radio plays FM, narrow FM and AM from a USB receiver, and shows the band around the station. [Source](../../../apps/radio) · [How to Use It](../../1-using-qubix-os/6-apps/14-radio.md)

| FM Broadcast | Narrow FM, the Narrow View | Stations | FM in the Orange Theme |
| --- | --- | --- | --- |
| ![98.500 MHz stands over a spectrum and a waterfall with three stations.](../../pictures/radio.png) | ![145.500 MHz is shown with the line of the squelch, and a second, weaker station.](../../pictures/radio-narrow.png) | ![Three saved stations come first, then the bands.](../../pictures/radio-stations.png) | ![The same FM station is shown in the orange theme.](../../pictures/radio-orange.png) |

**It hasn't been tried with a real receiver.** The stations in the pictures are invented.

## What It Does Now

- It is a **software-defined radio**: the receiver sends raw samples of a piece of the band, and Qubix OS makes the sound and the picture from them. It never sends.
- The **waterfall** shows the last seconds, the newest at the top, brighter where it is stronger.
- The emulator plays an invented band, and never starts a real receiver by itself.
- When something is missing it shows the same messages as [Aircraft](19-aircraft.md), and tries again every 5 seconds.
- [Hardware](../5-hardware.md) says how much current the stick draws, and how Linux and `librtlsdr` deal with it.

## Decisions

These are all from Dec 22, 2026.

| Choice | Why |
| --- | --- |
| `rtl_tcp` from Debian's package `rtl-sdr` runs the receiver. | It is in the package that Aircraft needs. `rtl_fm` gives only sound, so no spectrum. `rtl_sdr` gives raw samples, but has to start again for every new frequency. `rtl_tcp` tunes while it runs, over a connection inside the device. |
| Qubix demodulates, from the same samples as the picture. | One stream feeds both. It takes an estimated 25 to 40 % of one of the four cores. |
| The receiver is tuned 240 kHz below the station. | Such receivers show a false signal at their own middle. This keeps it out of the sound. |
| The sound is in mono. | The device has one speaker. Stereo needs a stronger signal and more work. |
| The station is always in the middle, and the waterfall moves with it. | The eye stays in one place, and earlier signals stay at their frequency. |
| The colours of the waterfall are mixed from the theme. | It fits both themes, and every later one. |
| W switches between 720 and 160 kHz. | The wide view shows neighbours of FM broadcast, the narrow one those of narrow FM. |
| Z and C tune by a step, and go on while you hold them. S changes the step. | Left and right are how a dial moves. Each mode keeps its own step: 100 kHz for FM, 12.5 for narrow FM and 25 for AM. |
| F and X change the squelch by 3 dB, and up is stricter. | It is the gate that Scope has on these keys. The dashed line in the spectrum shows it. 0 is off, as FM starts. The other modes start at 9 dB above the noise. |
| The volume is the system's. | Fn+S and Fn+D work everywhere. A second volume would be one more thing to look for. |
| B and N seek down and up. | N is next, and B is beside it. It stays in the band and goes around it. Any key ends it, and Esc only that. |
| A digit starts to type a frequency. | Nothing else needs digits here. The number is in MHz, or in kHz when it is over 1766. A frequency in a known band brings the band's mode. |
| While you type, the field shows the unit, and a line says what Enter tunes to. | The field said MHz also for `145500`, which is in kHz. |
| Enter opens the stations. | Enter opens what there is, as the songs in Music. N saves, R renames, D asks and deletes. |
| Four bands come after the saved stations: FM Broadcast, Airband, 2 m Amateur and 433 MHz. | They are the same nearly everywhere. Real stations differ in each town, so none are listed. |
| Airband opens at 118 MHz, and 121.5 MHz is called `Emergency Channel` wherever it shows, also with a name of your own. | It opened at 121.5 before. Aircraft in danger call there, and a choice in a list mustn't lead to it. |
| The guide names the local rules before the steps for other bands. | In some countries receiving, using or passing on what isn't meant for everyone is forbidden. |
| Stations are in `~/.config/qubix/radio.conf`. | Each has one line, which you can read and edit. With a mistake in it, or when it can't be read, the file is left alone, the screen says so, and changes last until the app quits. |
| A file that somebody else changed is read again, and never written over. When only the dial was turned here, what plays goes on and the file stays. When the stations were changed on both sides, those from here go into a file beside it. | An edit in Editor was undone when Radio left the front. The last frequency isn't worth a question, but a saved station is. |
| Without a change nothing is written. | Leaving Radio is no reason to touch the file. |
| The screen names one stick, the RTL-SDR Blog V3. The guide has [three choices](../5-hardware.md#usb-receivers): Budget, Balanced and Newer. | Someone who has no stick needs a name to buy, and the screen has room for one. All three have chips that `rtl_tcp` and `rtl_adsb` of `rtl-sdr` 2.0.2 know, only receive, and are sold by large shops in the United States and in Canada. |
| It plays on behind other apps, and Space stops it. | A radio is for listening while you do something else. Space also frees the receiver and the processor. |
| **When two apps want the receiver, the one that came to the front last has it.** | What you look at should work. Radio falls silent when Aircraft opens, and goes on by itself when Aircraft leaves the front. Both say so. |
| High notes are lowered with 50 µs, or 75 µs in the Americas and South Korea. | Stations raise them so by region, called **emphasis**. The time zone says where you are, so there is nothing to set. |
| The receiver sets its gain itself. | It is right for most antennas. A strong transmitter nearby may need a setting later. |

## How It Works

The [README of the app](../../../apps/radio/README.md) says how it works: from the samples to the sound, the spectrum, and
[how two apps share the receiver](../../../apps/radio/README.md#sharing-the-receiver).

## Tested

- It was tested **headless**, without a screen. The invented band goes through the whole chain, and the tests measure the tone in the sound. It is 40 dB above everything else for FM, 30 dB for NFM and AM, and 25 dB
  for a weak FM station beside a strong one.
- **In a container** with Debian 13 for arm64 on a Mac, with a stand-in for `rtl_tcp`, it took 2.5 MB of memory, 3.6 % of a core in front, 2 % behind another app, and nothing when stopped. That is
  190 million instructions for a second of signal in front, and 105 million behind.
- **Estimated** from that, the device needs 25 to 40 % of one core in front, and 15 to 25 % behind, without what `rtl_tcp` and the USB port need.
- **On the device, on Dec 27, 2026:** Without a receiver Radio opened, said what to plug in, and closed. `--check` found `rtl_tcp` and no receiver.
- A real receiver **hasn't been tried**, and so nobody has tuned or heard a station on the device. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

- These aren't there yet: a gain set by hand, stereo, station names sent by the station (RDS), single sideband, recording, and scanning a list.
- Sending isn't planned.

**Next:** [Editor](21-editor.md) · **Back:** [The Design of the Apps](README.md)

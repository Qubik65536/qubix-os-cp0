# Radio

Radio plays FM, narrow FM and AM from a USB receiver, and shows the band around the station. [Source](../../../apps/radio) · [How to Use It](../../1-using-qubix-os/6-apps/14-radio.md)

| FM Broadcast | Narrow FM, the Narrow View | Stations | FM in the Orange Theme |
| --- | --- | --- | --- |
| ![98.500 MHz stands over a spectrum and a waterfall with three stations.](../../pictures/radio.png) | ![145.500 MHz is shown with the line of the squelch, and a second, weaker station.](../../pictures/radio-narrow.png) | ![Three saved stations come first, then the bands.](../../pictures/radio-stations.png) | ![The same FM station is shown in the orange theme.](../../pictures/radio-orange.png) |

**It has not been tried with a real receiver or on the device.** The stations in the pictures are invented.

## What It Does Now

- It is a **software-defined radio**: the receiver sends raw samples of a piece of the band, and Qubix OS makes the sound and the picture from them. It never sends.
- The **waterfall** shows the last seconds, the newest at the top, brighter where it is stronger.
- When something is missing it shows the same messages as [Aircraft](19-aircraft.md), and tries again every 5 seconds.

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
| Enter opens the stations. | Enter opens what there is, as the songs in Music. N saves, R renames, D asks and deletes. |
| Four bands come after the saved stations: FM broadcast, airband, 2 m amateur and 433 MHz. | They are the same nearly everywhere. Real stations differ in each town, so none are listed. |
| Stations are in `~/.config/qubix/radio.conf`. | Each has one line, which you can read and edit. With a mistake in it the file is left alone, the screen names the line, and changes last until the app quits. |
| It plays on behind other apps, and Space stops it. | A radio is for listening while you do something else. Space also frees the receiver and the processor. |
| **When two apps want the receiver, the one that came to the front last has it.** | What you look at should work. Radio falls silent when Aircraft opens, and goes on by itself when Aircraft leaves the front. Both say so. |
| High notes are lowered with 50 µs, or 75 µs in the Americas and South Korea. | Stations raise them so by region, called **emphasis**. The time zone says where you are, so there is nothing to set. |
| The receiver sets its gain itself. | It is right for most antennas. A strong transmitter nearby may need a setting later. |

## How It Works

`rtl_tcp` sends 1.44 million samples a second over a connection inside the device. Each is a pair of bytes, I and Q, which together say how strong the signal is and at
which angle. The app takes them 5 ms at a time:

| Step | Rate | What Happens |
| --- | --- | --- |
| Receive ([tuner.zig](../../../apps/radio/src/tuner.zig)) | 1.44 MHz | It starts `rtl_tcp`, tunes it 240 kHz below the station, and drops 200 ms after each change, which are still of the frequency before. |
| Channel ([dsp.zig](../../../apps/radio/src/dsp.zig)) | 240 kHz | A filter moves the station to the middle and keeps every sixth sample. NFM and AM get a second, narrower one, to 48 kHz. |
| Demodulate (dsp.zig) | 240 or 48 kHz | For FM it measures how fast the angle turns, and for AM how long the pair is. |
| Sound (dsp.zig) | 48 kHz | A low-pass filter runs. For FM broadcast the high notes are lowered too. |
| Squelch ([chain.zig](../../../apps/radio/src/chain.zig)) | 10 a Second | It compares the channel with the noise beside it. |
| Play ([speaker.zig](../../../apps/radio/src/speaker.zig)) | 48 kHz | Sound of 200 ms waits for the player. A sample in 240 more or less keeps it so, as the clocks of receiver and speaker differ. |
| Spectrum ([spectrum.zig](../../../apps/radio/src/spectrum.zig)) | 10 Rows a Second | It takes the mean of 20 Fourier transforms of 1024 samples, in decibels above the noise. |
| Seek ([seek.zig](../../../apps/radio/src/seek.zig)) | | It looks for peaks in the spectrum, about a megahertz at a time. |

[samples.zig](../../../apps/radio/src/samples.zig) makes the invented band: stations with tones, weaker ones beside them, and noise.
[stations.zig](../../../apps/radio/src/stations.zig) has the bands and the file of stations.

**Handing over the receiver.** An app that wants it writes its name to `~/.local/state/qubix/usb-receiver`. The one that has it looks there four times a second, ends its program and
says that another app has the receiver. The new one waits 1.2 seconds before it starts. When it lets go it deletes the file, and the other goes on.

**Ending `rtl_tcp`.** It takes the first signal to end only as the end of its connection, so it is asked every 100 ms, and killed after 700. The app starts it through `setpriv`, with which
Linux ends it even when the app is killed.

## Tested

- It was tested **headless**, without a screen. The invented band goes through the whole chain, and the tests measure the tone in the sound. It is 40 dB above everything else for FM, 30 dB for NFM and AM, and 25 dB
  for a weak FM station beside a strong one.
- **In a container** with Debian 13 for arm64 on a Mac, with a stand-in for `rtl_tcp`, it took 2.5 MB of memory, 3.6 % of a core in front, 2 % behind another app, and nothing when stopped. That is
  190 million instructions for a second of signal in front, and 105 million behind.
- **Estimated** from that, the device needs 25 to 40 % of one core in front, and 15 to 25 % behind, without what `rtl_tcp` and the USB port need.
- A real receiver and the device **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

- These aren't there yet: a gain set by hand, stereo, station names sent by the station (RDS), single sideband, recording, and scanning a list.
- Sending isn't planned.

**Next:** [Editor](21-editor.md) · **Back:** [The Design of the Apps](README.md)

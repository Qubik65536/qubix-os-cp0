# Plan

This page says what comes next, what is open and what is done. We take one step at a time: agree on it, build it, try it, and go on.
A step is done when its tests pass, the documents match, and it was tried in the emulator or on the device.

**On this page:** [Now](#now) · [To Try on the Device](#to-try-on-the-device) · [Next](#next) · [Later](#later) ·
[Ideas](#ideas) · [Open Questions](#open-questions) · [Done](#done)

## Now

**We prepare the first release.** Every app has a first version, and Qubix OS installs on the device as a
[Debian package](../1-using-qubix-os/1-install.md) beside the stock launcher. Before the release:

1. We rehearse the release once more, and try its downloads. The third rehearsal was good, but much has changed since the review.
2. We ask the owner for a yes to the version tag. The [install guide](../1-using-qubix-os/1-install.md) already links to the release, so those links only work after it.

Two tests of the owner are open:

- **An iPhone and [Keyboard](4-apps/05-keyboard.md):** It connects now that it was paired with Keyboard first. The owner still tries Music after it, the last step in the [Hardware Tests](6-hardware-tests.md).
- **Real caps:** The owner sends the first packets later, between two devices and with the official apps. This doesn't hold up the review.

**How we decide** (set by the owner on Dec 22, 2026):

- **The agent decides alone** how a screen looks and works, as long as it keeps the keys and patterns that Qubix OS already has. It records each choice with its
  reason on the page of the app or the part.
- **The owner decides,** in a Design Round, about a new app, a new pattern or key for the whole system, and a change of something that the owner has chosen.
- **The owner says yes first** to risky changes to the device, the first sending over a cap, and a version tag.
- Nothing is published to the official Store.

## To Try on the Device

These are built. The [Hardware Tests](6-hardware-tests.md) have the steps.

| What | Why It Waits |
| --- | --- |
| Keyboard with an iPhone | It connects if it pairs with Keyboard before Music. Music after that is still to try. |
| Keyboard over USB | A first try failed, and it needs a computer on the cable. |
| The Switches of Settings for Wi-Fi, Bluetooth, Airplane Mode, ADB and 5 V | They can cut the connection to the device. |
| Songs from the Music Folder, by Ear on the Speaker and with Headphones | The owner has to put songs there. |
| A Real USB or Bluetooth Keyboard | It isn't at hand. One that Linux simulates works. |
| [Radio](4-apps/20-radio.md) and [Aircraft](4-apps/19-aircraft.md) | They need a USB receiver. |
| [Listener](4-apps/08-listener.md), [NFC](4-apps/09-nfc.md), [Infrared](4-apps/10-infrared.md), [GPS](4-apps/06-gps.md) and [Messages](4-apps/07-messages.md) | They need the caps, a tag or a remote. So far they only ran with simulated hardware. |
| [Turn Off and Restart](6-hardware-tests.md#17-turn-off-and-restart) from Home | Someone has to look at the device and slide the power switch. |
| The [Warning of a Low Battery](3-system/07-screen-lock-and-battery.md#low-battery) | The battery has to run down. |

Nobody has tried the emulator on Linux and Windows by hand, or apps in OCaml on the device, which have no build for it.

## Next

1. **A [music card](4-apps/09-nfc.md) of NFC starts its album in Music.** Music may be open already, so the system has to hand it the album.
2. **Qubix OS updates from its own Store.** The update restarts Qubix OS, so `apt` has to run outside its service, or it stops halfway.
3. **You can add your own [themes](2-design-principles.md#themes).** This comes after the first release.

## Later

**An SD card image** will have Qubix OS on it. It needs the time zone database, so that [OS Setup](3-system/12-os-setup.md) finds places
offline. OS Setup only simulates its changes so far. We have to test the first start, a start with settings that exist already, a start without a network, and a restart in
the middle.

**A watchdog** will restart Qubix OS when it hangs. A crash is handled already.

**Smaller Things**

| Part | What It Will Do |
| --- | --- |
| Keyboard | A key deletes a macro. |
| Tracker | A key sets the tempo. |
| Recorder | You can rename and delete a recording. |
| Terminal | You can select and copy with the keyboard. |
| Calculator | It understands `2pi` without a sign, `%` and factorial. |
| Official Apps | The password prompt of Qubix OS appears when one needs `sudo`. |
| External Keyboards | They can have layouts other than US. |

## Ideas

These ideas are kept, but not decided.

- **Run the build for the device in the emulator,** in a container or a virtual machine. It would find bugs that the build for the computer hides.
- **Support a mouse and a desktop over HDMI.**
- **Messages:** It sends a position when you ask for it. Over LoRa it listens to Public and the private channels in turn.
- **NFC:** You share by touching a phone.

These ideas are for the [CC1101 cap](5-hardware.md#caps):

| Idea | Example | What Needs Checking |
| --- | --- | --- |
| Sensor Log | You see a chart of the temperature from your own sensor outside. | We first have to support the protocol of one sensor. |
| Channel Activity | You see how much of the time each channel is busy. | We have to check the noise threshold, and gaps between samples. |
| Signal Meter | You find your own beacon, with a peak mark and a sound. | Reflections and the direction of the antenna change the strength. |
| Range Diary | You compare the reception at places on a walk. | Places are typed by hand, as the GPS cap uses the same connector. |
| NFC Inventory | You hold a parts box to the device and see its list. | We have to check tags that can't be read, and two with the same number. |

## Open Questions

- **Is the smoothed text sharp enough on the real display?** If not, we compare it with a pixel font.
- **Which colour is a warning?** It must differ from orange.
- **How strongly does Messages really send?** The [power for each region](../../apps/messages/README.md#regions) is calculated for the antennas that come with the caps. Someone with a
  measuring receiver has to check [these values](../../apps/messages/README.md#what-nobody-has-measured).
- **How strongly should private channels send over LoRa?** By [one measurement](../../apps/messages/README.md#the-power-in-3-khz) of a laboratory they may be too strong in North America and Australia. Its [certificates](../../apps/messages/README.md#what-the-certificates-cover) cover other frequencies than Messages uses for private channels in the USA and for all of LoRa in the EU, and a twentieth of the power. The owner decides
  this before the first real transmission:

  | Choice | What It Means |
  | --- | --- |
  | Keep to What Was Tested | In the USA private channels move below 914.9 MHz and send with 9 dBm. In open air a signal then reaches about a quarter as far. In the EU LoRa moves to 868.3 MHz with about 8 dBm, where only 36 s an hour are allowed instead of 360 s, and Public no longer reaches the official app. |
  | Send Weaker Where the Measurement Asks for It | Private channels send with 10 dBm in North America and 13 dBm in Australia. That leaves our margin of 3 dB, if the peak grows with the power. In open air a signal then reaches about a quarter as far in North America, and a third in Australia. Frequencies and Europe stay. |
  | Keep It as It Is | The reach stays. The signal may break the limit for 3 kHz in North America and Australia. |
  | Let It Be Measured | A laboratory tests the settings that we have. It costs money and time. |

- **May the official LoRa app send in North America and Australia?** It uses 22 dBm for a signal of 125 kHz, which is [more than we would allow ourselves](../../apps/messages/README.md#regions). Its
  makers may have measured it. Until we know, the guide says that it only reads there.
- **May Public in Europe send on 433.92 MHz?** Now it only listens there, because its frequency lies across two bands. The official chat app also has 433.92 MHz, where the rules
  allow 10 mW for a tenth of the time. The owner decides whether Public moves there.
- **Are two licence texts right?** The library `rust-mac` names Apache-2.0 but has no text, so it gets the standard one. The text of SeaHash is from its former repository. Someone who knows
  licences should look at both.

## Done

| When (2026) | What |
| --- | --- |
| Dec 18 | The kit, Home, Search, the lock screen and the emulator were built. Automatic builds ran on macOS, Linux and Windows. |
| Dec 19 | We added `./qubix`, apps in four languages, the catalogue of 72 demos, and the first start with its lessons and the tour. |
| Dec 20 | We added the first versions of the apps, Pinyin, Quick Controls, the App Switcher, and apps in the background. |
| Dec 21 | **Qubix OS ran on a CardputerZero for the first time.** We added `./qubix push`, the password prompt, and Pinyin through Rime. We reviewed the whole kit and built each of the findings: `kit.Screen`, forms, questions, menus and key hints. |
| Dec 22 | We added All Apps and Remove, Music, the rest of Settings, voice in Messages, Satellites, Aircraft, Radio, external keyboards and screenshots. We also made the Debian package, and tried it with a restart straight into Qubix OS. |
| Dec 22 | From the owner's tests came names of their own for Music and Keyboard in Bluetooth lists, covers from a phone, long names that scroll, and the orange music keys. These documents got their new order. |
| Dec 22 | Rime comes with the package, and one command adds the larger dictionary Rime-ice. The pages are numbered in reading order. Every text, also on the screen, is a full sentence or a name in Title Case, and apps show their titles, such as Bank Shot. |
| Dec 22 | Messages got private channels with a password, regions with their own airtime, and sending over the LoRa cap, which nobody has tried yet. Settings updates everything or one package. Shift and a number types a symbol. Music has a calmer minimal look and a song list with larger rows. Each app has a README about how its program works. |
| Dec 22 | P on Home turns the device off or restarts it. Every open app saves and quits first, whoever stops Qubix OS. The titles of Messages name the radio, LoRa. |
| Dec 22 | Messages uses the CC1101 cap too. Its public channel has the format, frequencies and settings of the official chat apps, so both can write to each other, and texts carry a name. Only simulated radios were tried. |
| Dec 23 | Another agent reviewed `main` and reported 88 findings. We checked each one, and fixed those that were right. Apps don't overwrite or delete what they didn't make. A test, a lesson of the tour or the emulator uses no real hardware. Messages keeps a draft for each channel and sends with less power in North America and Australia. NFC shows every record. The licences of all parts come with each download. |

What was tried of each, and what wasn't, is on its own page and in the [Hardware Tests](6-hardware-tests.md).

**Next:** [Writing Documents](8-writing-documents.md) · **Back:** [Changing Qubix OS](README.md)

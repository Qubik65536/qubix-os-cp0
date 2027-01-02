# Plan

This page says what comes next, what is open and what is done. We take one step at a time: agree on it, build it, try it, and go on.
A step is done when its tests pass, the documents match, and it was tried in the emulator or on the device.

**On this page:** [Now](#now) · [To Try on the Device](#to-try-on-the-device) · [Next](#next) · [Later](#later) ·
[Ideas](#ideas) · [Open Questions](#open-questions) · [Done](#done)

## Now

**0.1.3 is published** (Dec 30, 2026). It is 0.1.2 with one change: in [Brickfall](4-apps/23-games.md#brickfall) F is the hard drop and no longer turns the piece. The owner updated the device to it, and that worked. The [Changelog](../../CHANGELOG.md) has the changes of both.

**The next version is built and not published** (Jan 2, 2027). The [Changelog](../../CHANGELOG.md#not-released-yet) has all of it: an output and a microphone to choose, a new Apex, a guide and a menu for the pause in every game, pictures in Files, and a faster Camera. Next come reviews, and then the owner decides about the version.

The owner tries the open steps of [updates and backups](6-hardware-tests.md#22-updates-and-backups), and plays the [games](6-hardware-tests.md#25-games-under-two-thumbs), above all Apex and Overclock. New to try are also [outputs and microphones](6-hardware-tests.md#23-outputs-and-microphones), and [Camera and pictures](6-hardware-tests.md#24-camera-and-pictures).

These tests of the owner are open:

- **An iPhone and [Keyboard](4-apps/05-keyboard.md):** It connects now that it was paired with Keyboard first. The owner still tries Music after it, the last step in the [Hardware Tests](6-hardware-tests.md).
- **Low Battery:** The device has to [turn off by itself](6-hardware-tests.md#16-the-battery-warning) at 3%.

Public works with the official apps on real caps. Private channels between two devices are still to try.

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
| [Radio](4-apps/20-radio.md) and [Aircraft](4-apps/19-aircraft.md) | They need a [USB receiver](5-hardware.md#usb-receivers), such as the RTL-SDR Blog V3. |
| [Listener](4-apps/08-listener.md), [NFC](4-apps/09-nfc.md), [Infrared](4-apps/10-infrared.md), [GPS](4-apps/06-gps.md) and [Messages](4-apps/07-messages.md) | They need the caps, a tag or a remote. So far they mostly ran with simulated hardware. NFC has read a real tag, but hasn't written one, and no phone has read the device. GPS reads the real receiver, but hasn't had a fix. Messages talks to the official apps in Public, but private channels and voice haven't been tried between two devices. Its LoRa radio now stops with a sentence when the chip or the antenna switch fails. That ran with simulated faults only. |
| [Recorder](4-apps/13-recorder.md) with the Microphone: Pause, Faster Playing, and Speech to Text | Only made-up speech was written down. Someone has to talk and listen. |
| [Changing between a Test Copy and a Launcher](6-hardware-tests.md#15-the-installed-package) | The new checks ran with stand-ins for the system. It stops the launcher that the owner uses. |
| [Turn Off](6-hardware-tests.md#17-turn-off-and-restart) on a Second Device | It works on one device. The other one has an older version. |
| How Loud a Voice in Messages Is, on the Speaker and with Headphones | Only the numbers were checked. Someone has to listen. |
| [Low Battery](6-hardware-tests.md#16-the-battery-warning), with the Turn Off at 3% | The battery has to run down. |
| [The New Games](4-apps/23-games.md), with Their Sounds | They keep their pace on the device, but nobody has noted how they feel with two thumbs: both ways to drive in Road Fighter, and W A S D with Space in Tank Battle. Someone has to play and listen. |
| [The Arcade Games](4-apps/23-games.md#the-arcade-games), with Their Sounds | They run on the device, but only programs have played them there, without the screen. Someone has to say whether the keys lie well under two thumbs, whether the first minute is easy enough, and whether the later ones are fair. In Apex it is also whether the cars are easy to hold with two keys, whether the corners come in time, and which skill makes a close race. In all games it is whether the guide helps or is in the way. In Overclock it is also whether the combo, the warm cache and the warnings are easy to notice, and whether the new sounds are pleasant. |
| [Camera](6-hardware-tests.md#24-camera-and-pictures) and Pictures in Files | Camera starts in 0.6 s and shows 30 pictures a second. That was measured without the display and in a dark room. |
| [Outputs and Microphones](6-hardware-tests.md#23-outputs-and-microphones) | They need earphones, a headset, and headphones over Bluetooth. |
| [Tank Battle for Two](6-hardware-tests.md#20-tank-battle-for-two) | It needs a second device. Over the radio both need the same cap. |
| [Firework at Midnight](6-hardware-tests.md#21-new-year-with-firework) | The countdown comes only on Dec 31. |
| [Updates and Backups](6-hardware-tests.md#22-updates-and-backups) | A test package was installed, taken back and removed on the device. The update from one published version to the next worked, with `qubix-update --install` and in Settings, so steps 12 and 13 are done (Dec 30, 2026). `--rollback` wasn't run again in that pass. Backups and a power cut are open. |

Nobody has tried the emulator on Linux and Windows by hand, or apps in OCaml on the device, which have no build for it.

## Next

1. **A [music card](4-apps/09-nfc.md) of NFC starts its album in Music.** Music may be open already, so the system has to hand it the album.
2. **Settings gets a page for updates of Qubix OS,** the second wave of [Updates and Images](3-system/21-updates-and-images.md). It calls `qubix-update --json`, shows the newest version, installs it and goes back.
3. **You can add your own [themes](2-design-principles.md#themes).** This comes after the first release.

## Later

**An SD card image** will have Qubix OS on it, the third wave of [Updates and Images](3-system/21-updates-and-images.md#track-2-the-image). First somebody has to do [the bench checklist](../../image/README.md#the-bench-checklist) with a spare card. It needs the time zone database, so that [OS Setup](3-system/12-os-setup.md) finds places
offline. OS Setup only simulates its changes so far. We have to test the first start, a start with settings that exist already, a start without a network, and a restart in
the middle.

**A watchdog** will restart Qubix OS when it hangs. A crash is handled already.

**Smaller Things**

| Part | What It Will Do |
| --- | --- |
| Keyboard | A key deletes a macro. |
| Tracker | A key sets the tempo. |
| Terminal | You can select and copy with the keyboard. |
| Calculator | It understands `2pi` without a sign, `%` and factorial. |
| Official Apps | The password prompt of Qubix OS appears when one needs `sudo`. |
| External Keyboards | They can have layouts other than US. |

## Ideas

These ideas are kept, but not decided.

- **Run the build for the device in the emulator,** in a container or a virtual machine. It would find bugs that the build for the computer hides.
- **Support a mouse and a desktop over HDMI.**
- **Messages:** It sends a position when you ask for it. Over LoRa it listens to Public and the private channels in turn.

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
- **May private channels send more strongly over LoRa in North America and Australia?** They send with 11 and 14 dBm, which was [estimated from a laboratory's report](../../apps/messages/README.md#the-power-in-3-khz)
  on the owner's decision to use the most that we can defend. In North America the [harmonics of the cap](../../apps/messages/README.md#why-not-more-in-north-america) are the limit, so someone has to measure those with more power. In Australia a measurement of the peak in 3 kHz with SF8 and 500 kHz could allow about 3 dB more. It could also show that less is needed.
- **Is New Zealand's licence the same in the Gazette?** We read its numbers in the public register, also those for both edges of the band from 915 to 928 MHz, and couldn't open the notice.
- **Is a call sign in front of a text enough** for an amateur station? The USA wants it at the end and at least every 10 minutes, and Canada at the beginning, at the end and at least every 30 minutes. The rules don't mention packets of LoRa. Someone with a licence should look at the region `N. America, Amateur`.
- **May the official LoRa app send in North America and Australia?** It uses 22 dBm for a signal of 125 kHz, which is [more than we would allow ourselves](../../apps/messages/README.md#regions) without an amateur radio licence. Its
  makers may have measured it. Until we know, the guide advises to only read with it there, and says [what else you can do](../1-using-qubix-os/6-apps/15-messages.md#why-they-only-read-in-two-places).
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
| Dec 23 | After Turn Off, the screen of one of two devices stayed lit. Now Turn Off and Restart count down every second. Turn Off makes the screen dark as its last step, and Restart leaves it lit. This ran in a container. Messages names the version of the official apps that shares its public channel, and makes voices louder on the speaker. The Lock Screen shows the cap that an app has found. NFC makes and edits messages, overwrites a tag after a question, and lets a phone read them from the device. |
| Dec 24 | No app draws while the count of Turn Off or Restart has the display, so Settings doesn't flicker through it. Qubix OS sets the [pin of the display's light](5-hardware.md#checked-on-a-device) at the start, as the stock launcher does. Without that the screen stayed lit after Turn Off when Qubix OS had started with the device. The owner tried Turn Off and Restart, and both work. |
| Dec 24 | Qubix OS follows a low battery as the stock launcher does: a reminder from 20%, a warning at 4%, and a count at 3% after which the device [turns off by itself](3-system/07-screen-lock-and-battery.md#low-battery). It ran with stand-ins for the battery, and is [still to try](6-hardware-tests.md#16-the-battery-warning) on the device. |
| Dec 26 | We compared Messages, NFC, GPS and Recorder with the official apps. Messages has voice in every channel and over both radios, more power in Public in Australia, and regions for New Zealand and for licensed amateurs. NFC names cards that it can't read. GPS says how good its fix is, and Enter looks for the receiver again. Recorder pauses, renames, deletes and plays faster, and writes down long recordings in pieces. The LoRa cap and its GPS answered on the device. |
| Dec 26 | We added four apps in Rust: Snake, Tank Battle, Road Fighter and Firework. [Tank Battle](4-apps/24-tank-battle-for-two.md) is also for two devices, over the network, Bluetooth, the radio of a cap or infrared. Christmas Tree and Firework are on [the last page](3-system/01-home-screen.md#the-last-page) of Home around New Year. Trace and Bank Shot make their own boards, 9,999 for each of four difficulties, and solve each one before you see it. All of them ran on the device without its screen, and a device and a computer played a duel over Wi-Fi. |
| Dec 26 | We reviewed everything once more, and fixed what was found. No app or part of the system replaces a file of yours that it couldn't read. Remove, Store and `./qubix` take turns, and touch only the app that you saw. Recorder keeps a take after a crash. Whoever waits in Tank Battle learns why and for how long. Messages keeps your call sign in front of a text that waits, and shows every text of Public. This ran in tests and with simulated radios. Two devices still have to try it. |
| Dec 27 | We reviewed everything once more, and took up what the owner had noticed. Games take W A S D under the left thumb and Space or Enter under the right one. Road Fighter drives by itself and only needs steering, or has the gas under the thumb. Its road, Snake and Tank Battle go on without an end. Firework has the colours of Qubix. The greetings know the right year. Apps keep an even pace, and the picture of Camera is much newer. Each app for a radio names the cap or receiver that it needs. `./qubix mirror` shows the screen of the device in a window. Tank Battle for two has new packets, so both devices need this version. |
| Dec 29 | We added five [arcade games](4-apps/23-games.md#the-arcade-games) in Rust, on a page of Home of their own: Starwave, Brickfall, Apex, Gridlock and Overclock. They share their keys, their pages for the menu, the pause and the end, and one fixed step for the rules. They ran on the device without its screen. Nobody has played them there yet. |
| Dec 29 | Christmas Tree, Firework and Settings name colours after what you see. Overclock has new rules: a warm cache makes a task faster, a combo and deadlines met in a row pay off, warnings come in time, and the first waves are easier. [Arcade Games](../1-using-qubix-os/6-apps/27-arcade-games.md) has a page of its own with a first minute for each game. Qubix OS starts with the device again after it was removed and installed, and `qubix-update` names the right version to go back to. This ran in tests, in a container and on a computer. Nobody has tried it on the device yet. |
| Jan 2 | Settings, Messages, Recorder and Scope can [choose the output and the microphone](3-system/09-sound-light-and-radios.md#outputs-and-microphones), and earphones without a microphone no longer turn the built-in one off. [Apex](4-apps/23-games.md#apex) is new: five classes on circuits and rally stages, with rivals and a race weekend. [All games](4-apps/23-games.md#what-all-games-share) have a guide for the first time, a menu for the pause that Esc opens and closes, and the same keys. Files shows pictures, and Camera opens three times as fast. Set by Network turns off without an error, and long messages show whole. |

What was tried of each, and what wasn't, is on its own page and in the [Hardware Tests](6-hardware-tests.md).

**Next:** [Writing Documents](8-writing-documents.md) · **Back:** [Changing Qubix OS](README.md)

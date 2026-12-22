# Plan

What comes next, what is open and what is done. One step at a time: agree on it, build it, try it, go on.
A step is done when its tests pass, the documents match, and it was tried in the emulator or on the device.

**On this page:** [now](#now) · [to try on the device](#to-try-on-the-device) · [next](#next) · [later](#later) ·
[ideas](#ideas) · [open questions](#open-questions) · [done](#done)

## Now

**The first release.** Every app has a first version, and Qubix OS installs on the device as a
[Debian package](../1-using-qubix-os/1-install.md) beside the stock launcher. Before the release:

1. Find out why an iPhone doesn't list [Keyboard](4-apps/05-keyboard.md). A Mac does. The [Hardware Tests](6-hardware-tests.md) have the
   steps for the owner.
2. Look at the size of the download for Linux, 309 MB. Most of it is probably information for debuggers.
3. Ask the owner for a yes to the version tag.

**How we decide** (set by the owner on Dec 22, 2026): the agent designs the screens, keeps the keys and patterns that
Qubix OS already has, and records each choice with its reason on the page of the app or the part. Risky changes to the device and version tags need the
owner's yes. Nothing is published to the official Store.

## To Try on the Device

These are built. The [Hardware Tests](6-hardware-tests.md) have the steps.

| What | Why It Waits |
| --- | --- |
| Keyboard with an iPhone. | It doesn't list the device now, though one paired before. |
| Keyboard over USB. | A first try failed, and it needs a computer on the cable. |
| The switches of Settings for Wi-Fi, Bluetooth, airplane mode, ADB and 5 V. | They can cut the connection to the device. |
| Songs from the Music folder, by ear on the speaker and with headphones. | The owner has to put songs there. |
| A real USB or Bluetooth keyboard. | It isn't at hand. One that Linux simulates works. |
| [Radio](4-apps/20-radio.md) and [Aircraft](4-apps/19-aircraft.md) | They need a USB receiver. |
| [Listener](4-apps/08-listener.md), [NFC](4-apps/09-nfc.md), [Infrared](4-apps/10-infrared.md), [GPS](4-apps/06-gps.md) and [Messages](4-apps/07-messages.md) | They need the caps, a tag or a remote. So far only simulated hardware. |
| The [warning of a low battery](3-system/07-screen-lock-and-battery.md#low-battery). | The battery has to run down. |

Never tried: the emulator on Linux and Windows by a person, and apps in OCaml on the device, which have no build for it.

## Next

1. **A [music card](4-apps/09-nfc.md) of NFC starts its album in Music.** Music may be open already, so the system has to hand it the album.
2. **Updating Qubix OS from its own Store.** The update restarts Qubix OS, so `apt` has to run outside its service, or it stops halfway.
3. **Your own [themes](2-design-principles.md#themes)**, after the first release.

## Later

**An SD card image** with Qubix OS on it. It needs the time zone database, so that [OS Setup](3-system/12-os-setup.md) finds places
offline. OS setup only simulates its changes so far. To test: the first start, a start with settings that exist already, no network, and a restart in
the middle.

**A watchdog** that restarts Qubix OS when it hangs. A crash is handled already.

**Smaller things:**

| Part | What |
| --- | --- |
| Keyboard | Delete a macro with a key. |
| Tracker | A key for the tempo. |
| Recorder | Rename and delete a recording. |
| Terminal | Select and copy with the keyboard. |
| Editor | Say when a file has changed on disk. |
| Calculator | `2pi` without a sign, `%` and factorial. |
| Official Apps | The password prompt of Qubix OS when one needs `sudo`. |
| External Keyboards | Layouts other than US. |

## Ideas

Kept, not decided.

- **Run the build for the device in the emulator,** in a container or a virtual machine. It would find bugs that the build for the computer hides.
- **A mouse and a desktop over HDMI.**
- **Messages:** send a position when you ask for it. **NFC:** share by touching a phone.

For the [CC1101 cap](5-hardware.md#caps):

| Idea | Example | What Needs Checking |
| --- | --- | --- |
| Sensor Log | A chart of the temperature from your own sensor outside. | Support the protocol of one sensor first. |
| Channel Activity | How much of the time each channel is busy. | The noise threshold, and gaps between samples. |
| Signal Meter | Find your own beacon, with a peak mark and a sound. | Reflections and the direction of the antenna change the strength. |
| Range Diary | Compare the reception at places on a walk. | Places are typed by hand, as the GPS cap uses the same connector. |
| NFC Inventory | Hold a parts box to the device and see its list. | Tags that can't be read, and two with the same number. |

## Open Questions

- **Is the smoothed text sharp enough on the real display?** If not, we compare it with a pixel font.
- **Which colour is a warning?** It must differ from orange.

## Done

| When (2026) | What |
| --- | --- |
| Dec 18 | The kit, Home, Search, the lock screen and the emulator. Automatic builds on macOS, Linux and Windows. |
| Dec 19 | `./qubix`, apps in four languages, the catalogue of 72 demos, the first start with its lessons and the tour. |
| Dec 20 | First versions of the apps, Pinyin, Quick Controls, the app switcher, apps in the background. |
| Dec 21 | **First run on a CardputerZero.** `./qubix push`. A review of the whole kit, with each of its findings built: `kit.Screen`, forms, questions, menus and key hints. The password prompt. Pinyin through Rime. |
| Dec 22 | All apps and Remove. Music. The rest of Settings. Voice in Messages. Satellites, Aircraft and Radio. External keyboards. Screenshots. The Debian package, tried with a restart straight into Qubix OS. |
| Dec 22 | From the owner's tests: names of their own for Music and Keyboard in Bluetooth lists, covers from a phone, long names that scroll, and the orange music keys. These documents in their new order. |

What was tried of each, and what wasn't, is on its own page and in the [Hardware Tests](6-hardware-tests.md).

**Next:** [Writing Documents](8-writing-documents.md) · **Back:** [Changing Qubix OS](README.md)

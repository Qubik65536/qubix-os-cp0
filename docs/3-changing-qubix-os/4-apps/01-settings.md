# Settings

Settings changes everything that belongs to the device. [Source](../../../apps/settings) · [How to Use It](../../1-using-qubix-os/5-settings.md)

| Groups | Wireless | Networks |
| --- | --- | --- |
| ![Settings shows its groups, with a summary of each.](../../pictures/settings.png) | ![Wireless has Networks selected, and a line says what it does.](../../pictures/settings-wireless.png) | ![Networks shows the connected one first, then a saved one and the others by signal.](../../pictures/settings-networks.png) |

| Bluetooth Devices | Power | Updates |
| --- | --- | --- |
| ![The page shows this device's name, whether others see it, and four devices.](../../pictures/settings-devices.png) | ![Power shows the battery, EXT and Grove power, Restart and Turn Off.](../../pictures/settings-power.png) | ![Seven updates are listed by name.](../../pictures/settings-updates.png) |

## What It Does Now

| Group | What It Has |
| --- | --- |
| Display | Brightness, Screen Timeout, Theme |
| Sound | Volume, Mute |
| Wireless | Wi-Fi, Networks, Bluetooth, Bluetooth Devices, Airplane Mode |
| Wired | Ethernet, ADB |
| Keys | Key Repeat, External Keyboards |
| Power | Battery, EXT Power, Grove Power, Restart, Turn Off |
| Date and Time | Set by Network, Date and Time, Time Zone |
| Quick Controls | The Order of the Eight Controls, with a Line That Marks the Six on Home |
| Device | About, Storage, Updates, Licences |
| Launcher | [Which Launcher Starts](../3-system/20-launcher-and-package.md), Opening the Stock Launcher |

- **What you see is what the device has**, not what was stored. At the start Qubix OS reads the levels, the radios and the power of the
  caps, and changes none. A level between two steps, such as 34 %, shows as the nearest one and stays until you change it.
- **Networks** shows the connected one first, then the saved ones in range, the others by signal, and the saved ones that are away.
- **Bluetooth Devices** looks for new ones while the page is open. Devices without a name aren't listed.
- **Airplane Mode** turns both radios off. Turning one of them on ends it, and the other stays off.
- **Key Repeat** repeats a held key after 400 ms, 30 times a second. Esc, Tab and keys such as Shift never repeat.
- A change that can't be saved says why, such as `Not saved: the disk is full`.

## Decisions

These are all from Dec 22, 2026.

| Choice | Why |
| --- | --- |
| Ten groups stand in one list that scrolls, each with a summary. | You go only one level deep, and the list answers most questions without opening a group. |
| Up to five choices show as a segmented control, and a level shows as a slider. Each page has a line that says what it is for. | What Z, C and Enter do shows before you press them. |
| The group of the radios is called **Wireless**, and **Wired** is its opposite. | Networks and Bluetooth Devices belong there too. |
| **Tab** opens the menu of a network or a device. | It is the key for the menu of a tile on Home. |
| Networks and devices look for new ones by themselves. | There is no extra key to learn. |
| The password of a network shows as stars, and Ctrl+P shows it. | Someone may look over your shoulder. It works like [every other password](../3-system/08-password-prompt.md). |
| A new network that can't be joined is taken away again. | A typing mistake leaves nothing behind. |
| Restart, Turn Off, Forget, and turning ADB off ask first, and the answer that changes nothing is selected. | You can't undo them from where you are. |
| Turning Wi-Fi off doesn't ask. | One key in Quick Controls turns it on again. |
| Others see this device for three minutes at most, and only while the page is open. A device that wants to pair needs your yes. | Nobody pairs unseen. |
| Updates go on when Settings closes. | Half an update breaks a system. |
| There is no way to rename the device in the network or to change the user. | A name that `/etc/hosts` doesn't have makes every `sudo` wait and complain. |
| Settings can't calibrate the battery. | It takes a whole day of charging, and a mistake makes the gauge worse. |

## How It Works

A change runs as the user first. When the system refuses it, it runs again as root, and the [password prompt](../3-system/08-password-prompt.md) opens
if a password is needed.

| File | What It Does |
| --- | --- |
| [screen.zig](../../../apps/settings/src/screen.zig) | It has the groups and their rows. |
| [change.zig](../../../apps/settings/src/change.zig) | It runs a program that changes the system, as described above. |
| [wifi.zig](../../../apps/settings/src/wifi.zig) | It manages networks through `nmcli`, which gets the password on its input, never as an argument, which other programs could read. |
| [bluetooth.zig](../../../apps/settings/src/bluetooth.zig) | It manages devices through BlueZ, the Bluetooth service of Linux. |
| [services.zig](../../../apps/settings/src/services.zig) | It manages the clock, Ethernet and ADB. |
| [updates.zig](../../../apps/settings/src/updates.zig) | It installs updates through `apt`. |
| [facts.zig](../../../apps/settings/src/facts.zig), [zone_page.zig](../../../apps/settings/src/zone_page.zig), [licences.zig](../../../apps/settings/src/licences.zig) | They show the battery, the storage and the device, the time zone, and the licences. |

`qubix-settings time-zone` opens the app at one setting, as [Search](../3-system/02-search.md) does.

## Tested

- It was tested **headless**, without a screen, with stand-ins for `nmcli`, BlueZ, `apt` and `sudo`.
- **On the device, on Dec 22, 2026:** Every page was opened. The networks, the battery, the storage, the time zones and the state of ADB
  were read. Looking for updates worked, with the password.
- These **haven't been tried there**: joining and forgetting a network, turning a radio, the 5 V outputs or ADB off, setting the clock, and
  installing updates. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

[Your own themes](../2-design-principles.md#themes) from a folder are planned, but not built.

**Next:** [Files](02-files.md) · **Back:** [The Design of the Apps](README.md)

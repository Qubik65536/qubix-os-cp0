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
| Sound | Volume, Mute, [Output and Input](../3-system/09-sound-light-and-radios.md#outputs-and-microphones) |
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
- **Airplane Mode** turns Wi-Fi and Bluetooth off, and both show `Off` in the row and in the choices. A line at each says whether it comes back
  later. Turning one of them on ends it, and the other stays off.
- **Key Repeat** repeats a held key after 400 ms, 30 times a second. Esc, Tab and keys such as Shift never repeat. A switch that Linux keeps, such as Ethernet, ADB, Set by Network or the launcher, takes only a new press, as each change is a command of its own.
- A change that can't be saved says why, such as `The disk is full, so it isn't saved.`. What Linux says about a newer change, such as Turn Off, takes that line until the next key press, on the list of groups and in each group, so that you see how it went. A key that is still held doesn't count. A message that is too long for the line shows whole over the first rows, on several lines, and also stays until a key. Quick Controls has no line for it, so there every message covers the first row.
- **Linux takes one change at a time.** The pages of the clock don't take Enter while another one is on its way, or before its answer was seen. They say so and keep what is typed, and the next Enter sets it. Nothing is set later by itself.
- **After a change the new value shows at once.** Then Settings reads everything from Linux again, from the start, as a reading that was on its way can be from before the change. Networks does the same with its list.
- **When Linux wants a password,** the prompt opens over the page that is open by then, as it has the keys. A question of that page waits below it.

- **Output and Input** open a page with what is there now. Their rows say what Automatic uses, such as `Automatic (Speaker)`. When a choice can't be used, they say what is used `for Now`.

![Output lists Automatic, Headphones and a screen at the HDMI port.](../../pictures/settings-output.png)

## Decisions

These are from Dec 22, 2026, unless another date is there.

| Choice | Why |
| --- | --- |
| Ten groups stand in one list that scrolls, each with a summary. | You go only one level deep, and the list answers most questions without opening a group. |
| Up to five choices show as a segmented control, and a level shows as a slider. Each page has a line that says what it is for. | What Z, C and Enter do shows before you press them. |
| The group of the radios is called **Wireless**, and **Wired** is its opposite. | Networks and Bluetooth Devices belong there too. |
| Output and Input are two rows with a page each, and not a segmented control. (Jan 1, 2027) | Devices come and go, and have long names. |
| A theme is named after its main colour, `#56728B` or `#FF7E30`. In `settings.conf` it keeps the name of its file, `default` or `orange`. (Dec 29, 2026) | The name says exactly what you get, and a saved choice of an older version still counts. |
| **Tab** opens the menu of a network or a device. | It is the key for the menu of a tile on Home. |
| Networks and devices look for new ones by themselves. | There is no extra key to learn. |
| The password of a network shows as stars, and Ctrl+P shows it. | Someone may look over your shoulder. It works like [every other password](../3-system/08-password-prompt.md). |
| Two networks with one name and another protection are two rows, each with its protection. | Anybody can give an open network the name of yours. In one row, Enter could join that one. |
| When the selected network goes, its row stays and says `Away`. | Another network would come under the same key. |
| A new network that can't be joined is taken away again. | A typing mistake leaves nothing behind. |
| A saved network is only deleted by Forget, after its question. | When joining fails, the network may just be far away, and its password would be gone. |
| Restart, Turn Off, Forget, and turning ADB off ask first, and the answer that changes nothing is selected. | You can't undo them from where you are. |
| **Forget All Devices** stands above the devices, and its question says to forget this one on the others too. | It is for a pairing that is stuck, such as an iPhone that doesn't list Keyboard (asked for by the owner). A pairing has two sides, and it can only delete ours. |
| A device that is forgotten in Settings leaves the list of Keyboard too. | Its line stayed, and looked as if pairing for Music had made it a keyboard (found by the owner). |
| Forget All Devices keeps the name, and doesn't restart Bluetooth. | BlueZ deletes its files of each device by itself, so it needs no password. |
| Turning Wi-Fi off doesn't ask. | One key in Quick Controls turns it on again. |
| In Airplane Mode a radio shows what it does now, not what is saved. | The row said Off while the choice said On. |
| Airplane Mode is only for Wi-Fi and Bluetooth, and its line says so. | The name promises more. Each app with a cap is in charge of its own radio, and no switch reaches all of them. |
| Others see this device for three minutes at most, and only while the page is open. A device that wants to pair needs your yes. | Nobody pairs unseen. |
| The first row of the updates is Update All, and Enter on a package updates that one. | A list with one key for everything looked as if it installed the selected package (asked for by the owner). |
| When some package lists can't be fetched, the page says that the lists are old. What they have can still be installed. | `Everything is up to date.` would hide missing security updates. One broken source mustn't hold up the updates of the others. |
| Packages that `apt` holds back are counted, and named as far as they fit. Settings doesn't release them. | `Everything is up to date.` would be wrong, and somebody may have held them on purpose. |
| **R** looks again on every list of updates. | It worked only beside some messages, and new updates can come while the page is open. |
| Updates go on when Settings closes. | Half an update breaks a system. |
| There is no way to rename the device in the network or to change the user. | A name that `/etc/hosts` doesn't have makes every `sudo` wait and complain. |
| Settings can't calibrate the battery. | It takes a whole day of charging, and a mistake makes the gauge worse. |

## How It Works

The [README of the app](../../../apps/settings/README.md) says how it works: the programs it starts, the password, networks, Bluetooth and updates.

## Tested

- It was tested **headless**, without a screen, with stand-ins for `nmcli`, BlueZ, `apt` and `sudo`.
- **On the device, on Dec 22, 2026:** Every page was opened. The networks, the battery, the storage, the time zones and the state of ADB
  were read. Looking for updates worked, with the password.
- These **haven't been tried there**: joining and forgetting a network, turning a radio, the 5 V outputs or ADB off, setting the clock, and
  installing updates. The [Hardware Tests](../6-hardware-tests.md) have the steps.

- **Output and Input** (Jan 1, 2027) were tested **headless**, with stand-ins for `pactl`, `wpctl` and `amixer`. What was tried on the device is on the page of [Sound](../3-system/09-sound-light-and-radios.md#tested).

## Ideas

[Your own themes](../2-design-principles.md#themes) from a folder are planned, but not built.

**Next:** [Files](02-files.md) · **Back:** [The Design of the Apps](README.md)

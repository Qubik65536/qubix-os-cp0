# Settings

## Design

| Groups | Wireless | Networks |
| --- | --- | --- |
| ![Settings with its groups and a summary of each](../../pictures/settings.png) | ![Wireless with Networks selected and a line that says what it does](../../pictures/settings-wireless.png) | ![Networks with the connected one first, then a saved one and the others by signal](../../pictures/settings-networks.png) |

| Bluetooth devices | Power | Updates |
| --- | --- | --- |
| ![This device's name, whether others see it, and four devices](../../pictures/settings-devices.png) | ![Battery, EXT and Grove power, Restart and Turn off](../../pictures/settings-power.png) | ![Seven updates by name](../../pictures/settings-updates.png) |

**Built.** The `settings` tile opens ten groups. Each has a summary on the right, so the list answers
most questions without opening one.

| Group | What it has |
| --- | --- |
| Display | brightness, screen timeout, theme |
| Sound | volume, mute |
| Wireless | Wi-Fi, networks, Bluetooth, Bluetooth devices, airplane mode |
| Wired | Ethernet, ADB |
| Keys | key repeat, external keyboards |
| Power | battery, EXT power, Grove power, restart, turn off |
| Date and time | set by network, date and time, time zone |
| Quick Controls | the order of the eight controls |
| Device | about, storage, updates, licences |
| Launcher | [which one starts](../system/launcher.md#switching-the-default-launcher), opening the stock one |

`F/X` move and `Z/C` change a value in place, as before. A row with `>` opens a page with Enter, and Esc
comes back to the row. Under the rows, a setting with up to five choices shows them as a segmented
control, brightness and volume show a slider, and a row that opens something says what it is for.
Quick Controls shows all eight in dense rows, with a line under the six that Home shows, in the same
order as [Home's panel](../system/quick-controls.md#quick-access-to-settings). Pressing two row numbers swaps them.

**Networks** lists the connected network first, then the saved ones in range, the others by signal, and
the saved ones that are away. Enter joins, and asks for a password only when it is needed. Tab has the
rest: disconnect, forget, join a hidden network, look again. A new network that can't be joined is taken
away again, so a typing mistake leaves nothing behind. A network with a user name and a password for
each person, as in offices, needs `nmcli` in Terminal.

**Bluetooth devices** has this device's name, whether others can see it, and the devices. It looks for
new ones while it is open. Enter pairs and connects; if there is a code, both screens show it and you
compare them. Others see this device for three minutes at most, only while this page is open, and pairing
from their side needs your yes. Devices that send no name aren't listed: nobody could tell them apart.

**The clock** follows the network or is set by hand. The date and time open only when the network
doesn't set them. **Updates** looks for newer versions of Debian's packages, lists them, and installs
them after a question. An update goes on when you leave Settings.

| Decision (Dec 22, 2026) | Why |
| --- | --- |
| Nine groups in a list that scrolls, instead of a second level of menus | You go one level deep, as before, and each summary stays on the list |
| Radio is now called Wireless | The networks and devices belong there too, and Wired is its opposite |
| Tab opens the menu of a network or device | It is the key for the menu of a tile on Home |
| Networks and devices look for new ones by themselves | There is no extra key to learn |
| The password of a network shows while you type it | You type it once on small keys, and it is often on a label beside you |
| Restart, Turn off, Forget and turning ADB off ask first, and the answer that changes nothing is selected | They can't be undone from where you are |
| Wi-Fi off doesn't ask | It is one key in Quick Controls, and one key turns it on again |
| Settings has no way to rename the device or change the user | A name that `/etc/hosts` doesn't have makes every `sudo` wait and complain. OS setup will do it once, at the start |
| Battery calibration isn't there | It takes a whole day of charging, and a mistake makes the gauge worse |

**What acts on the device.** All switches do, at once. Settings and Quick Controls show what the device
has, not what was stored: at the start Qubix reads the levels, the radios and the power of the caps and
changes none. A level between two steps, such as 34%, shows as the nearest one and stays until you change
it. Airplane mode turns both radios off; turning one of them on ends it, and the other stays off.
What only the administrator may change asks for your password, see
[the password prompt](../system/password.md#the-password-prompt). A change that can't be saved says why, such as `Not saved: the
disk is full`.

On the device the kit repeats a held key after 400 ms, 30 times a second, while Key repeat is on; Esc, Tab
and the modifiers never repeat. Theme offers the two themes that come with Qubix; [your own
themes](../principles.md#themes) from a folder are still planned.

Tested headless, with stand-ins for `nmcli`, BlueZ, `apt` and `sudo`. On the device (Dec 22, 2026) every
page was opened, and the networks, the battery, the storage, the time zones and the state of ADB were read.
**Not tried there yet:** joining and forgetting a network, turning a radio, the 5 V outputs or ADB off,
setting the clock, installing updates, and restarting. The look for updates worked, with the password. The [hardware tests](../hardware-tests.md) have steps for them.

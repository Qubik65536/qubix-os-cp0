# Settings

Everything you can set on the device, and how to do the most common things. Settings is the first tile on Home.

![The groups of Settings, with Display selected](../pictures/settings.png)

| Key | What it does |
| --- | --- |
| **F X** | choose a row |
| **Enter** | open a group, or a row with `>` |
| **Z C** | change the value. It acts and is saved at once |
| **Tab** | in Networks and Bluetooth devices: the menu of the selected one |
| **Esc** | go back |

**The quick way:** press Space on Home and type the name of a setting, such as `time zone`.

Some changes [ask for your password](first-steps.md#when-qubix-asks-for-your-password): Ethernet, the clock, the time
zone, ADB and updates change the system itself.

## Join a Wi-Fi network

![The connected network first, then a saved one and the others by signal](../pictures/settings-networks.png)

1. Open **Wireless**, then **Networks**. The networks in range appear, with the strength of their signal.
2. Select yours and press **Enter**.
3. Type its password and press **Enter**. You can read the password on the screen while you type it. A saved or an open
   network needs none.
4. The network moves to the top and shows `connected`.

| The mark | What it means |
| --- | --- |
| `saved` | the device knows its password |
| `open` | it has no password |
| `login` | it needs a user name, as in offices. Join it with `nmcli` in Terminal |
| `old` | its protection, WEP, is too old to join |
| `away` | saved, but not in range |

**Tab** opens a menu: Join or Disconnect, Forget, **Join a hidden network** for one that doesn't show its name, and Look
again.

## Pair a Bluetooth device

![This device's name, whether others see it, and four devices](../pictures/settings-devices.png)

For headphones, a speaker or a keyboard:

1. In **Wireless**, turn **Bluetooth** on with **C**. Then open **Bluetooth devices**.
2. Make the other device visible. Its manual calls this pairing mode.
3. Wait until it is in the list, select it and press **Enter**.
4. Answer the question, if there is one, such as whether both show the same number. It then shows `connected`.

- **Let a phone or computer find this device:** press **C** on **Visible to others**. It lasts three minutes and ends when
  you leave this page.
- **Disconnect or forget one:** select it and press **Tab**.
- **Change the name that others see:** press **Enter** on **This device**.

For music from a phone, see [Music](apps/music.md). To type on another device, see [Keyboard](apps/keyboard.md).

## Set the clock

The clock comes from the network. To set it by hand:

1. Open **Date and time**, and press **Z** on **Set by network**.
2. Press **Enter** on **Date and time**.
3. Type the date as year-month-day, such as `2026-12-22`. **Tab** goes to the time, in 24 hours, such as `14:05`.
4. Press **Enter**.

For the time zone, open **Time zone**, type a city and press **Enter**.

## Restart or turn off

1. Open **Power** and press **Enter** on **Restart** or **Turn off**.
2. Choose it again in the question. **Cancel** is selected at first. Apps close, and what isn't saved is lost.

## Update the system

![Seven updates, by the name of their package](../pictures/settings-updates.png)

1. Connect the charger. Updates can take long.
2. Open **Device**, then **Updates**, and press **Enter** to look for them.
3. Press **Enter** again to install them, and confirm.

Don't turn the device off until they have ended. You may leave Settings meanwhile. A newer Qubix OS comes as a package:
see [Update](install.md#update).

## Use the device from a computer

ADB is a program on your computer that copies files to the device and runs commands there.

1. Open **Wired** and press **C** on **ADB**.
2. Set the side switch to **Slave**, and connect the right USB-C port to the computer.
3. Type `adb devices` on the computer. It lists the device.

> [!IMPORTANT]
> **Connected through Wi-Fi or ADB?** Turning that off ends your connection. You then need the device's own keys to turn
> it on again.

## Quick Controls

![Swapping row 3, Airplane: six rows, and two spares under a line](../pictures/settings-order.png)

The group **Quick Controls** chooses which six are in [Quick Controls](home.md#quick-controls), and in which order. Press the
numbers of two rows, **1** to **8**, to swap them. Rows 7 and 8 are spares. The same number twice cancels.

## All settings

| Group | Setting | What it does |
| --- | --- | --- |
| **Display** | Brightness | 10% to 100%, 70% at first |
| | Screen timeout | 30 seconds, 1, 2 or 5 minutes, or never. 2 minutes at first |
| | Theme | the colours: Default or Orange |
| **Sound** | Volume, Mute | the volume is 50% at first |
| **Wireless** | Wi-Fi, Bluetooth, Airplane mode | turn the radios on and off. Bluetooth is off at first |
| | Networks, Bluetooth devices | see above |
| **Wired** | Ethernet | the network over a cable. The side switch has to be on Host |
| | ADB | see above |
| **Keys** | Key repeat | whether a held key repeats. On at first |
| | External keyboards | see [Typing](typing.md#a-keyboard-over-usb-or-bluetooth). On at first |
| **Power** | Battery | charge, state, time left, voltage, current, temperature and health |
| | EXT power, Grove power | 5 volts for a [cap](../words.md#on-the-device), a module on the connector of the device, and for the Grove port. Both are off again after a restart |
| | Restart, Turn off | see above |
| **Date and time** | Set by network, Date and time, Time zone | see above |
| **Quick Controls** | eight rows | see above |
| **Device** | About, Storage, Updates, Licences | what the device is, its free storage, updates, and the licences |
| **Launcher** | Start with | which home screen starts with the device: **Z** for the stock launcher, **C** for Qubix |
| | Stock launcher | goes back to it now. Press Enter, then choose Open. Apps close |

![Charge, state, time left, voltage, current and temperature](../pictures/settings-battery.png)

**Where they are saved:** `~/.config/qubix/settings.conf` has the brightness, theme and the like. Networks, Bluetooth
devices and the clock belong to Linux, so other programs see the same ones.

If a message appears, look in [Problems](problems.md).

Next: [The apps](apps/README.md) · Back to [Use Qubix OS](README.md)

# Settings

This page has everything you can set on the device, and how to do the most common things. Settings is the first tile on Home.

![Settings shows its groups, with Display selected.](../pictures/settings.png)

| Key | What It Does |
| --- | --- |
| **F X** | Choose a row. |
| **Enter** | Open a group, or a row with `>`. |
| **Z C** | Change the value. It acts and is saved at once. |
| **Tab** | In Networks and Bluetooth Devices, open the menu of the selected one. |
| **Esc** | Go back. |

**The quick way:** Press Space on Home and type the name of a setting, such as `time zone`.

Some changes [ask for your password](2-first-steps.md#when-qubix-asks-for-your-password): Ethernet, the clock, the time
zone, ADB and updates change the system itself.

## Join a Wi-Fi Network

![The connected network is first, then a saved one and the others by signal.](../pictures/settings-networks.png)

1. Open **Wireless**, then **Networks**. The networks in range appear, with the strength of their signal.
2. Select yours and press **Enter**.
3. Type its password and press **Enter**. It shows as stars, and **Ctrl+P** shows what you typed. A saved or an open
   network needs none.
4. The network moves to the top and shows `Connected`.

If it can't be joined, a message says why. A new network then leaves the saved ones again, so type its password once more. A
saved one keeps its password until you choose **Forget**.

| The Mark | What It Means |
| --- | --- |
| `Saved` | The device knows its password. |
| `Open` | It has no password. |
| `Login` | It needs a user name, as in offices. Join it with `nmcli` in Terminal. |
| `Old` | Its protection, WEP, is too old to join. |
| `Away` | It is saved, but not in range. |
| `WPA2`, `WPA3` or another protection | There is another network with the same name, and each has its own row. `Saved WPA2` is the one that you joined before. `Open` beside it is another one, which anybody can set up. |

**Tab** opens a menu with Join or Disconnect, Forget, **Join a Hidden Network** for one that doesn't show its name, and Look
Again.

## Pair a Bluetooth Device

![Bluetooth Devices shows this device's name, whether others see it, Forget All Devices, and three devices.](../pictures/settings-devices.png)

This is how to pair headphones, a speaker or a keyboard:

1. In **Wireless**, turn **Bluetooth** on with **C**. Then open **Bluetooth Devices**.
2. Make the other device visible. Its manual calls this pairing mode.
3. Wait until it is in the list, select it and press **Enter**.
4. Answer the question, if there is one, such as whether both show the same number. It then shows `Connected`.

- **Let a phone or computer find this device:** Press **C** on **Visible to Others**. It lasts three minutes and ends when
  you leave this page.
- **Disconnect or forget one:** Select it and press **Tab**.
- **Start over:** Press **Enter** on **Forget All Devices**, and choose it again in the question. Every pairing here is gone, for Music and
  Keyboard too, and so are the devices in Keyboard's list. Then forget this device on your phone or computer as well, or it can't pair again.
- **Change the name that others see:** Press **Enter** on **This Device**.

For music from a phone, see [Music](6-apps/04-music.md). To type on another device, see [Keyboard](6-apps/09-keyboard.md).

## Airplane Mode

![Airplane Mode is on, Wi-Fi and Bluetooth are off, and a line says that caps and infrared can still send.](../pictures/settings-airplane.png)

**Airplane Mode** turns Wi-Fi and Bluetooth off, and nothing else. Both then show `Off`. The line `It comes back after Airplane
Mode.` stands at the ones that were on.

- **What it doesn't stop:** Caps, NFC and infrared can still send. [Messages](6-apps/15-messages.md) goes on behind Home, and can
  answer by itself.
- **Where nothing may send:** Turn it on, close Messages, and take the cap off. Or [turn the device off](3-home-screen.md#turn-off-or-restart).

Turning Wi-Fi or Bluetooth on ends Airplane Mode, and the other stays off.

## Set the Clock

The clock comes from the network. To set it by hand:

1. Open **Date and Time**, and press **Z** on **Set by Network**.
2. Press **Enter** on **Date and Time**.
3. Type the date as year-month-day, such as `2026-12-22`. **Tab** goes to the time, in 24 hours, such as `14:05`.
4. Press **Enter**.

For the time zone, open **Time Zone**, type a city and press **Enter**.

If Settings says `One Moment. Then press Enter again.`, or tells you about something else that you chose before, nothing is set yet. What you typed is kept, so press **Enter** again.

## Restart or Turn Off

**P** on Home is the short way. [Turn Off or Restart](3-home-screen.md#turn-off-or-restart) says when to use the power switch. In Settings:

1. Open **Power** and press **Enter** on **Restart** or **Turn Off**.
2. Choose it again in the question. **Cancel** is selected at first. Your apps save and close first, and a number counts down.
3. After Turn Off, wait until the screen is dark and the red light on the left side is off. Then slide the power switch off.

Some users need their password for this, such as a second one that you added. Settings asks for it on whichever of its pages you are by then. A number can show for a moment then, before Settings asks.

- **To change your mind,** choose **Cancel** in the question, or wait until Settings asks for the password and press **Esc** there. The device stays on.
- **Don't count on Esc while a number counts.** It can take back a password question that is about to come, but the screen doesn't show whether one is. When
  Linux has agreed, nothing stops it. After the password a new number counts, and Esc can't stop that one either.
- **If Settings says `No answer. It may still turn off.`,** or `restart`, keep the power switch on and wait two minutes before you try again or write something new. Settings says so on both rows until then.
- **If Settings says `Nothing was sent. Choose it again.`,** it left the screen right after your Enter, or while it checked your password, such as when the battery was empty. That Turn Off or Restart won't happen later. Choose it again if you still want it.
- **If Settings says `Not possible now. Use Power on Home.`,** hold Esc to go Home, press P, and choose it there. If Home can't do it either, save your work and type `sudo poweroff` or `sudo reboot` in Terminal, as the line below says, and your password if it asks.
- **If Settings says `The device is still on.`,** two minutes have passed since `One Moment...` and nothing has happened. Save your work and [try again](3-home-screen.md#when-it-doesnt-turn-off).
- **If a setting couldn't be saved before,** such as with `You may not save this.`, that message makes room for how the Turn Off or Restart went. It is back after your next key.

## Update the System

![Updates lists seven updates, with Update All in the first row.](../pictures/settings-updates.png)

1. Connect the charger. Updates can take long.
2. Open **Device**, then **Updates**, and press **Enter** to look for them.
3. Press **Enter** on **Update All** to install all of them, or on one package to update only that one.
4. Choose **Update** in the question. **Not Now** is selected at first.

Don't turn the device off until they have ended. You may leave Settings meanwhile. A newer Qubix OS comes as a package:
see [Update, Back Up and Recover](8-update-back-up-and-recover.md).

- **`The lists are old. R tries again.`** Some lists of packages couldn't be fetched, so newer updates can be missing. Check the network, then press
  **R**. You can still install what is listed.
- **`The package lists are old.`** Nothing is listed, but that doesn't mean that everything is up to date. Check the network, then press **Enter**.
- **`3 updates are held back.`**, or `Held Back` beside the number of updates: `apt` leaves these packages as they are, and names some of them here. Somebody holds them, or they need another change of the system first. Type
  `apt list --upgradable` in Terminal to see all of them.
- **To look once more,** press **R** in any list.
- **`The First 200 of 205 Updates`** The list has room for 200. **Update All** installs all of them.

## Choose the Output and the Microphone

![Output lists Automatic, Headphones and a screen at the HDMI port. Automatic is chosen and uses the headphones.](../pictures/settings-output.png)

1. Open **Sound**, then **Output** or **Input**. The page lists what is there now, and its line `Now` says what is in use.
2. Select one and press **Enter**. It acts at once. The two are apart: a new output never changes the microphone.

| Output | What It Does |
| --- | --- |
| **Automatic** | The sound goes to Bluetooth headphones, else to a USB device, else to the headphones in the jack, else to the speaker. |
| **Speaker** | It is the device's own. A plug in the jack always turns it off, so then this row is missing. |
| **Headphones** | They are in the jack. Without a plug this row is missing. |
| A Name | It is a device over Bluetooth or USB, or a screen at the HDMI port. |

| Input | What It Does |
| --- | --- |
| **Automatic** | It uses a microphone over Bluetooth or USB when there is one, else the built-in one. Earphones in the jack don't change it. |
| **Built-in Microphone** | It is the device's own, and works with a plug in too. |
| **Headset Microphone** | It is the one of a headset in the jack. Without a plug this row is missing. |
| A Name | It is a microphone over Bluetooth or USB. |

**A headset in the jack:** The device can't tell whether the plug has a microphone. So it stays with the built-in one until you choose **Headset Microphone**. If that
records only silence, your plug has none.

**What is away** says so in the list. Until it is back the sound takes what Automatic would, and your choice stays.

**An app of its own:** Messages and Recorder can have another output and another microphone, and Scope another microphone. Messages has the row **Audio** in Channels, and the other two have the key **A**.
`System Default` there means what you choose here.

Apps that aren't made for Qubix OS follow the output. They can still get the microphone of the plug when you plug something in while they record.

## Use the Device from a Computer

ADB is a program on your computer that copies files to the device and runs commands there.

1. Open **Wired** and press **C** on **ADB**.
2. Set the side switch to **Slave**, and connect the right USB-C port to the computer.
3. Type `adb devices` on the computer. It lists the device.

> [!IMPORTANT]
> **Connected through Wi-Fi or ADB?** Turning that off ends your connection. You then need the device's own keys to turn
> it on again.

## Quick Controls

![Row 3, Airplane, is being swapped. There are six rows, and two spares under a line.](../pictures/settings-order.png)

The group **Quick Controls** chooses which six are in [Quick Controls](3-home-screen.md#quick-controls), and in which order. Press the
numbers of two rows, **1** to **8**, to swap them. Rows 7 and 8 are spares. The same number twice cancels.

## All Settings

| Group | Setting | What It Does |
| --- | --- | --- |
| **Display** | Brightness | It goes from 10% to 100%, and shows how bright the screen is now. When the device starts straight into Qubix OS, it is the one that Qubix OS saved last, or 100% if nothing is saved yet. |
| | Screen Timeout | The screen turns off after 30 seconds, 1, 2 or 5 minutes, or never. It is 2 minutes at first. |
| | Theme | It sets the colours. Each theme is named after its main colour: `#56728B` is slate blue, and `#FF7E30` is orange. |
| **Sound** | Volume, Mute | The volume is 50% at first. |
| | Output, Input | See [Choose the Output and the Microphone](#choose-the-output-and-the-microphone). |
| **Wireless** | Wi-Fi, Bluetooth | They turn the two radios on and off. Bluetooth is off at first. |
| | Airplane Mode | See [Airplane Mode](#airplane-mode). |
| | Networks, Bluetooth Devices | See [Join a Wi-Fi Network](#join-a-wi-fi-network) and [Pair a Bluetooth Device](#pair-a-bluetooth-device). |
| **Wired** | Ethernet | It is the network over a cable. The side switch has to be on Host. |
| | ADB | See [Use the Device from a Computer](#use-the-device-from-a-computer). |
| **Keys** | Key Repeat | It lets a held key repeat, and is on at first. |
| | External Keyboards | See [Typing](4-typing.md#a-keyboard-over-usb-or-bluetooth). It is on at first. |
| **Power** | Battery | It shows the charge, state, time left, voltage, current, temperature and health. The charge is `Unknown` while the battery [doesn't answer](7-troubleshooting.md), or when Qubix OS can't tell which battery is the device's. Then the other rows can be missing. `...` means that the charger has just come or gone, and the value follows in a few seconds. When the battery gives only its charge, only the charge and the state show. |
| | EXT Power, Grove Power | They give 5 volts for a [cap](../glossary.md#on-the-device), a module on the connector of the device, and for the Grove port. Both are off again after a restart. |
| | Restart, Turn Off | See [Restart or Turn Off](#restart-or-turn-off). |
| **Date and Time** | Set by Network, Date and Time, Time Zone | See [Set the Clock](#set-the-clock). |
| **Quick Controls** | Eight Rows | See [Quick Controls](#quick-controls). |
| **Device** | About, Storage, Updates, Licences | They show what the device is, its free storage, updates, and the licences. |
| **Launcher** | Start With | It chooses which home screen starts with the device: **Z** for the stock launcher, **C** for Qubix. |
| | Stock Launcher | It goes back to the stock launcher now. Press Enter, then choose Open. Apps close. |

![Battery shows the charge, state, time left, voltage, current and temperature.](../pictures/settings-battery.png)

**Where they are saved:** `~/.config/qubix/settings.conf` has the brightness, theme and the like. Networks, Bluetooth
devices and the clock belong to Linux, so other programs see the same ones.

If a message appears, look in [Troubleshooting](7-troubleshooting.md).

**Next:** [The Apps](6-apps/README.md) · **Back:** [Using Qubix OS](README.md)

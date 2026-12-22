# When something goes wrong

Find what you see, and what to do about it. Messages are written as the screen shows them.

**On this page:** [installing and starting](#installing-and-starting) · [keys and screen](#keys-and-screen) ·
[apps](#apps) · [the password](#the-password) · [removing an app](#removing-an-app) · [Wi-Fi](#wi-fi) ·
[Bluetooth](#bluetooth) · [clock, updates and other settings](#clock-updates-and-other-settings) ·
[typing](#typing) · [one app](#problems-of-one-app)

## Installing and starting

| What you see | What to do |
| --- | --- |
| `No device on ADB.` | Set the side switch to **Slave**, use the right USB-C port and a data cable, and switch ADB on in the Settings of the device. `adb devices` must list it |
| `More than one device is on ADB` | Disconnect the others |
| `adb isn't on this computer's PATH` | Install ADB on the computer |
| `E: Unable to locate package` | `apt` needs a path to the file, such as `./qubix-os_0.1.0_arm64.deb` |
| There is no Qubix tile | Restart the device, or type `qubix launcher open qubix` over SSH |
| The device starts with the stock launcher | [Choose which one starts](install.md#choose-which-one-starts) |
| Qubix OS crashes | It starts again by itself. After four times within a minute the stock launcher comes back and becomes the one that starts. `qubix launcher status` says when that was |
| You want to know why it crashed | Type `journalctl --user -u qubix.service -e`, as your user |
| The screen stays empty or frozen | Type `qubix launcher set stock --now` over ADB or SSH. If that doesn't help, restart the device |
| Wi-Fi got worse after the installation | Restart the device once. To go without the changed Wi-Fi settings, delete the file in `/usr/lib/firmware/updates/brcm` with `sudo` and restart. The next update of Qubix OS brings it back |
| `qubix: nobody is logged in on this device.` | The command ran before your user was logged in. Wait until the device has started |
| `qubix: there is no stock launcher on this device.` | Its package, `applaunch`, isn't installed. Qubix OS is the only launcher then |

## Keys and screen

| What you see | What to do |
| --- | --- |
| The screen is dark | Press a key. The first one only turns the screen on. If that doesn't help, make it brighter with Fn+I |
| The lock screen says `tab, then enter` | Tap Tab, then press Enter |
| Letters come out as capitals or symbols | Shift, Sym or Fn is locked. Tap it once |
| Nothing happens after holding Esc or Tab | Hold it until the notice has counted down, 3 seconds |
| F, X, Z and C type letters instead of moving | Hold Fn with them |
| `Battery at 10%. Connect the charger` | Connect it, or save your work. Qubix OS doesn't turn the device off by itself |
| `Can't save a screenshot` | See whether the storage is full: Settings, Device, Storage |
| No sound | Press Fn+A in case it is muted, and Fn+D for louder |

## Apps

| What you see | What to do |
| --- | --- |
| An app isn't on Home | Press A for [All apps](home.md#all-apps). Tap Tab on it and choose Add to Home |
| `nothing has this in its name` | Search found nothing. Type fewer letters |
| An app has closed by itself | Up to [eight apps stay open](home.md#switch-between-apps). An official app closes when you open another one |
| `X can't start` | The program of the app didn't start. If you installed it, remove it and install it again |
| `X ended: exit 1` or `X ended: signal 9` | The app stopped with an error. Open it again. For an official app, see [official apps](apps/official-apps.md) |

## The password

[How the prompt works](first-steps.md#when-qubix-asks-for-your-password).

| What you see | What to do |
| --- | --- |
| `Wrong password. 2 tries left.` | Type it again. Ctrl+P shows what you typed |
| `Too many wrong passwords.` | Start again with what you wanted to do |
| `Too many wrong passwords. The account is locked for a while.` | Wait, then try again |
| `Type it again.` | You left the app while you typed. Start over |
| `This user may not use sudo.` | Your user isn't an administrator of the device. Use one that is |
| `This system has no sudo.` | Qubix OS uses the program `sudo` for changes to the system, and it isn't installed |
| A letter such as `ü` can't be typed | The prompt takes only the letters, digits and signs of a US keyboard |

## Removing an app

After most of these the screen also says `So nothing was removed.`

| What you see | What to do |
| --- | --- |
| The menu has no Remove | The app is part of Qubix OS, the stock launcher or the system. Hide it instead |
| `Other packages would go with it.`, `It is part of the stock launcher.` or `The system needs this package.` | It can't be removed on its own. Hide it instead |
| `A file of the app was changed.` or `The copy didn't work.` | Qubix OS couldn't keep a good copy, so it left the app alone |
| `apt is still working on it.` | Wait until it has ended |

## Wi-Fi

These are in Settings, Wireless, Networks. See [Join a Wi-Fi network](settings.md#join-a-wi-fi-network).

| What you see | What to do |
| --- | --- |
| `No networks` | Turn Wi-Fi on, then press Tab and choose Look again |
| `Wi-Fi is off.` | Turn it on in Wireless. Airplane mode turns it off too |
| `The password doesn't fit.` | Type it again. It has at least 8 characters |
| `It isn't in range.` | Go nearer to the router |
| `It gives this device no address.` or `It doesn't answer.` | Try again. If it stays, the fault may be in the router |
| `It needs a user name: use nmcli in Terminal.` | A network as in offices. Settings can't join it |
| `Its protection, WEP, is too old.` | Set the router to a newer protection |

## Bluetooth

These are in Settings, Wireless, Bluetooth devices. See [Pair a Bluetooth device](settings.md#pair-a-bluetooth-device).

| What you see | What to do |
| --- | --- |
| `Bluetooth is off` | Go back and turn it on with C |
| A device isn't in the list | Make it visible, or switch on its pairing mode |
| A phone or computer doesn't find this device | Press C on Visible to others and stay on the page. It ends after three minutes, or when you leave |
| An iPhone doesn't list the keyboard | If the iPhone already plays music here, forget this device in its Bluetooth settings. Then pair Keyboard first, and Music after it. We don't know yet whether this always helps. [Keyboard](apps/keyboard.md) works with a Mac |
| `The code didn't fit.` or `Pairing was stopped.` | Pair again, and compare the numbers on both screens |
| `The other device said no.` | Allow it on the other device, then pair again |
| `The other device didn't answer.` or `It doesn't answer. Is it on?` | Turn it on and bring it near |
| `It has nothing that works here.` | Qubix OS has no use for this kind of device |
| `Something else is on its way.` | Wait until the other work has ended |
| `BlueZ isn't running` | The system's Bluetooth program has stopped. Restart the device |
| Music from a phone breaks off | Restart the device once after installing Qubix OS |

## Clock, updates and other settings

| What you see | What to do |
| --- | --- |
| `Turn off Set by network first` | The clock comes from the network. [Set the clock](settings.md#set-the-clock) says how to do it by hand |
| `Such as 2026-12-22 and 14:05` | The date or the time isn't written in this way |
| Ethernet shows `No cable` or `None here` | Set the side switch to Host and connect the adapter and its cable |
| `An update is running` | Keep the device on until it has ended |
| `Another apt is running.` | Another program installs something. Wait, then try again |
| `Can't fetch the packages it needs.` | Check the network, then try again |
| `An earlier install was interrupted.` | Type `sudo dpkg --configure -a` in Terminal |
| `The disk is full.` or `Not saved: the disk is full` | Delete files you don't need. Settings, Device, Storage shows the free space |
| `Not saved: the disk is read-only` or `Not saved: no permission` | Settings can't write to `~/.config/qubix`. Your user has to be able to write there |
| `It took too long` | Try again |
| `The program for this is missing` | A recommended program isn't installed. [Install Qubix OS again](install.md#install) without `--no-install-recommends` |
| EXT power or Grove power is off again | They turn off with every restart. Turn them on in Settings, Power |

## Typing

| What you see | What to do |
| --- | --- |
| A notice about a small dictionary and Rime | Chinese works. For whole sentences, [install Rime](typing.md#whole-sentences). Enter closes the notice, and it comes once |
| Rime doesn't give sentences | Type `/usr/lib/qubix/qubix-pinyin --check` in Terminal. It says what is missing |
| Ctrl+Space doesn't switch the language | Finish the word first. Password fields type English only |
| A USB keyboard does nothing | Set the side switch to Host. In Settings, Keys, External keyboards has to be on |
| It types the wrong symbols | Only the US layout works so far |

## Problems of one app

| Problem | Page |
| --- | --- |
| no sound, missing programs, music from a phone | [Music](apps/music.md) |
| pairing, USB, a computer that doesn't get the keys | [Keyboard](apps/keyboard.md) |
| `Waiting for a fix`, `No GPS.` | [GPS](apps/gps.md) |
| a message that isn't sent | [Messages](apps/messages.md) |
| `Old data`, `Clock is behind` | [Satellites](apps/satellites.md) |
| the USB receiver isn't found | [Radio](apps/radio.md), [Aircraft](apps/aircraft.md) |
| a tag, or the NFC cap | [NFC](apps/nfc.md) |
| `No store is set.`, an app that doesn't install | [Store](apps/store.md) |
| an app from the catalogue of M5Stack | [Official apps](apps/official-apps.md) |
| any other app | [The apps](apps/README.md) |

Next: [Words we use](../words.md) · Back to [Use Qubix OS](README.md)

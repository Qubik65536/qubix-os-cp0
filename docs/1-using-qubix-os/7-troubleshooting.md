# Troubleshooting

This page says what to do about what you see. Messages are written as the screen shows them.

**On this page:** [Installing and Starting](#installing-and-starting) · [Keys and Screen](#keys-and-screen) ·
[Apps](#apps) · [The Password](#the-password) · [Removing an App](#removing-an-app) · [Wi-Fi](#wi-fi) ·
[Bluetooth](#bluetooth) · [Clock, Updates and Other Settings](#clock-updates-and-other-settings) ·
[Typing](#typing) · [Problems of One App](#problems-of-one-app)

## Installing and Starting

| What You See | What to Do |
| --- | --- |
| `There is no device on ADB.` | Set the side switch to **Slave**, use the right USB-C port and a data cable, and switch ADB on in the Settings of the device. `adb devices` must list it. |
| `More than one device is on ADB` | Disconnect the others. |
| `adb isn't on this computer's PATH` | Install ADB on the computer. |
| `E: Unable to locate package` | `apt` needs a path to the file, such as `./qubix-os_0.1.3_arm64.deb`. |
| There is no Qubix tile. | Restart the device, or type `qubix launcher open qubix` over SSH. |
| The device starts with the stock launcher. | [Choose which one starts](1-install.md#choose-which-one-starts). |
| `A test copy of Qubix OS runs, so the package stays` | Type `./qubix stop` on the computer that sent the test copy, or restart the device. Then [remove Qubix OS](1-install.md#remove) again. |
| `It can't be known whether a test copy has the screen` | The program `pgrep` is missing or fails, so no launcher opens. Type `sudo apt install --reinstall procps`, and try again. |
| Qubix OS crashes. | It starts again by itself. After four times within a minute the stock launcher comes back and becomes the one that starts. `qubix launcher status` says when that was. |
| Qubix OS got worse with an update, or an update was interrupted. | See [Recover](8-update-back-up-and-recover.md#recover). |
| You want to know why it crashed. | Type `journalctl --user -u qubix.service -e`, as your user. |
| The screen stays empty or frozen. | Type `qubix launcher set stock --now` over ADB or SSH. If that doesn't help, restart the device. |
| Wi-Fi got worse after the installation. | Restart the device once. To go without the changed Wi-Fi settings, delete the file in `/usr/lib/firmware/updates/brcm` with `sudo` and restart. The next update of Qubix OS brings it back. |
| `qubix: Nobody is logged in on this device.` | The command ran before your user was logged in. Wait until the device has started. |
| `qubix: There is no stock launcher on this device.` | Its package, `applaunch`, isn't installed. Qubix OS is the only launcher then. |

## Keys and Screen

| What You See | What to Do |
| --- | --- |
| The screen is dark. | Press a key. The first one only turns the screen on. If that doesn't help, make it brighter with Fn+I. |
| The Lock Screen says `Tab, Then Enter`. | Tap Tab, then press Enter. |
| Letters come out as capitals or symbols. | Shift, Sym or Fn is locked. Tap it once. |
| Nothing happens after holding Esc or Tab. | Hold it until the notice has counted down, 3 seconds. |
| F, X, Z and C type letters instead of moving. | Hold Fn with them. |
| `Connect the charger.` or `Off in 15 s.` | The battery is at 20% or less. Connect the charger, or save your work. At 3% the device turns off by itself. See [When the Battery Is Low](2-first-steps.md#when-the-battery-is-low). |
| `--%` | The battery doesn't answer. Restart the device. Until the charge is back, no new warning comes and the device doesn't turn off by itself, so keep the charger connected. |
| The device turned off by itself. | The battery was at 3% or less. Connect the charger. Wait until the screen is dark and the red light on the left side is off. A charging light may stay on. Then slide the power switch off, and on again. If the screen stays lit, see [When It Doesn't Turn Off](3-home-screen.md#when-it-doesnt-turn-off). |
| `The screenshot wasn't saved.` | See whether the storage is full: Settings, Device, Storage. |
| There is no sound. | Press Fn+A in case it is muted, and Fn+D for louder. Then look at Settings, Sound, [Output](5-settings.md#choose-the-output-and-the-microphone): the line `Now` says where the sound goes. |
| The speaker is silent with a plug in the jack. | The device turns it off, and no setting changes that. Pull the plug out. |
| Recordings are silent, or nobody hears you. | Open Settings, Sound, Input and choose **Built-in Microphone**. Many earphones have no microphone. Messages and Recorder can have a choice of their own, under Audio. |
| The microphone of your headset isn't used. | Plug it in and choose **Headset Microphone** in Settings, Sound, Input. The device can't see by itself whether a plug has one. |
| An output or a microphone says `Away`. | It isn't connected. Something else is used meanwhile, and it comes back by itself. |
| `PipeWire didn't take the change.` | The device went away just then, or the sound service has just started. Press Enter again. |
| `PipeWire doesn't answer.` | It is the sound service. Wait half a minute after the start. If that doesn't help, restart the device. |

## Apps

| What You See | What to Do |
| --- | --- |
| An app isn't on Home. | Press A for [All Apps](3-home-screen.md#all-apps). Tap Tab on it and choose Add to Home. |
| `Nothing has this in its name.` | Search found nothing. Type fewer letters. |
| An app doesn't react any more. | Press [Alt+F4](3-home-screen.md#end-a-frozen-app): hold Alt and Fn, and press 4. |
| An app has closed by itself. | Up to [eight apps stay open](3-home-screen.md#switch-between-apps). An official app closes when you open another one. |
| `X can't start.` | The program of the app didn't start. Your other apps stay open. Close some of them and try again. If you installed the app and it still doesn't start, remove it and install it again. |
| `The system is busy. Close some apps.` | There was no room for a download, a copy or another long task, and nothing changed. Close some apps with Fn+Tab, then try again. |
| `X ended with exit 1.` or `X ended with signal 9.` | The app stopped with an error. Open it again. For an official app, see [Official Apps](6-apps/08-official-apps.md). |

## The Password

[First Steps](2-first-steps.md#when-qubix-asks-for-your-password) explains how the prompt works.

| What You See | What to Do |
| --- | --- |
| `Wrong password. 2 tries left.` | Type it again. Ctrl+P shows what you typed. |
| `Too many wrong passwords.` | Start again with what you wanted to do. |
| `Too many wrong passwords. The account is locked for a while.` | Wait, then try again. |
| `Type it again.` | You left the app while you typed. Start over. |
| `This user may not use sudo.` | Your user isn't an administrator of the device. Use one that is. |
| `This system has no sudo.` | Qubix OS uses the program `sudo` for changes to the system, and it isn't installed. |
| A letter such as `ü` can't be typed. | The prompt takes only the letters, digits and signs of a US keyboard. |

## Removing an App

After most of these the screen also says that nothing was removed.

| What You See | What to Do |
| --- | --- |
| The menu has no Remove. | The app is part of Qubix OS, the stock launcher or the system. Hide it instead. |
| `Other packages would go with it.`, `It is part of the stock launcher.` or `The system needs this package.` | It can't be removed on its own. Hide it instead. |
| `A file of the app was changed.` or `The copy didn't work.` | Qubix OS couldn't keep a good copy, so it left the app alone. |
| `apt is still working on it.` | Wait until it has ended. |

## Wi-Fi

These are in Settings, Wireless, Networks. See [Join a Wi-Fi Network](5-settings.md#join-a-wi-fi-network).

| What You See | What to Do |
| --- | --- |
| `No networks were found.` | Turn Wi-Fi on, then press Tab and choose Look Again. |
| `Wi-Fi is off.` | Turn it on in Wireless. Airplane Mode turns it off too. |
| `The password doesn't fit.` | Type it again. It has at least 8 characters. |
| `It isn't in range.` | Go nearer to the router. |
| `Cafe isn't in range.`, or another name | The network that you chose has gone. One with the same name and another protection isn't the same, so it wasn't joined. |
| `It gives this device no address.` or `It doesn't answer.` | Try again. If it stays, the fault may be in the router. |
| `It needs a user name: use nmcli in Terminal.` | It is a network as in offices. Settings can't join it. |
| `Its protection, WEP, is too old.` | Set the router to a newer protection. |

## Bluetooth

These are in Settings, Wireless, Bluetooth Devices. See [Pair a Bluetooth Device](5-settings.md#pair-a-bluetooth-device).

| What You See | What to Do |
| --- | --- |
| `Bluetooth is off.` | Go back and turn it on with C. |
| A device isn't in the list. | Make it visible, or switch on its pairing mode. |
| A phone or computer doesn't find this device. | Press C on Visible to Others and stay on the page. It ends after three minutes, or when you leave. |
| An iPhone doesn't list the keyboard. | If the iPhone already plays music here, forget this device in its Bluetooth settings. Then pair Keyboard first, and Music after it. We don't know yet whether this always helps. [Keyboard](6-apps/09-keyboard.md) works with a Mac. |
| `The code didn't fit.` or `Pairing was stopped.` | Pair again, and compare the numbers on both screens. |
| `The other device said no.` | Allow it on the other device, then pair again. |
| `The other device didn't answer.` or `It doesn't answer. Is it on?` | Turn it on and bring it near. |
| `It has nothing that works here.` | Qubix OS has no use for this kind of device. |
| `Something else is on its way.` | Wait until the other work has ended. |
| `BlueZ isn't running.` | The system's Bluetooth program has stopped. Restart the device. |
| Music from a phone breaks off. | Restart the device once after installing Qubix OS. |

## Clock, Updates and Other Settings

| What You See | What to Do |
| --- | --- |
| `Turn off Set by Network first.` | The clock comes from the network. [Set the Clock](5-settings.md#set-the-clock) says how to do it by hand. |
| `Type it like 2026-12-22 and 14:05.` | The date or the time isn't written in this way. |
| Ethernet shows `No Cable` or `None Here`. | Set the side switch to Host and connect the adapter and its cable. |
| `An update is running.` | Keep the device on until it has ended. |
| `Another apt is running.` | Another program installs something. Wait, then try again. |
| `Can't fetch the packages it needs.` | Check the network, then try again. |
| `An earlier install was interrupted.` | Type `sudo dpkg --configure -a` in Terminal. |
| `The disk is full.` or `The disk is full, so it isn't saved.` | Delete files you don't need. Settings, Device, Storage shows the free space. |
| `The settings file can't be read.` | It is still there, and nothing is written over it. Until then changes last only until you close Settings. Repair `~/.config/qubix/settings.conf`, such as its permissions. The next change is then saved, and nothing else in the file is lost. |
| `Brightness couldn't be changed.`, or another name | The device refused, and kept what it had. Try again. If it stays, restart the device. |
| `The read-only disk can't save this.` or `You may not save this.` | Settings can't write to `~/.config/qubix`. Your user has to be able to write there. |
| `It took too long.` | Try again. |
| `No answer. It may still turn off.` or `restart` | Wait two minutes before you write something new or try again. The device can still turn off or restart by itself. It isn't off yet, so leave the power switch on. |
| `Wait. The last try is still ending.` | The device is still busy with the last Turn Off or Restart. Wait until the number has gone, two minutes at most, and try again. |
| `Nothing was sent. Choose it again.` | Settings left the screen right after you chose Turn Off or Restart, or while it checked your password. The device stays on, and nothing happens later by itself. Choose it again if you still want it. |
| `Not possible now. Use Power on Home.` | Settings can't turn off or restart the device at the moment. Hold Esc to go Home, press P, and choose it there. If Home can't do it either, save your work and type `sudo poweroff` or `sudo reboot` in Terminal, and your password if it asks. |
| `The device is still on.` | Linux agreed to turn off or restart, and it hasn't happened after two minutes. The device works on. Save your work and try again. [When It Doesn't Turn Off](3-home-screen.md#when-it-doesnt-turn-off) says when to use the power switch. |
| `Linux refused, and didn't say why.` | The device stays on. Do what Home says below it. You can always save your work and type `sudo poweroff` or `sudo reboot` in Terminal. |
| `The program for this is missing.` | A recommended program isn't installed. [Install Qubix OS again](1-install.md#install) without `--no-install-recommends`. |
| EXT Power or Grove Power is off again. | They turn off with every restart. Turn them on in Settings, Power. |

## Typing

| What You See | What to Do |
| --- | --- |
| A notice says that Rime is missing. | Chinese works, but only word by word. Type the command of the notice in Terminal for whole sentences. Enter closes the notice, and it comes once. |
| `qubix rime-ice install` fails. | It says why, and the dictionary from before goes on. Most often the internet is missing. You can also [use a file](4-typing.md#with-a-computer). |
| Rime doesn't give sentences. | Type `/usr/lib/qubix/qubix-pinyin --check` in Terminal. It says what is missing. |
| Ctrl+Space doesn't switch the language. | Finish the word first. Password fields type English only. |
| A USB keyboard does nothing. | Set the side switch to Host. In Settings, Keys, External Keyboards has to be on. |
| It types the wrong symbols. | Only the US layout works so far. |

## Problems of One App

| Problem | Page |
| --- | --- |
| There is no sound, a program is missing, or music from a phone doesn't work. | [Music](6-apps/04-music.md) |
| Pairing or USB doesn't work, or a computer doesn't get the keys. | [Keyboard](6-apps/09-keyboard.md) |
| The screen says `Waiting for a Fix` or `No data. Is it on?` | [GPS](6-apps/11-gps.md) |
| A message isn't sent. | [Messages](6-apps/15-messages.md) |
| The screen says `Old Data` or `Clock Is Behind`. | [Satellites](6-apps/12-satellites.md) |
| The USB receiver isn't found. | [Radio](6-apps/14-radio.md), [Aircraft](6-apps/13-aircraft.md) |
| A tag or the NFC cap doesn't work. | [NFC](6-apps/17-nfc.md) |
| The screen says `No store is set.`, or an app doesn't install. | [Store](6-apps/07-store.md) |
| An app from the catalogue of M5Stack has a problem. | [Official Apps](6-apps/08-official-apps.md) |
| Any other app has a problem. | [The Apps](6-apps/README.md) |

**Next:** [Update, Back Up and Recover](8-update-back-up-and-recover.md) · **Back:** [Using Qubix OS](README.md)

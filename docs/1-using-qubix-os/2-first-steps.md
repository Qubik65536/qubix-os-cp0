# First Steps

This is a walk for your first ten minutes with Qubix OS, then the keys that work everywhere. Qubix OS has to be on
the device: see [Install Qubix OS](1-install.md). To open it, choose the **Qubix** tile on the device.

## The First Start

1. The screen says `Say hi to Qubix.`. Type `hi` and press **Enter**.
2. Five short lessons teach the keys. Press what the screen shows. **Backspace** goes a step back, and **Enter**
   goes on after each lesson.
3. Home appears and asks `Take the launcher tour?` Press **Enter** for the tour or **Esc** for later. The tour has
   seven more lessons about the keys and 24 small tasks.
4. Before each task the tour says what it changes on your device. **Enter** starts it, and **C** skips it. Most tasks change
   nothing: their apps work with samples, so no radio sends and your files stay as they are. After the two tasks that change a
   setting, **Z** puts it back.

![The greeting says: Say hi to Qubix. The letter h is typed, and i is next.](../pictures/walkthrough-greeting.png)

**In a hurry?** Esc at the greeting goes straight to Home. In a lesson, **0** skips the rest.

**To see them again,** press Space on Home, type `tour` or `guide`, and press Enter.

## Look Around

The device has no arrow keys. **F, X, Z and C** are up, down, left and right, as printed on them in orange.

1. On Home, press **C** and **Z**. The selected tile changes.
2. Select **Settings** and press **Enter**. Settings opens.
3. Press **Enter** again. The first group opens, Display.
4. Press **Esc**. You are back at the groups. Press Esc again, and Settings closes.
5. Press **Space**, type `volume` and press **Enter**. Search opens that setting.
6. Hold **Esc**. A notice counts down, and after three seconds you are on Home. Settings is still open.
7. Press **Fn+Tab**. The [App Switcher](3-home-screen.md#switch-between-apps) shows the open apps. Press Enter to go back
   into Settings.

![Esc is held on Home. A notice says Hold to Go Home, 2 s, with a bar filled halfway.](../pictures/hold.png)

The bar at the **top** shows the name of the screen, the Wi-Fi signal, the time and the battery. A bolt beside the
battery means that the charger is connected. The bar at the **bottom** names the most useful keys.

## Keys That Work Everywhere

| Key | What It Does |
| --- | --- |
| **F X Z C** | Move up, down, left or right. Where you type text, hold **Fn** with them. |
| **Enter** | Open or confirm. |
| **Esc** | Go back. On an app's first screen it closes the app. |
| **Esc**, Held for 3 Seconds | Go Home. The app stays open. |
| **Tab**, Held for 3 Seconds | [Lock the screen](3-home-screen.md#lock-the-screen). |
| **Fn+Tab** | Open the App Switcher. |
| **Alt+F4** | [End the app](3-home-screen.md#end-a-frozen-app), also when it has frozen. F4 is **Fn+4**, so hold Alt and Fn, and press 4. |
| **Fn+H** | Open the help. |
| **Fn+J** | Save a picture of the screen. |
| **Fn+A** · **Fn+S** · **Fn+D** | Mute the sound, make it quieter, or make it louder. |
| **Fn+U** · **Fn+I** | Make the screen darker or brighter. |

- **Holding Esc or Tab:** Let go before the notice ends, and nothing happens.
- In the Keyboard app, the three sound keys and Alt+F4 go to the connected computer.
- In an [official app](6-apps/08-official-apps.md), one that wasn't made for Qubix OS, holding Esc closes the app.

### Help

**Fn+H** lists every key of the screen you are on, also those that the bar at the bottom has no room for. F and X
scroll. Esc or Fn+H closes it.

![The help of Home shows its keys as badges, with what each does beside them.](../pictures/help.png)

### Pictures of the Screen

**Fn+J** saves what you see as a PNG file in `~/screenshots`, named by date and time, and says
`Saved in screenshots.` Over an official app the screen blinks instead. [Files](6-apps/01-files.md#look-at-pictures) shows it.

### When the Screen Turns Off

It turns off when you press no key for two minutes. What is open goes on, such as music. The first key only turns the
screen on and does nothing else. Change the time in Settings, Display, **Screen Timeout**. In Camera the screen stays
on.

### When the Battery Is Low

| Battery | What You See |
| --- | --- |
| 20% or Less | The number at the top turns to the bright colour of the theme. |
| 20% to 6% | A box says once how much is left. Press Enter to close it. Typing does nothing until then. |
| 5% | Only the number shows. |
| 4% | `Connect the charger.` stands in place of the title until you do. |
| 3% or Less | The top of the screen counts down from 15 seconds. Then the device turns off by itself. Your apps save first. You can still type and answer questions until then. |

![At 3%, the top of Home says that the device is off in 12 seconds, and to connect the charger.](../pictures/battery-count.png)

Connect the charger to stop the countdown. No key stops it. If the battery is still low when you disconnect the charger, the box or the
countdown comes again.

While the box is there, holding Esc still goes Home and holding Tab still locks. Fn+Tab, Alt+F4 and the orange keys for sound and light work too.

`--%` at the top means that the battery doesn't answer. Qubix OS then gives no new warning and doesn't turn the device off by itself. A countdown stops too, but that doesn't mean that the battery is
better: connect the charger. When the battery answers again with 3% or less, the countdown starts over. A box that was open stays, with the last charge that was
known. [Troubleshooting](7-troubleshooting.md) says what to do.

## When Qubix Asks for Your Password

Some things change the system itself: installing or removing an official app, some of [Settings](5-settings.md) such as
the clock and updates, Keyboard over USB, and setting up the NFC cap. They need the password of your user, the one
you log in with.

![Keyboard over USB needs your password. The screen shows the account sample and a field with eight dots.](../pictures/keyboard-password.png)

1. Type the password. You see a dot for each character. **Ctrl+P** shows what you typed, and hides it again.
2. Press **Enter**. Esc cancels, and nothing changes.

You have three tries. If you leave the app while you type, you start over. For 15 minutes after the right password
nothing asks again. This counts for all your programs, not only for this app. To end it sooner, type `sudo -k` in
Terminal.

- **Only type it after you chose one of these things yourself.**
- Qubix OS gives the password to `sudo`, the system's own program for this, and doesn't keep it.
- The keys of the device type only the letters, digits and signs of a US keyboard. A password with others, such as
  `ü`, can't be typed here.
- The App Switcher shows no picture of an app that you left while its prompt held a password.

[Troubleshooting](7-troubleshooting.md#the-password) explains the messages.

## Where Your Files Are

`~` is your home folder, such as `/home/ada`. The [Files](6-apps/01-files.md) app shows it.

| Folder or File | What Is in It |
| --- | --- |
| `~/Music` | It has your songs. |
| `~/photos` | It has the photos from Camera. |
| `~/screenshots` | It has the pictures of the screen. |
| `~/recordings` | It has what Recorder recorded. |
| `~/notes.md` | It is the first file of Editor. |
| `~/python` `~/ocaml` `~/rust` `~/golang` | They have your programs. |
| `~/tracks` | It has the tracks of GPS. |
| `~/sub-ghz` | It has the readings of Listener. |
| `~/tracker` | It has the loop of Tracker. |
| `~/.config/qubix` | It has your settings. |
| `~/.local/share/qubix` | It has the installed apps. |
| `~/.local/state/qubix` | It has what apps remember, such as unsaved work of Editor. |

To copy photos to your computer over USB, type this on the computer, with the name of your own user. It needs
[ADB](../glossary.md#on-the-device), a program that reaches the device over USB, and it has to be
[turned on](5-settings.md#use-the-device-from-a-computer).

```sh
adb pull /home/ada/photos
```

**Next:** [Home Screen, Search and Quick Controls](3-home-screen.md) · **Back:** [Using Qubix OS](README.md)

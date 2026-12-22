# First Steps

This is a walk for your first ten minutes with Qubix OS, then the keys that work everywhere. Qubix OS has to be on
the device: see [Installing](1-install.md). To open it, choose the **Qubix** tile on the device.

## The First Start

1. The screen says `Say hi to Qubix`. Type `hi` and press **Enter**.
2. Five short lessons teach the keys. Press what the screen shows. **Backspace** goes a step back, and **Enter**
   goes on after each lesson.
3. Home appears and asks `Take the launcher tour?` Press **Enter** for the tour or **Esc** for later. The tour has
   seven more lessons about the keys and 24 small tasks.

![The greeting: Say hi to Qubix, with h typed and i next](../pictures/walkthrough-greeting.png)

**In a hurry?** Esc at the greeting goes straight to Home. In a lesson, **0** skips the rest.

**To see them again,** press Space on Home, type `tour` or `guide`, and press Enter.

## Look Around

The device has no arrow keys. **F, X, Z and C** are up, down, left and right, as printed on them in orange.

1. On Home, press **C** and **Z**. The selected tile changes.
2. Select **settings** and press **Enter**. Settings opens.
3. Press **Enter** again. The first group opens, Display.
4. Press **Esc**. You are back at the groups. Press Esc again, and Settings closes.
5. Press **Space**, type `volume` and press **Enter**. Search opens that setting.
6. Hold **Esc**. A notice counts down, and after three seconds you are on Home. Settings is still open.
7. Press **Fn+Tab**. The [app switcher](3-home-screen.md#switch-between-apps) shows the open apps. Press Enter to go back
   into Settings.

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](../pictures/hold.png)

The bar at the **top** shows the name of the screen, the Wi-Fi signal, the time and the battery. A bolt beside the
battery means that the charger is connected. The bar at the **bottom** names the most useful keys.

## Keys That Work Everywhere

| Key | What It Does |
| --- | --- |
| **F X Z C** | Up, down, left, right. Where you type text, hold **Fn** with them. |
| **Enter** | Open or confirm. |
| **Esc** | Go back. On an app's first screen it closes the app. |
| **Esc**, Held for 3 Seconds | Go Home. The app stays open. |
| **Tab**, Held for 3 Seconds | [lock the screen](3-home-screen.md#lock-the-screen) |
| **Fn+Tab** | The app switcher. |
| **Fn+H** | Help |
| **Fn+J** | Save a picture of the screen. |
| **Fn+A** · **Fn+S** · **Fn+D** | Mute · quieter · louder. |
| **Fn+U** · **Fn+I** | Darker · Brighter |

- **Holding Esc or Tab:** let go before the notice ends, and nothing happens.
- In the Keyboard app, the three sound keys go to the connected computer.
- In an [official app](6-apps/08-official-apps.md), one that wasn't made for Qubix OS, holding Esc closes the app.

### Help

**Fn+H** lists every key of the screen you are on, also those that the bar at the bottom has no room for. F and X
scroll. Esc or Fn+H closes it.

![The help of Home: its keys as badges, with what each does beside them](../pictures/help.png)

### Pictures of the Screen

**Fn+J** saves what you see as a PNG file in `~/screenshots`, named by date and time, and says
`Saved in screenshots`. Over an official app the screen blinks instead.

### When the Screen Turns Off

It turns off when you press no key for two minutes. What is open goes on, such as music. The first key only turns the
screen on and does nothing else. Change the time in Settings, Display, **Screen timeout**. In Camera the screen stays
on.

### When the Battery Is Low

At 10% and at 5% a notice says `Battery at 10%. Connect the charger`, or 5%. The number at the top turns to the
bright colour of the theme. Qubix OS doesn't turn the device off by itself, so save your work.

## When Qubix Asks for Your Password

Some things change the system itself: installing or removing an official app, some of [Settings](5-settings.md) such as
the clock and updates, Keyboard over USB, and setting up the NFC cap. They need the password of your user, the one
you log in with.

![Keyboard over USB needs your password: account sample, a field with eight dots](../pictures/keyboard-password.png)

1. Type the password. You see a dot for each character. **Ctrl+P** shows what you typed, and hides it again.
2. Press **Enter**. Esc cancels, and nothing changes.

You have three tries. If you leave the app while you type, you start over. For 15 minutes after the right password
nothing asks again. This counts for all your programs, not only for this app. To end it sooner, type `sudo -k` in
Terminal.

- **Only type it after you chose one of these things yourself.**
- Qubix OS gives the password to `sudo`, the system's own program for this, and doesn't keep it.
- The keys of the device type only the letters, digits and signs of a US keyboard. A password with others, such as
  `ü`, can't be typed here.
- The app switcher shows no picture of an app that you left while its prompt held a password.

[Problems](7-troubleshooting.md#the-password) explains the messages.

## Where Your Files Are

`~` is your home folder, such as `/home/ada`. The [Files](6-apps/01-files.md) app shows it.

| Folder or File | What Is in It |
| --- | --- |
| `~/Music` | Your Songs |
| `~/photos` | Photos from Camera. |
| `~/screenshots` | Pictures of the screen. |
| `~/recordings` | What Recorder recorded. |
| `~/notes.md` | The first file of Editor. |
| `~/python` `~/ocaml` `~/rust` `~/golang` | Your Programs |
| `~/tracks` | Tracks of GPS. |
| `~/sub-ghz` | Readings of Listener. |
| `~/tracker` | The loop of Tracker. |
| `~/.config/qubix` | Settings |
| `~/.local/share/qubix` | Installed Apps |
| `~/.local/state/qubix` | What apps remember, such as unsaved work of Editor. |

To copy photos to your computer over USB, type this on the computer, with the name of your own user. It needs
[ADB](../glossary.md#on-the-device), a program that reaches the device over USB, and it has to be
[turned on](5-settings.md#use-the-device-from-a-computer).

```sh
adb pull /home/ada/photos
```

**Next:** [Home Screen, Search and Quick Controls](3-home-screen.md) · **Back:** [Using Qubix OS](README.md)

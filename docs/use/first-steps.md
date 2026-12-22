# First steps

This is a walk for your first ten minutes with Qubix OS, then the keys that work everywhere. Qubix OS has to be on
the device: see [Installing](install.md). To open it, choose the **Qubix** tile on the device.

## The first start

1. The screen says `Say hi to Qubix`. Type `hi` and press **Enter**.
2. Five short lessons teach the keys. Press what the screen shows. **Backspace** goes a step back, and **Enter**
   goes on after each lesson.
3. Home appears and asks `Take the launcher tour?` Press **Enter** for the tour or **Esc** for later. The tour has
   seven more lessons about the keys and 24 small tasks.

![The greeting: Say hi to Qubix, with h typed and i next](../pictures/walkthrough-greeting.png)

**In a hurry?** Esc at the greeting goes straight to Home. In a lesson, **0** skips the rest.

**To see them again,** press Space on Home, type `tour` or `guide`, and press Enter.

## Look around

The device has no arrow keys. **F, X, Z and C** are up, down, left and right, as printed on them in orange.

1. On Home, press **C** and **Z**. The selected tile changes.
2. Select **settings** and press **Enter**. Settings opens.
3. Press **Enter** again. The first group opens, Display.
4. Press **Esc**. You are back at the groups. Press Esc again, and Settings closes.
5. Press **Space**, type `volume` and press **Enter**. Search opens that setting.
6. Hold **Esc**. A notice counts down, and after three seconds you are on Home. Settings is still open.
7. Press **Fn+Tab**. The [app switcher](home.md#switch-between-apps) shows the open apps. Press Enter to go back
   into Settings.

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](../pictures/hold.png)

The bar at the **top** shows the name of the screen, the Wi-Fi signal, the time and the battery. A bolt beside the
battery means that the charger is connected. The bar at the **bottom** names the most useful keys.

## Keys that work everywhere

| Key | What it does |
| --- | --- |
| **F X Z C** | up, down, left, right. Where you type text, hold **Fn** with them |
| **Enter** | open or confirm |
| **Esc** | go back. On an app's first screen it closes the app |
| **Esc**, held for 3 seconds | go Home. The app stays open |
| **Tab**, held for 3 seconds | [lock the screen](home.md#lock-the-screen) |
| **Fn+Tab** | the app switcher |
| **Fn+H** | help |
| **Fn+J** | save a picture of the screen |
| **Fn+A** · **Fn+S** · **Fn+D** | mute · quieter · louder |
| **Fn+U** · **Fn+I** | darker · brighter |

- **Holding Esc or Tab:** let go before the notice ends, and nothing happens.
- In the Keyboard app, the three sound keys go to the connected computer.
- In an [official app](apps/official-apps.md), one that wasn't made for Qubix OS, holding Esc closes the app.

### Help

**Fn+H** lists every key of the screen you are on, also those that the bar at the bottom has no room for. F and X
scroll. Esc or Fn+H closes it.

![The help of Home: its keys as badges, with what each does beside them](../pictures/help.png)

### Pictures of the screen

**Fn+J** saves what you see as a PNG file in `~/screenshots`, named by date and time, and says
`Saved in screenshots`. Over an official app the screen blinks instead.

### When the screen turns off

It turns off when you press no key for two minutes. What is open goes on, such as music. The first key only turns the
screen on and does nothing else. Change the time in Settings, Display, **Screen timeout**. In Camera the screen stays
on.

### When the battery is low

At 10% and at 5% a notice says `Battery at 10%. Connect the charger`, or 5%. The number at the top turns to the
bright colour of the theme. Qubix OS doesn't turn the device off by itself, so save your work.

## When Qubix asks for your password

Some things change the system itself: installing or removing an official app, some of [Settings](settings.md) such as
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

[Problems](problems.md#the-password) explains the messages.

## Where your files are

`~` is your home folder, such as `/home/ada`. The [Files](apps/files.md) app shows it.

| Folder or file | What is in it |
| --- | --- |
| `~/Music` | your songs |
| `~/photos` | photos from Camera |
| `~/screenshots` | pictures of the screen |
| `~/recordings` | what Recorder recorded |
| `~/notes.md` | the first file of Editor |
| `~/python` `~/ocaml` `~/rust` `~/golang` | your programs |
| `~/tracks` | tracks of GPS |
| `~/sub-ghz` | readings of Listener |
| `~/tracker` | the loop of Tracker |
| `~/.config/qubix` | settings |
| `~/.local/share/qubix` | installed apps |
| `~/.local/state/qubix` | what apps remember, such as unsaved work of Editor |

To copy photos to your computer over USB, type this on the computer, with the name of your own user. It needs
[ADB](../words.md#on-the-device), a program that reaches the device over USB, and it has to be
[turned on](settings.md#use-the-device-from-a-computer).

```sh
adb pull /home/ada/photos
```

Next: [Home, Search and Quick Controls](home.md) · Back to [Use Qubix OS](README.md)

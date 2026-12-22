# First steps

This guide is for the person holding the CardputerZero: the keys, the screens, and what each app
does today. To put Qubix OS on a device, start with [Installing](install.md). To try it in the emulator or from
its source, start with [The ./qubix command](../make/commands.md).

> [!NOTE]
> Qubix OS is young. Every app opens and works on its own, but some parts that need hardware are
> not finished. Each app below says what doesn't work yet. The
> [hardware tests](../develop/hardware-tests.md) list what still has to be tried with a cap, a tag or a remote.

| I want to | Go to |
| --- | --- |
| join a Wi-Fi network, set the clock, turn it off | [Settings](settings.md) |
| type symbols, capitals or Chinese | [Typing](typing.md) |
| play music from my phone | [Music](apps/music.md) |
| type on my computer or phone with this keyboard | [Keyboard](apps/keyboard.md) |
| add or remove apps | [Store](apps/store.md), [Remove an app](home.md#remove-an-app) |
| go back to the stock launcher | [Settings](settings.md), or [Installing](install.md#open-it) |

**Words in this guide**

- A **cap** is a module that plugs into the 14-pin connector of the device. The LoRa cap has LoRa radio and GPS. The
  CC1101 cap has a radio below 1 GHz and NFC.
- The **Grove port** is a small socket for sensors and other units.
- **EXT power** and **Grove power** are the 5 volts for a cap and for the Grove port.
- The **side switch** has two positions. On **Host** the device uses keyboards, USB sticks and Ethernet. On **Slave** a
  computer can use the device, for ADB or as a keyboard.
- **ADB** is a program on your computer that copies files to the device and runs commands there, over USB.
- The **stock launcher** is the home screen that the device came with.

## Keys that work everywhere

The device has no arrow keys. **F, X, Z and C** are up, down, left and right, as printed on them
in orange.

| Key | What it does |
| --- | --- |
| **F X Z C** | move up, down, left, right |
| **Enter** | open or confirm |
| **Esc**, tapped | go back; on an app's first screen, leave the app |
| **Esc**, held for 3 seconds | go Home; the app stays open |
| **Tab**, held for 3 seconds | lock the screen |
| **Fn+Tab** | switch between open apps |
| **Fn+H** | help: every key of the screen you are on |
| **Fn+J** | save a picture of the screen |

Where letters are typed, such as in Search or Editor, hold **Fn** with F, X, Z or C to move.

**Screenshots:** Fn+J saves what the screen shows as a PNG file in `~/screenshots`, named by the date and
time, and says `Saved in screenshots`. An official app can't show that, so the screen blinks instead.

**The screen turns off** when you press no key for the time in Settings, Display, Screen timeout: 2
minutes at first. What is open goes on, such as music. The first key only turns the screen on again
and does nothing else. In Camera the screen stays on.

**Low battery:** at 10% and at 5% a notice says `Battery at 10%. Connect the charger`, and the number at the top turns to the
theme's bright colour. Qubix doesn't turn the device off by itself, so save your work.

The bar at the top shows the name of the screen, the Wi-Fi signal, the time and the battery. A bolt means that the charger is
connected.

The bar at the bottom of each screen names the most useful keys. While you hold Esc or Tab, a
notice counts down. Let go before it ends and nothing happens.

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](../pictures/hold.png)

## The first start

A greeting asks you to type `hi` and press **Enter**. Then five short lessons teach the keys. **0** skips the lessons, and
Esc at the greeting skips both. Home then offers a tour, with seven more lessons and small tasks in the apps: Enter starts it,
Esc says later. To see them again, press Space on Home and type `tour` or `guide`.

## Help

![The help of Home: its keys as badges, with what each does beside them](../pictures/help.png)

**Fn+H** lists every key of the screen in front, also those the bar at the bottom has no room for.
F and X scroll, and Esc or Fn+H closes it.

## When Qubix asks for your password

![Keyboard over USB needs your password: account sample, a field with eight dots](../pictures/keyboard-password.png)

Some things change the system itself: installing or removing an official app, some of
[Settings](settings.md) such as the clock and updates, Keyboard over USB, and setting up the NFC cap. They
need the password of your user, the one you log in with.

Type it and press Enter. You see a dot for each character. **Ctrl+P shows what you typed**, and hides it
again. Esc cancels, and nothing changes. A wrong
password can be typed again, three times in all. If you leave the app while you type, you start over.
For 15 minutes after the right password nothing asks again: on the device this counts for all your
programs, not only for this app. To end it sooner, run `sudo -k` in Terminal.

- Qubix gives the password to `sudo`, the system's own program for this, and doesn't keep it.
- **Only type it after you chose one of these yourself.**
- The device's keyboard types only ASCII, the letters, digits and signs of a US keyboard. A password with
  others, such as `ü`, can't be typed here.
- `This user may not use sudo.` means that your user isn't an administrator of the device.
- The app switcher shows no picture of an app that you left while its prompt held a password.

## Where your files are

`~` is your home folder, such as `/home/ada`.

| Folder or file | What is in it |
| --- | --- |
| `~/Music` | your songs |
| `~/photos` · `~/screenshots` | Camera · pictures of the screen |
| `~/recordings` | Recorder |
| `~/notes.md` | the first file of Editor |
| `~/python` `~/ocaml` `~/rust` `~/golang` | your programs |
| `~/tracks` | tracks of GPS |
| `~/sub-ghz` | readings of Listener |
| `~/tracker` | the loop of Tracker |
| `~/.config/qubix` | settings |
| `~/.local/share/qubix` | installed apps |
| `~/.local/state/qubix` | what apps remember, such as unsaved work of Editor |

To copy photos to your computer:

```sh
adb pull /home/ada/photos    # with your own user's name
```

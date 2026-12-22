# Using Qubix OS

This guide is for the person holding the CardputerZero: the keys, the screens, and what each app
does today. To put Qubix OS on a device, start with [Installing](install.md). To try it in the emulator or from
its source, start with [The ./qubix command](qubix.md).

> [!NOTE]
> Qubix OS is young. Every app opens and works on its own, but some parts that need hardware are
> not finished. Each app below says what doesn't work yet. The
> [hardware tests](hardware-tests.md) list what still has to be tried with a cap, a tag or a remote.

**On this page:** [keys that work everywhere](#keys-that-work-everywhere) · [first start](#the-first-start) ·
[Home](#home) · [all apps](#all-apps) · [Search](#search) · [Quick Controls](#quick-controls) · [lock](#lock-the-screen) ·
[switch between apps](#switch-between-apps) · [help](#help) · [typing](#typing) ·
[copy and paste](#copy-and-paste) · [the apps](#the-apps) · [your password](#when-qubix-asks-for-your-password) ·
[where your files are](#where-your-files-are) · [a larger Chinese dictionary](#a-larger-chinese-dictionary)

| I want to | Go to |
| --- | --- |
| join a Wi-Fi network, set the clock, turn it off | [Settings](#settings) |
| type symbols, capitals or Chinese | [Typing](#typing) |
| play music from my phone | [Music](#music) |
| type on my computer or phone with this keyboard | [Keyboard](#keyboard) |
| add or remove apps | [Store](#store), [Remove an app](#remove-an-app) |
| go back to the stock launcher | [Settings](#settings), or [Installing](install.md#open-it) |

**Words in this guide**

- A **cap** is a module that plugs into the 14-pin connector of the device. The LoRa cap has LoRa radio and GPS. The
  CC1101 cap has a radio below 1 GHz and NFC.
- The **Grove port** is a small socket for sensors and other units.
- **EXT power** and **Grove power** are the 5 volts for a cap and for the Grove port.
- The **side switch** has two positions. On **Host** the device uses keyboards, USB sticks and Ethernet. On **Slave** a
  computer can use the device, for ADB or as a keyboard.
- **ADB** is a program on your computer that copies files to the device and runs commands there, over USB.
- The **stock launcher** is the home screen that the device came with.
- A **test copy** is a second Qubix OS on the device, which a developer sends over from a computer with `./qubix push` to try a
  change. If you installed Qubix OS and nobody develops on your device, you have none and can skip those lines.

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

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](pictures/hold.png)

## The first start

A greeting asks you to type `hi` and press **Enter**. Then five short lessons teach the keys. **0** skips the lessons, and
Esc at the greeting skips both. Home then offers a tour, with seven more lessons and small tasks in the apps: Enter starts it,
Esc says later. To see them again, press Space on Home and type `tour` or `guide`.

## Home

![The home screen: a title bar, six tiles and a bar with key hints](pictures/home.png)

Home shows your apps as tiles, six to a page. The pages are, in this order: system, radio and
hardware, media, tools, code, games, and demos. Satellites, Aircraft and Radio are on the tools page. The apps you installed come after them, then the
[official apps](#official-apps) you installed since you have Qubix. The dots or the number at the
bottom right show which page you are on. Moving past the edge of a page turns it. A name too long for its tile
scrolls, so you can read all of it.

| Key | What it does |
| --- | --- |
| **F X Z C** | move; past the edge, turn the page. The pages go round |
| **L M** | the page before, the next page |
| **Enter** | open the tile |
| **1** to **6** | open a tile of this page, counted from the top left |
| **7 8 9 0** | open a favourite from any page: Messages, SSH, Terminal and Files at first |
| **Space** | search |
| **A** | [all apps](#all-apps) |
| **D** | Quick Controls |
| **Tab**, tapped | the menu of the selected tile |

The number at the top right of a tile is its key on this page. A filled number is its favourite
key.

**Arrange Home.** Tap Tab on a tile to open its menu:

- **Move** puts the tile somewhere else: F X Z C move it, Enter drops it, and Esc puts it back.
- **Favourite key** gives the app 7, 8, 9 or 0.
- **Hide** takes the tile off Home. The app stays in [all apps](#all-apps).
- **Remove** uninstalls the app, where that is possible. See [Remove an app](#remove-an-app).
- **Reset Home** brings back the first order and the tiles you hid. Official apps that were there
  before Qubix go off Home again.

### All apps

![Ten apps in two columns with Dice Cup selected, and the mark official beside Camera and Dice Cup](pictures/all-apps.png)

Press **A** on Home to see every app in order of name, also those that aren't on Home. Apps from the
official catalogue have the mark **official**. The ones in this picture are invented.

| Key | What it does |
| --- | --- |
| **F X Z C** | move |
| **L M** | ten apps up or down |
| **Enter** | open the app; closing it goes back to Home |
| **Tab**, tapped | the menu of the app |
| **Space** | search |
| **D** | Quick Controls |
| **A** or **Esc** | back to Home |

The menu has **Add to Home** or **Hide from Home**, **Favourite key**, and **Remove** for an app that
can be removed. Settings always stays on Home.

### Remove an app

1. Tap Tab on the app, on Home or in all apps, and choose **Remove**. The apps that come with Qubix
   don't have it: hide them instead.
2. Choose **Remove** again in the question. **Keep** is selected at first.
3. An official app needs your password. Type it and press Enter.

| What you remove | What happens |
| --- | --- |
| An app from Qubix's own shelf in the Store, or one of yours | its folder is deleted |
| An official app that you installed later | it is uninstalled, also from the stock launcher; the Store has it |
| An official app that was there before Qubix, or one that the Store doesn't have | the same, but Qubix keeps a copy first |

Esc stops the work until the app is being uninstalled. After that it can't stop.

**Bring an app back.** Apps with a copy stay at the end of all apps, with the mark **removed**. Press
Enter on one and choose **Bring back**. It is in all apps again, not on Home. **Delete the copy** frees
the space, and then the app can't come back from here.

![The menu of the removed app Tide Table: Bring back and Delete the copy](pictures/removed-app.png)

When Remove is missing in a menu, the app can't be removed on its own: it is part of Qubix, of the
stock launcher, or of the system.

Before the password, Qubix asks `apt` what would go. That takes up to half a minute.

## Search

![Search: a prompt with the letter s, and matching apps](pictures/search.png)

Press **Space** on Home and type part of a name. Search finds apps and also settings, such as
`volume` or `timeout`. **Fn+F** and **Fn+X** move through the results, **Fn+L** and **Fn+M** by
three. Enter opens the result and Esc goes back Home. An app with the mark `Hidden` isn't on Home: **Tab** puts
it there.

## Quick Controls

![Six controls with brightness selected at 70%](pictures/quick.png)

Press **D** on Home. F and X choose a control, Z lowers it or turns it off, C raises it or turns
it on. Settings chooses which six controls are here and in which order.

> [!IMPORTANT]
> **They act at once**, here and in Settings. Turning Wi-Fi off, or airplane mode on, ends a connection
> over Wi-Fi. Airplane mode turns Wi-Fi and Bluetooth off; turning one on again ends it.
>
> The orange keys change the levels from anywhere: Fn+A mutes, Fn+S and Fn+D change the volume, Fn+U
> and Fn+I the brightness. In Keyboard the three sound keys go to the connected computer.

## Lock the screen

![The lock screen: time and date, four lines about the device, and a cube beside them](pictures/lock.png)

Hold **Tab** for 3 seconds, anywhere. To unlock, tap **Tab**, then press **Enter**: two keys, so
that a pocket can't do it. You come back to where you were. The lock screen has no password: it
stops accidental presses, not people.

After the screen timeout in Settings the screen turns off. The first key turns it on, and then Tab and
Enter unlock.

## Switch between apps

![The strip of open apps with Calculator in the centre](pictures/switcher.png)

Hold Esc to leave an app open and go Home. **Fn+Tab** shows the open apps: Z and C browse, Enter
goes back into one, and **Backspace** closes it. Esc returns to where you were.

Most apps pause while another is in front. Files, Terminal, Keyboard, GPS, Messages, Music, Recorder,
Tracker, Radio, Camera and Aircraft keep running, but Aircraft stops listening. Up to eight apps stay
open; opening one more closes the one you haven't used for the longest time.

## Help

![The help of Home: its keys as badges, with what each does beside them](pictures/help.png)

**Fn+H** lists every key of the screen in front, also those the bar at the bottom has no room for.
F and X scroll, and Esc or Fn+H closes it.

## Typing

Each key has up to three legends: the key itself, **orange** with **Fn**, and **blue** with
**Sym**.

| To type | Press |
| --- | --- |
| a capital | Shift and the letter |
| a blue symbol, such as `!` | Sym and the key, here 1 |
| an orange key, such as F6 | Fn and the key, here 6 |

You can use Shift, Sym and Fn in three ways: **hold** it with the other key, **tap** it for the
next key only, or **tap it twice** to lock it until you tap it again. Ctrl has to be held.

**Chinese.** Press **Ctrl+Space** in any text field to switch between English (`EN`) and
Simplified Chinese (`CN`). The title shows which one is on.

![nihao spelled in Editor, with six candidates above the line](pictures/editor-pinyin.png)

1. Type the Pinyin, such as `nihao`.
2. Press **1** to **6** to choose a word, or Space for the first. **Fn+Z** and **Fn+C** turn the
   page.
3. Enter keeps the letters as you typed them. Esc drops them.

You can choose a word for the first letters and go on with the rest. An apostrophe separates
syllables: `xi'an` is 西安, and `xian` is 先. Password fields type English only.

**Whole sentences.** Qubix has a small dictionary for single words. For sentences, install Rime
once, in Terminal, and then open the app again:

    sudo apt install librime1t64 rime-data-luna-pinyin

This takes 147 MB of the SD card. With `--no-install-recommends` after `install` it is 47 MB, with
the same results.

![A long spelling in Editor with the whole sentence as the first candidate](pictures/editor-sentence.png)

Rime works on the device alone and learns the words you choose, in `~/.local/share/qubix/rime`.
Delete that folder to make it forget them. It takes about 25 MB of memory, once for all apps,
from when you switch to `CN` until three minutes after your last Chinese word. The next word
starts it again. `/usr/lib/qubix/qubix-pinyin --check` says which version it found and tries 30 examples.

*Optional:* a [larger dictionary](#a-larger-chinese-dictionary) knows more new words.

### A keyboard over USB or Bluetooth

Plug it into a USB port, with the side switch on **Host**, or pair it in Settings, Wireless, Bluetooth
devices. It types in every app at once, also in official ones, beside the keys of the device.

![Settings, Keys: key repeat and external keyboards, both on](pictures/settings-keys.png)

| On the keyboard | On the device |
| --- | --- |
| Arrows, Home, End, Page Up and Down, Delete, F1 to F12 | the same |
| the **logo key** (Windows, Command) | **Fn**: logo+Tab switches apps, logo+H is help |
| **PrtSc** | Fn+J: a picture of the screen |
| volume and media keys | the orange keys |
| Esc and Tab, held for 3 seconds | go Home and lock the screen, as on the device |

- **Caps Lock** works, and its light too. The number pad always types digits.
- **Turn it off** in Settings, Keys, External keyboards. While it is on, Qubix takes the keyboard for itself, so a
  desktop on an HDMI screen gets nothing from it.
- **Not yet:** layouts other than US. No real USB or Bluetooth keyboard has been tried, only a simulated one on the device.

## Copy and paste

All apps share one clipboard for text.

- In **Editor**, press Ctrl+M to set a mark, move, then Ctrl+C to copy or Ctrl+X to cut. Without
  a mark they take the whole line. Ctrl+V pastes.
- In **Terminal**, Ctrl+V pastes what Editor copied. Programs in Terminal, also on another
  computer over SSH, can copy to the clipboard if they use the escape sequence OSC 52.
- **Files** has the same keys for files and folders. They have a place of their own, so copying a
  file leaves the copied text alone. See [Files](#files).

## The apps

The tables name the main keys. **Fn+H** in the app shows all of them. `~` is your home folder; see
[where your files are](#where-your-files-are).

**Self-checks.** Some apps have a check that you run in Terminal, such as `/usr/lib/qubix/qubix-gps --check`. In a
test copy the programs are in the folder `qubix-dev/bin` of your user's home folder instead.

[Settings](#settings) · [Files](#files) · [Terminal](#terminal) · [Network](#network) · [SSH](#ssh) ·
[Tailscale](#tailscale) · [Keyboard](#keyboard) · [GPS](#gps) · [Satellites](#satellites) ·
[Aircraft](#aircraft) · [Radio](#radio) · [Messages](#messages) ·
[Listener](#listener) · [NFC](#nfc) · [Infrared](#infrared) · [Calculator](#calculator) ·
[Editor](#editor) · [Music](#music) · [Recorder](#recorder) · [Scope](#scope) ·
[Tracker](#tracker) · [Camera](#camera) · [Python, OCaml, Rust and Go](#python-ocaml-rust-and-go) · [Store](#store) ·
[official apps](#official-apps) · [games and demos](#games-and-demos)

### Settings

| Networks | Bluetooth devices | Battery |
| --- | --- | --- |
| ![The connected network first, then a saved one and the others by signal](pictures/settings-networks.png) | ![This device's name, whether others see it, and four devices](pictures/settings-devices.png) | ![Charge, state, time left, voltage, current and temperature](pictures/settings-battery.png) |

The groups are Display, Sound, Wireless, Wired, Keys, Power, Date and time, Quick Controls, Device and Launcher.

| Keys | |
| --- | --- |
| F X · Enter · Esc | choose · open a group or a row with `>` · go back |
| Z C | change the value; it acts and is saved at once |
| Tab | in Networks and Bluetooth devices: the menu of the selected one |
| 1 to 8 | in Quick Controls: press two numbers to swap them |

You can also press Space on Home and type a setting's name, such as `time zone`.

| To do this | Open | Then |
| --- | --- | --- |
| Change the brightness, the theme or the screen timeout | Display | Z C |
| Join a Wi-Fi network | Wireless, Networks | Enter on it, type its password, Enter |
| Join one that hides its name | Wireless, Networks | Tab, Join a hidden network |
| Leave or forget a network | Wireless, Networks | Tab on it, Disconnect or Forget |
| Pair headphones or a keyboard | Wireless, Bluetooth devices | make it visible, wait until it is listed, Enter |
| Forget a Bluetooth device | Wireless, Bluetooth devices | Tab on it, Forget |
| Give this device another Bluetooth name | Wireless, Bluetooth devices | Enter on This device, type the name, Enter |
| Let another device find this one | Wireless, Bluetooth devices | C on Visible to others, for three minutes |
| Set the clock by hand | Date and time | Z on Set by network, then Enter on Date and time |
| Choose the time zone | Date and time, Time zone | type a city, Enter |
| Use the device from a computer | Wired, ADB | C. Set the side switch to Slave, connect the right USB-C port, and run `adb devices` on the computer |
| Power a cap or the Grove port | Power | C on EXT power or Grove power. Both are off again after a restart |
| See how the battery is | Power, Battery | Enter |
| See the free storage, or the licences | Device | Enter on Storage or Licences |
| Make a held key repeat, or not | Keys | Z C on Key repeat |
| Update the system | Device, Updates | Enter looks, Enter again installs |
| Restart or turn off | Power | Enter on Restart or Turn off, then choose it again in the question. Cancel is selected at first |
| Leave a keyboard to another program | Keys | Z on External keyboards |
| Go back to the stock launcher | Launcher, Stock launcher | Enter, then choose Open |
| Choose which launcher starts with the device | Launcher | Z for the stock one, C for Qubix; only when [installed](install.md) |

- **Your password:** Ethernet, the clock, the time zone, ADB and updates change the system, so they may
  [ask for the password](#when-qubix-asks-for-your-password) of your account. In a test copy, networks, restarting and
  turning off may ask too.
- **Connected through Wi-Fi or ADB?** Turning that off ends your connection. You then need the device's
  own keys to turn it on.
- **Networks with a user name**, as in offices, show `login`. Join them with `nmcli` in Terminal.
- **Updates** can take long. Connect the charger, and don't turn the device off until they have ended;
  you may leave Settings meanwhile.
- **File:** `~/.config/qubix/settings.conf` has the brightness, theme and the like. Networks, devices and
  the clock belong to Linux, so other programs see the same ones.

### Files

![The home folder: two folders, then two files with their sizes](pictures/files.png)

Browses your home folder and opens files in Editor.

| Keys | |
| --- | --- |
| F X · Z C | choose · turn a page |
| Enter · Esc | open · go up; in the home folder Esc leaves Files |
| N M R D | new file, new folder, rename, delete |
| Ctrl+C · Ctrl+X | copy · cut the chosen file or folder |
| Ctrl+V | paste it into the folder you are in |
| Tab | show the next set of keys in the bar below |
| . | show hidden files |

**Copy or move.** Choose a file or a folder and press Ctrl+C to copy or Ctrl+X to move it. Go to
the other folder and press Ctrl+V. You can paste a copy as often as you like.

| The name is taken | A large copy |
| --- | --- |
| ![Keep both, as notes 2.md, Replace the one that is here, or Don't paste](pictures/files-paste.png) | ![A bar, 41 M of 118 M, 12 of 30 files and folders](pictures/files-copying.png) |

- If the name is taken, Files asks: **keep both** gives the new one a number, **replace** deletes
  the one that is there. Esc pastes nothing.
- A large copy shows how far it is. Esc cancels it and leaves nothing behind. You can use another
  app meanwhile.
- If the disk is full or a file may not be read, Files says so. The original is still there.
- A link is copied as a link, not as what it points to.
- Deleting asks first. There is no bin: a deleted file is gone.
- Files can't leave the home folder. It shows up to 2048 entries of a folder, and says so when there are more.
- **Not yet:** choosing several files at once. Copying to a USB stick hasn't been tried on the device.

### Terminal

![A list of files that has left the screen, titled back 7/8](pictures/terminal-scroll.png)

Your Linux shell. It keeps running while another app is in front.

| Keys | |
| --- | --- |
| F6 | switch between 40 and 80 columns |
| F4 F5 | look left and right at 80 columns |
| Fn+L Fn+M | scroll back and forward; Esc returns to the newest line |
| Fn+Alt+L Fn+Alt+M | scroll by a screen, or turn the mouse wheel in a program that uses it |
| Ctrl+V | paste |
| Fn+Ctrl+V · Ctrl+F4 to F6 | send Ctrl+V or F4 to F6 to the program |
| Esc, tapped | goes to the program in Terminal; hold it to go Home |

F4 to F6 are Fn with 4 to 6. Type `exit` to close Terminal. If you use the Fish shell, a line
`profile fish` in `~/.config/qubix/terminal.conf` starts it with a Qubix look.

### Network

| Connections | Wi-Fi channels |
| --- | --- |
| ![Network with Wi-Fi selected and Ethernet carrying the default route](pictures/network.png) | ![Networks per channel with channel 6 selected](pictures/wifi-channels.png) |

Shows the addresses of Wi-Fi and Ethernet. A star marks the connection that carries your traffic.
Enter shows how many Wi-Fi networks are on each channel; there Z and C choose a channel and B the
band.

- The CardputerZero has 2.4 GHz Wi-Fi only, so its 5 GHz chart stays empty.
- To join a network, open Settings, Wireless, Networks.

### SSH

![Workshop and Media pinned above the alphabetical list, Media selected](pictures/ssh.png)

Lists the computers in `~/.ssh/config`, up to 128. Enter opens a session in Terminal, and P pins a computer
to the top.

- **Files:** `~/.ssh/config`, which you write in Editor, and `~/.config/qubix/ssh-pins`.
- **Not yet:** adding a computer in the app, and `Include` lines. It hasn't been tried with a
  real server.

### Tailscale

![Four devices, three online, with their paths and times](pictures/tailscale.png)

Lists the devices of your Tailscale network. Enter opens a device, where P measures the
connection. S opens SSH; both need a device that is online. T lists your saved networks: Enter on one
switches to it, after a question.

- **Needs** the `tailscale` program, which the stock image doesn't have. Without it the app
  says so.
- It hasn't been tried with a real network on the device.

### Keyboard

| Devices | Slides |
| --- | --- |
| ![USB cable, Bluetooth LE and a saved laptop](pictures/keyboard.png) | ![Countdown with two minutes left of a ten-minute talk](pictures/keyboard-slides.png) |

Makes the CardputerZero the keyboard, mouse, media remote or slide remote of another computer.
**Fn+Space** then 1 to 5 chooses Type, Mouse, Media, Slides or Macros. In Type, Fn+Esc sends Esc to
the computer, and Esc alone ends the session. While a macro is being typed, Esc stops the macro.

| Mode | Keys |
| --- | --- |
| Type | every key goes to the computer |
| Mouse | F X Z C move · Space or Enter left button · Backspace right · P middle · D starts and ends a drag · R V scroll |
| Media | Q play or pause · W E song before and next · A mute · S D quieter and louder |
| Slides | Z C slide before and next · B blank screen · V next view. With a timer: T starts and pauses, R resets, and F X set the minutes of the countdown |
| Macros | Z shortcuts · C texts · F X choose · Enter sends · N new · E edit |

**A new macro.** Press N. Tab changes the field, and Ctrl+S saves. For a shortcut, 1 to 4 choose Ctrl, Shift, Alt and the
system key; then type the key, or press 5 for a special one. There is room for 32 macros, and a text has up to 120 bytes.
To delete one, remove its line in the file named below.

**Over Bluetooth**, with a computer, a phone or a tablet. Turn Bluetooth on first, in
Settings, Wireless, or in [Quick Controls](#quick-controls).

| Pair | A computer asks |
| --- | --- |
| ![Add a Bluetooth device on the computer or the phone: Qubix Keyboard](pictures/keyboard-pairing.png) | ![Let Laptop use this as its keyboard? It must show 482 913 too](pictures/keyboard-question.png) |

1. Choose Bluetooth LE and press **Enter**. For three minutes others can see this device.
2. On the computer or phone, open the Bluetooth settings, add a device and choose the name that Keyboard shows. It is this
   device's name with `Keyboard` after it, such as `Qubix Keyboard`. Music uses the name alone.
   You can change the name in Settings, Wireless, Bluetooth devices, This device.
3. Keyboard asks whether this computer may use it. Compare the codes if both show one, move to **Allow** with **C** and press
   **Enter**. After a **No** the other side is forgotten.
4. Type. The computer is now in the list, under its name.

Next time choose the computer in the list and press **Enter**. It connects by itself, or when you choose this device in
its Bluetooth settings. Only that one computer gets your keys. When you open another app, every key is
released and the connection stays; Esc in Keyboard ends it.

| Key in the list | What it does |
| --- | --- |
| Enter | pairs or connects |
| S | changes the system: Linux, Windows or Mac. It only names the system key |
| D | forgets the computer, for Music too. Remove this device in the computer's own Bluetooth settings too, or it can't pair again |

**A phone that already plays music here** pairs once more for Keyboard, because music and keyboards use two kinds of
Bluetooth. After pairing, some phones may show the name without `Keyboard`.

**Music and Keyboard at the same time** should work, with one phone for both or with two devices, such as a phone that plays
and a laptop that you type on. This hasn't been tried with real devices yet.

- Pair each one first. Music plays on behind Keyboard.
- In Keyboard the orange sound keys change the other device. Change the volume here in [Quick Controls](#quick-controls) or
  in Music.
- With one phone for both, disconnecting it in Music ends Keyboard's session too.

If it doesn't work, the top line says why, such as `Bluetooth is off`. After `Pair it again` forget the computer on both
sides and pair anew. An iPhone uses the mouse only with AssistiveTouch turned on.

**Over USB:**

- **Needs** a USB data cable in the right USB-C port, and the side switch on **Slave**. That turns
  off Ethernet and the other USB ports until you switch it back to **Host**.
- **Your password:** setting up the port [asks for it](#when-qubix-asks-for-your-password).

**For both:**

- **Files:** `~/.config/qubix/keyboard-macros.txt` has your macros, and `keyboard.conf` beside it the saved
  computers and their systems.
- **Tried so far:** an iPhone paired over Bluetooth and was typed on. No computer has been tried over Bluetooth yet, and
  USB failed in a first try.

### GPS

![GPS recording a walk: the trail on the left, motion readings on the right](pictures/gps.png)

Shows your position, speed and satellites, and records a track. Enter starts and stops the
recording, and Z and C turn the pages: motion, position and trip. It goes on recording while you use other
apps. Esc stops and saves a recording first; press it again to leave.

- **Files:** each track is a GPX file in `~/tracks`, which map programs read. GPS also keeps your
  last position in `~/.local/state/qubix/last-fix`, for [Satellites](#satellites) and
  [Aircraft](#aircraft). Only your user can read it.
- **Needs** the LoRa cap, which has the receiver, or a GPS unit in the Grove port. They share one serial port, so
  use only one of them. GPS turns their power on by itself.
- `Waiting for a fix` means that the receiver works but doesn't know its position yet. Go to a window or outside.
  `The GPS says nothing.` means that nothing arrives from a receiver, and `No GPS.` that the port can't be used.
- `/usr/lib/qubix/qubix-gps --check` in Terminal says what it finds, without your position.
- **It hasn't been tried with a real receiver.** The [hardware test](hardware-tests.md#2-gps) says how to try it.

> [!WARNING]
> Turn the device off before you plug in or remove a cap. Never power the LoRa cap without its
> antenna: it can break.

### Satellites

| Next passes | The sky |
| --- | --- |
| ![Four passes to see by eye, with time, directions and highest elevation](pictures/satellites.png) | ![A pass from the north-west to the south, now 25 degrees high](pictures/satellites-sky.png) |

Says when satellites come over you in the next 24 hours, and where to look. The satellites in the
pictures are invented.

| Keys | |
| --- | --- |
| Z C | change the list: **By eye**, **Radio** or **All** |
| F X · Enter | choose a pass · open its sky |
| P | your place |
| U | the data: how old it is, and fetch it |
| in the sky: Z C · F X | the pass before or after · another frequency |

**The first time**

1. Press **P**. Choose **GPS** to use the last position that the [GPS](#gps) app had, or **By hand**
   and type it, such as `51.4779 -0.0015`: north and east are positive. Your place stays on the device.
2. Press **U**, then **Enter**. Satellites asks celestrak.org for three lists: the brightest satellites,
   amateur radio and weather. This needs a network, and the program `curl`: `sudo apt install curl` adds it if it is
   missing. After that the app works without a network.
3. Esc goes back. The passes are there after some seconds.

**By eye** lists only what you can really see without binoculars: the satellite is in sunlight, your
sky is dark, and it climbs to at least 30 degrees. The two space stations are bright enough to be listed
lower too. Clouds and street lights are up to you. The eye on the right marks such a pass in all lists.

**The sky** shows the pass as a line across a round map. North is at the top and east on the right; the
middle is straight above you. The bright part of the line is where you can see the satellite. During the pass a dot
shows where it is now, and **Now** says how high and in which direction to look.

**Radio** lists satellites with a known frequency. A satellite that comes closer sounds
higher, and one that leaves sounds lower: the **Doppler shift**. **Tune** is the frequency
to set on your receiver now.

- **How old the data is** stands at the top right of the list. Orbits change, so times drift by seconds in days and by
  minutes in weeks. From 7 days on it says `Old data`. Fetch it again then.
- **Fetching** is possible every 2 hours, which CelesTrak asks for. When it refuses, the app waits 2 hours
  too. The request says nothing about you or your place.
- **Your own satellites:** put elements in `own.txt`, as CSV or as two-line elements, and frequencies in
  `radios.txt` with lines such as `25544 145.800 voice`. Both go into `~/.local/share/qubix/satellites`.
- **The clock must be right.** `Clock is behind` means that it is earlier than the data.

### Aircraft

| Radar | List | One aircraft |
| --- | --- | --- |
| ![Nine aircraft around the place in the middle, one selected](pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](pictures/aircraft-details.png) |

Shows the aircraft around you. Most aircraft send their position by radio about twice a second, on 1090
MHz; this is called **ADS-B**. The app only receives, and uses no network. The flights in the pictures are invented.

| Keys | |
| --- | --- |
| Z C | radar or list |
| F X · Enter | choose an aircraft · all about it |
| R | the range of the radar, 25 to 400 km |
| P | your place, the same as in Satellites |

**What you need:** a USB receiver with an **RTL2832U** chip and an antenna for 1090 MHz.

1. In Terminal: `sudo apt install rtl-sdr`. It takes under 1 MB.
2. Set the side switch to **Host**, and plug the receiver into the USB-A port.
3. Open Aircraft. Press **P** once and set your place, so that the radar has a middle.

On the radar you are in the middle, north is at the top, and each arrow points where the aircraft flies, with
its trail behind it. A dot is one on the ground. The list works without a place too, but then shows no distance.
An aircraft goes away a minute after its last message.

- **What you hear** depends on the antenna. At a window it may be 50 km, and on a hill 300 km. Some
  aircraft don't send a position, and stand only in the list.
- When something is missing the screen says what to do. `/usr/lib/qubix/qubix-aircraft --check`
  in Terminal listens for ten seconds and says what it finds.
- While another app is in front, Aircraft stops the receiver, so that other programs can use it.
- **It hasn't been tried with a real receiver.**

### Radio

| FM broadcast | Narrow FM | Stations |
| --- | --- | --- |
| ![98.500 MHz over a spectrum and a waterfall](pictures/radio.png) | ![145.500 MHz with the line of the squelch](pictures/radio-narrow.png) | ![Three saved stations, then the bands](pictures/radio-stations.png) |

Plays radio stations, and shows what is on the air beside them. It uses the same USB receiver as
[Aircraft](#aircraft), and only receives. The stations in the pictures are invented.

| Keys | |
| --- | --- |
| Z C | tune down or up; hold to go on |
| B N | seek the station before or after |
| 0 to 9 | type a frequency, such as `98.5`, then Enter |
| Space | stop or play |
| Enter | your stations and the bands |
| F X | squelch: silence below this strength; 0 is off |
| M · S | FM, NFM or AM · the size of a step |
| W | see more or less of the band |

**What you need:** a USB receiver with an **RTL2832U** chip and an antenna.

1. In Terminal: `sudo apt install rtl-sdr`. It takes under 1 MB.
2. Set the side switch to **Host**, and plug the receiver into the USB-A port.
3. Open Radio. It starts at 98.5 MHz the first time, and later at the station you had last. Press **N** to find a
   station.

**FM** is for broadcast. **NFM**, narrow FM, is for handheld radios, and **AM** for aircraft. A frequency that you
type in one of the four bands sets this for you.

- **Save a station:** tune to it, press Enter, then N, and type a name. In the list, R renames and D deletes.
  There is room for 64.
- **Frequencies** go from 24 to 1766 MHz.
- **It plays on** while you use other apps. Hold Esc to leave it open. Esc on its first screen quits it.
- **Radio and Aircraft** can't use the receiver at the same time. The app that you opened last has it. Radio goes on
  by itself when you leave Aircraft.
- **File:** `~/.config/qubix/radio.conf` has your stations, one in each line, such as `station 98.500 fm Example`.
  Close Radio before you edit it. The number after `correction` is for a receiver whose stations all stand beside
  their frequency, in millionths (ppm).
- **What you may listen to** differs by country, and so does what you may tell others about it. Look up the rules
  where you are.
- When something is missing the screen says what to do. `/usr/lib/qubix/qubix-radio --check` in Terminal listens for
  five seconds and says what it finds.
- **Not yet:** stereo, station names sent by the station, single sideband, a gain set by hand, and recording. **It
  hasn't been tried with a real receiver.**

### Messages

| Chat | Radio |
| --- | --- |
| ![Three received texts and a draft reply](pictures/messages.png) | ![Talking with 4.0 s left, with bars that show how loud it was](pictures/messages-radio.png) |

Short texts and voice between two devices over LoRa radio, without a network or a phone.

| Key | What it does |
| --- | --- |
| Enter | send the text you typed, up to 120 bytes: 120 English letters or 40 Chinese characters |
| Fn+F · Fn+X | older · newer texts |
| Tab | change between Chat and Radio |
| Space, held | in Radio: talk. Release it to listen |
| Esc | leave Radio, then the app |

**Talk.** Press Tab for Radio, hold Space, speak, and release. The bars show how loud you are. A
turn lasts 6 seconds at most. Only one person can talk at a time: while the other one talks, Radio
says `Listening`.

**Listen.** A turn plays by itself, about half a second late, also while you are in Chat or in
another app. The other person's voice isn't recorded. `2 lost` means that two pieces of 0.16
seconds didn't arrive.

- **Needs** the LoRa cap with its antenna, and for voice the program codec2:
  `sudo apt install codec2`. Without it Radio says so, and texts still work.
- **Airtime:** radio rules limit how long a device may send. In Europe it is 36 seconds an hour here.
  Radio shows what is left. A full turn takes about 1.5 seconds of it.
- **Speech is public.** Anyone with a LoRa radio nearby could listen.
- **Not yet:** real sending. With the cap, Messages says `Not sent: region unverified`, because the radio rules of each
  country aren't checked yet. To hear voice now, use the
  [simulated peer](qubix.md#environment-variables), which says back what you say.

### Listener

![Six channels with 433.92 MHz selected](pictures/listener.png)

Shows how strong the signals are on six channels below 1 GHz. It only receives. Z and C change
between Levels, Scope and Bursts, and Enter saves a reading. F and X choose the channel, and in Bursts one of the
short signals it has heard.

- **Files:** readings in `~/sub-ghz`.
- **Needs** the CC1101 cap. **It hasn't been tried with the cap.**

### NFC

| Read a tag | Share |
| --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](pictures/nfc.png) | ![Write a tag or share by tap](pictures/nfc-share.png) |

Reads notes, web links, contacts, map pins and calendar events from tags. S shares what it read,
to a blank tag or by a tap, and N writes a note of your own. A link opens only after you confirm
it. Tab shows the details of the tag. A tag can also stand for an album in `~/Music`, listed in `cards.txt`
there.

- **Needs** the CC1101 cap, which has the NFC chip.
- **Your password:** setting up the cap [asks for it](#when-qubix-asks-for-your-password).
- **Tags:** the cap reads and writes NTAG213, 215 and 216. **It hasn't been tried with the cap or a real tag**, only
  with simulated ones.
- **Not yet:** sharing by a tap with the cap, which says `Tap isn't built for this cap yet`, and starting the
  album of a music card. Open it in [Music](#music).

### Infrared

![Six buttons with Mute selected and empty, ready to learn](pictures/infrared.png)

A remote control that learns from your own remotes. Choose a button, press **L**, and press the
button on the old remote. Enter saves what it learned, and Enter on the button sends it; hold it to go on
sending. There is room for six remotes with four pages each.

| Keys | |
| --- | --- |
| Tab · N | next remote · next page |
| L · R | learn · rename |
| M | add or delete remotes and pages, clear a button |

- **File:** `~/.config/qubix/infrared.conf`.
- **It hasn't been tried with a real remote.** The transmitter and receiver are built in.

### Calculator

| History | Graph |
| --- | --- |
| ![A defined function, a bitwise and, a data size conversion and an error](pictures/calculator.png) | ![The square function traced at x = 2, y = 4](pictures/calculator-graph.png) |

Type a line and press Enter. Tab lists all tools with an example of each.

| Type | Get |
| --- | --- |
| `square(x) = x^2`, then `square(12)` | your own function, then `144` |
| `5 km to mi` | a conversion |
| `hex(144)` | `0x90` |
| `plot(square(x))` | a graph: Z C follow the curve, F X zoom, Fn with F X Z C moves the picture |
| `deg`, `rad`, `real`, `cplx` | the modes for angles and complex numbers |

**Fn+F** recalls an earlier line. The history has the last 32 lines, and is gone when you close Calculator.

### Editor

![The same line in Edit with the cursor after the semicolon](pictures/editor-edit.png)

Edits text and code, with colours for common languages. A file opens in **View**, where F X Z C
move. **Enter** starts typing, and Esc goes back to View.

| Keys | |
| --- | --- |
| Ctrl+S | save |
| Ctrl+Z · Ctrl+Y | undo · redo |
| Ctrl+F · Ctrl+H | find · replace |
| Ctrl+G | go to a line |
| Ctrl+Tab | next open file |

- The tile opens `~/notes.md`. Open other files from Files.
- Unsaved work is kept in `~/.local/state/qubix/editor`, and Editor offers it again after a crash.
- **Limits:** text files up to 256 KiB, and six open files.

### Music

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![A cassette with the title Night Bus, and the cover beside it](pictures/music-cassette.png) | ![The cover as the sleeve of a record](pictures/music-record.png) | ![A large cover, the title and a line for the time](pictures/music-minimal.png) |

Plays the songs on this device, and what a phone, a laptop or a tablet sends over Bluetooth. It
keeps playing when you hold Esc to go Home. The songs in the pictures are invented.

| Keys in the player | |
| --- | --- |
| Space | pause and go on |
| Z C | the song before and the next one; after three seconds Z starts this song again |
| F X | louder and quieter: the volume of the whole device |
| Enter | the songs: F X move, Enter plays, Space pauses, Esc goes back |
| S | the sources: Songs here and Bluetooth |
| V | the look: cassette, record or minimal |

**Your songs.** Put them in `~/Music`, in folders if you like. From a computer:

```sh
adb push "My Album" /home/ada/Music/    # with your own user's name
```

For a test copy, use `/home/ada/qubix-dev/home/Music/` instead.

- **Files:** MP3, FLAC, Ogg, Opus, M4A and WAV, up to 5000 songs. The list is in order of artist, album and
  track, which come from the files. New songs show when you open Music again.
- **Covers** come from the song's file, or from a picture in its folder: `cover.jpg`, `cover.png`,
  `folder.jpg` or `folder.png`. They keep their own colours. A song without one shows a note.
- `Install ffmpeg to play music.` means that a program is missing: `sudo apt install ffmpeg` adds it.
  `No sound: install pulseaudio-utils.` is the same for the program that plays the sound.

**From another device.** Turn Bluetooth on first, in Settings, Wireless, or in
[Quick Controls](#quick-controls).

| Visible for three minutes | The question |
| --- | --- |
| ![Bluetooth, visible 2:58, and the name to choose](pictures/music-visible.png) | ![Let Sample Laptop play music here?](pictures/music-question.png) |

1. In Music press **S**, choose Bluetooth and press **Enter**. Others can now see this device for three
   minutes.
2. On the other device open its Bluetooth settings and choose the name that Music shows.
3. Compare the code on both screens. If it is the same, press **Enter** on **Allow** here, and confirm on the
   other device. **Esc** refuses.
4. Play something there. A song that plays here pauses. Space, Z and C now act on the other device.

Next time, connect from the other device; it needs no new code. Many devices send no cover over Bluetooth,
so Music shows the note. If the music breaks off, [install the package](install.md) and restart the device once: it lets Wi-Fi and
Bluetooth take turns. To disconnect, press Enter on Bluetooth in the sources. To forget a device for good, open
Settings, Wireless, Bluetooth devices, press Tab on it and choose **Forget**.

**When you pull out the headphones,** a song pauses and another device is muted, so the speaker
stays quiet. Space goes on.

- **Files:** `~/.config/qubix/music.conf` keeps the look. The list of songs in
  `~/.local/state/qubix/music` can be deleted; Music makes it again.
- **Not yet:** you can't jump within a song, and there are no playlists. An iPhone paired but lost the
  connection when it played. The fix for that hasn't been tried yet.

### Recorder

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](pictures/timed-notes.png) |

Records from the microphone, for up to 30 minutes at a time. R or Space starts, and again saves.
B lists the newest 200 recordings, and Enter opens one. There Enter plays, and Z and C jump 5 seconds. Esc while
recording asks before it discards the take.

- **Files:** WAV files in `~/recordings`.
- **Timed Notes** turns speech into text on the device, if you install `whisper-cli` and put the
  model `ggml-base.en.bin`, or the smaller `ggml-tiny.en.bin`, in `~/.local/share/whisper`. It starts after you
  record, and **T** starts it for an older recording. F and X choose a line, to play from there. Neither
  program nor model comes with Qubix, and no real speech has been tried yet.

### Scope

| Tuner | Spectrum |
| --- | --- |
| ![446 Hz read as A4, 23 cents sharp](pictures/scope.png) | ![The spectrum of 446 Hz with its harmonics](pictures/scope-spectrum.png) |

A tuner, a waveform and a spectrum of what the microphone hears. Z and C change the view, Space
freezes it, and F and X set how loud a sound must be.

### Tracker

![The sample pattern playing at step 05](pictures/tracker.png)

Makes a loop with three melody parts and a drum. F X Z C choose the part and the step, Enter adds or removes a
note, `+` and `-` change it, and Space plays and stops. Hold Esc to go Home and let it play behind other
apps; a tapped Esc stops it and leaves.

- **File:** `~/tracker/p01.txt`, saved after each edit. There is one pattern. To change the speed, close Tracker and edit the
  line `tempo 120` there: 40 to 240 beats a minute.
- **A WAV file of the loop:** run `/usr/lib/qubix/qubix-tracker --export song.wav` in Terminal.

### Camera

| Camera | Gallery |
| --- | --- |
| ![The zoom scale at 2x beside a lighthouse scene](pictures/camera.png) | ![The third of three photos](pictures/gallery.png) |

Z and C zoom, Fn with F X Z C moves the picture when zoomed, Enter or 6 takes a photo, and 4 opens
Gallery.

- **Files:** PNG files in `~/photos`. Saving one takes a few seconds.
- **Needs** the built-in camera, which the CardputerZero Lite doesn't have. A USB webcam should
  work too but hasn't been tried.

### Python, OCaml, Rust and Go

| Scripts | A run |
| --- | --- |
| ![convert.py, the interactive prompt and New script](pictures/python.png) | ![convert.py printed 69.8 and exited with status 0](pictures/python-output.png) |

Four tiles that run programs you write on the device. Enter runs the selected file, E opens it in
Editor, and T runs it in Terminal. **Interactive prompt** runs each line as you type it; Rust has
none.

| Tile | Your files | Program it needs | On the stock image |
| --- | --- | --- | --- |
| Python | `~/python` | `python3` | yes |
| OCaml | `~/ocaml` | `ocaml` | no |
| Rust | `~/rust` | `rustc`, or `cargo` for a project | no |
| Go | `~/golang` | `go`, and `yaegi` for the prompt | no |

While a program runs, **Ctrl+C** stops it. After it, **F5** runs it again and E edits it. In the prompt, **Ctrl+D** leaves,
Fn+F brings back an earlier line, and Fn+L and Fn+M scroll. In Go's prompt Ctrl+C ends the session.

When a program is missing, the app says how to get it. **Not yet:** `yaegi` comes with a release of Qubix, and there is none
so far.

### Store

![Field Notes, Wave Log, Pocket Timer with an update, and Trail Map](pictures/store.png)

Installs, updates and removes apps. New apps appear on Home when you leave the Store.

| Keys | |
| --- | --- |
| Z C | change between Browse, Installed and Updates |
| F X · Enter | choose · open an app, then install or update it |
| D | on an app's page: remove it, after a question |
| Space | search both catalogues, by name or by share code |
| G | in Browse of the official catalogue: show one category |
| Tab | change between the official catalogue and Qubix's own |

Esc cancels a download. Once an official app is being installed or removed it can't stop, but you may hold Esc
and go Home meanwhile. An official app is a Debian package, so installing, updating or removing one
[asks for your password](#when-qubix-asks-for-your-password).

The Store opens on the official CardputerZero catalogue the first time, and later on the one you had last. **Not
yet:** there is no Qubix server, so Qubix's own catalogue says `No store is set.` unless you
[give it one](qubix.md#environment-variables).

### Official apps

![Dice Cup, Pocket Radio and Star Chart below three installed apps](pictures/home-official.png)

Apps from the official CardputerZero catalogue work in Qubix too. Those you install later show on
Home, as in this picture; the ones in it are invented. Those that were there before Qubix are only in
[all apps](#all-apps), and **Add to Home** in their menu puts them on Home. Each shows its own picture
in the colours of your theme, or one of Qubix's icons when it has none that Qubix can read. Enter
opens one. They weren't made for Qubix, so some keys differ:

| Key | What it does |
| --- | --- |
| **Esc**, tapped | whatever the app does with it |
| **Esc**, held for 3 seconds | **closes the app** and goes Home; save your work first |
| **Tab**, held for 3 seconds | locks the screen; the app waits |
| **Fn+Tab** | the open apps; opening another one closes the official app |

No notice counts down while you hold a key. The orange keys for sound and brightness work, also
without a notice. Apps for a terminal open in Terminal, with Terminal's keys.

When an app fails at once, Home says so, such as `Pocket Radio ended: exit 1`.

Some apps for the caps run as root. Their packages allow that for themselves, so nothing asks for a
password. **Not yet:** an app that needs one ends with that message.

Tried on the device with Music, Piano, Compass, Keyboard Guide and SubG Chat.

### Games and demos

| Trace | Bank Shot | Key Lab |
| --- | --- | --- |
| ![The trace two moves from the first contact](pictures/trace.png) | ![The first beam bounced into a receiver](pictures/bank-shot.png) | ![QUBIX typed, X lit with ASCII 88](pictures/key-lab.png) |

- **Trace.** Draw one line through all three contacts with F X Z C, without crossing yourself.
  Space undoes, Enter starts over.
- **Bank Shot.** Bounce a beam off the mirrors into both receivers. Z C turn, F X drive, Space
  fires, Enter starts over.
- **Key Lab.** Press a letter or digit to see its ASCII code. Space replays the last eight keys. Esc clears them,
  then leaves.
- **Christmas Tree.** A turning tree of lights in the snow. Enter changes the colours, Z C spin it
  and Space pauses it. If Home doesn't have it, `./qubix install christmas-tree` adds it, with
  `--device` for the device.
- **Catalogue.** For people who make apps: 72 small demos of the parts that screens are made of, in twelve
  categories. Enter opens one, Space searches, and Fn+H explains the demo. See [Making apps](make-apps.md#the-look).

## When Qubix asks for your password

![Keyboard over USB needs your password: account sample, a field with eight dots](pictures/keyboard-password.png)

Some things change the system itself: installing or removing an official app, some of
[Settings](#settings) such as the clock and updates, Keyboard over USB, and setting up the NFC cap. They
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

**In a test copy** `~` in this guide means `~/qubix-dev/home`. This keeps
everything that the test copy writes in one folder, apart from your own files. Files shows that folder as
`~` and Terminal starts in it, but the shell's own `~` is still your normal home folder. To copy
photos to your computer:

```sh
adb pull /home/ada/qubix-dev/home/photos    # with your own user's name
```

## A larger Chinese dictionary

[rime-ice](https://github.com/iDvel/rime-ice) is an optional dictionary for [Rime](#typing). It knows more new
words. It takes 140 MB of the SD card and up to 100 MB of memory. Preparing it needs 800 MB of memory, so do
that on a computer with Debian 13, not on the device:

    sudo apt install git librime-bin librime-plugin-lua rime-data-luna-pinyin
    git clone --depth 1 https://github.com/iDvel/rime-ice rime
    printf 'patch:\n  schema_list:\n    - schema: rime_ice\n' > rime/default.custom.yaml
    rime_deployer --build rime /usr/share/rime-data rime/build

Copy the folder `rime` to `~/.local/share/qubix/rime` on the device, and install
`librime-plugin-lua` there too.

---

[README](../README.md#documentation) · [Installing](install.md) · **Using Qubix OS** · [Building](building.md) · [Making apps](make-apps.md) · [The ./qubix command](qubix.md) · [Hardware tests](hardware-tests.md) · [Design](design.md) · [Device](device.md)

# Glossary

This page says what the words in Qubix OS and in these pages mean. Each thing has one name, on the screen and in every document.

**On this page:** [On the Device](#on-the-device) · [The Screens of Qubix OS](#the-screens-of-qubix-os) ·
[Radio and Sound](#radio-and-sound) · [Making Apps](#making-apps) · [The Inside of Qubix OS](#the-inside-of-qubix-os) ·
[Rules for Names](#rules-for-names)

## On the Device

| Word | What It Means |
| --- | --- |
| **ADB** | The Android Debug Bridge is a program on your computer that copies files to the device and runs commands there, over USB. |
| **`apt`** | It is the program that installs and removes software on Debian, the Linux of the device. |
| **APT Repository** | It is a server with packages and a signed list of them, where `apt` finds new versions. Qubix OS has one of its own. |
| **Cap** | It is a module that plugs into the 14-pin connector of the device. The LoRa cap (`Cap-LoRa-1262`) has LoRa radio and GPS. The CC1101 cap (`Cap-CC1101`) has a radio below 1 GHz and NFC. |
| **Command Line**, **Shell** | It is a screen where you type commands. The Terminal app has one. |
| **Device** | It is the M5Stack CardputerZero. |
| **EXT Power**, **Grove Power** | They are the 5 volts for a cap, and for the Grove port. |
| **Grove Port** | It is a small socket for sensors and other units. |
| **Home Folder**, `~` | It is the folder with your own files, such as `/home/ada`. |
| **Mirror** | It is another server with the same files. It helps when the first one can't be reached. |
| **Qubix OS** | It is the system that these pages are about: a home screen and its apps. It is installed on the device and stays there. |
| **Rollback** | It installs an earlier version that is kept on the device. |
| **Root**, **`sudo`** | Root is the user who may change everything. `sudo` lets you do one thing as root, after your password. |
| **Power Switch** | It is the slide switch that gives the device its power. Use [Turn Off](1-using-qubix-os/3-home-screen.md#turn-off-or-restart) first. |
| **Side Switch** | It is the switch on the case with two positions. On **Host** the device uses keyboards, USB sticks and Ethernet. On **Slave** a computer can use the device. |
| **SSH** | It is a way to use the command line of one computer from another, over a network. |
| **Stock Launcher** | It is the home screen that the device came with. |

## The Screens of Qubix OS

| Word | What It Means |
| --- | --- |
| **All Apps** | It is the list of every app, also those that aren't on Home. **A** on Home opens it. |
| **App Switcher** | It is the row of open apps. **Fn+Tab** opens it. |
| **Clipboard** | It is the text that you copied last. All apps share it. |
| **Favourite Key** | It is one of the keys 7, 8, 9 and 0, which opens an app from every page of Home. |
| **Hidden** | A hidden app isn't on Home. It is still in All Apps. |
| **Hint** | It is a key and what it does, in the bar at the bottom. |
| **Home** | It is the first screen, with your apps as tiles, on pages. |
| **Macro** | It is a text or a shortcut that Keyboard types for you. |
| **Official App** | It is an app from the catalogue of M5Stack. It wasn't made for Qubix OS, but it works there. |
| **Pinyin** | It is the spelling of Chinese in Latin letters. |
| **Quick Controls** | They are six settings that you can change at once. **D** on Home opens them. |
| **Rime** | It is the program that finds whole Chinese sentences for Pinyin. It comes with Qubix OS. |
| **Rime-ice** | It is a larger Chinese dictionary for Rime, made by other people. You can add it. |
| **Store** | It is the app that installs other apps. |
| **Theme** | It is the set of colours of Qubix OS. |
| **Tile** | It is the square of an app on Home. |

## Radio and Sound

| Word | What It Means |
| --- | --- |
| **ADS-B** | It is the radio message in which an aircraft says where it is. |
| **Airplane Mode** | It turns Wi-Fi and Bluetooth off with one switch. |
| **Airtime** | It is how long a radio sends. The law allows only a part of each hour on some frequencies. |
| **Bluetooth LE** | It is the kind of Bluetooth for keyboards and sensors. Music uses the other kind, Bluetooth Classic. A phone may pair once for each. |
| **Codec** | It is the way in which sound is packed for sending. |
| **GPX** | It is a kind of file for a track, which most map programs open. |
| **LoRa** | It is a radio for short messages over long distances, without a network. |
| **Pairing** | It makes two Bluetooth devices known to each other, once. Often both show the same code. |
| **Pass** | It is the minutes in which a satellite is above your horizon. |
| **Squelch** | It keeps the sound silent while a radio signal is weaker than a level that you set. |
| **Sub-GHz** | It is radio below 1 GHz. In Qubix OS it means the simple radio of the CC1101 cap, for short texts and for listening. |
| **Tag** | It is a sticker or card with a small NFC chip that keeps a text or a link. |
| **USB Receiver** | It is a USB stick that receives radio, for Radio and Aircraft, such as the RTL-SDR Blog V3 or the Nooelec NESDR SMArt v5. It is also called an RTL-SDR. |
| **Waterfall** | It is a picture of a radio band over time. Bright is strong, and the newest line is at the edge. |

## Making Apps

| Word | What It Means |
| --- | --- |
| **Binding** | It is a key together with what it does and its hint. The part of the kit for another language is also called a binding. |
| **Catalogue** | It is an app with 72 small demos of what the kit can do. The catalogue of the Store is something else: its list of apps. |
| **Component** | It is a ready-made part of a screen, such as a list, a button or a dialog. |
| **Desktop Entry** | It is the small file with the name, the icon and the command of an official app. |
| **Element** | It is a piece of a screen: a text, a row, or a box with other elements in it. |
| **Emulator** | It is a program on your computer that shows the device in a window and runs Qubix OS there. It puts nothing on the device. |
| **Form** | It has fields to fill in, and one of them has the keys. |
| **Headless** | A headless program runs without a window or a display, as tests do. |
| **Kit** | It is the library that apps for Qubix OS are made with. It has text, lists, forms, colours and keys. |
| **Layout** | It is how elements share the room on the screen. |
| **Model** | It is the data of an app and its rules, apart from what is drawn. |
| **Role** | It is a colour by its job, such as `highlight`, instead of a number. Each theme gives it another colour. |
| **Screen** | It is what an app shows at one moment, and what its keys do there. An app has one or more. |
| **Share Code** | It is up to eight letters or digits by which people find an app in the Store. |
| **Snapshot** | It is a saved picture of a screen, which a test compares with the screen of today. |
| **Starter** | It is the small app that `./qubix new` makes for you. |
| **State** | It is what an app remembers while it runs, such as the row that is selected. |
| **Tick** | It is the call that an app gets every so many milliseconds, when it asks for them. |
| **View** | It is the function of an app that says what its screen shows. |
| **Your App** | It is an app that you write. It is a folder on your computer until you install it. |

## The Inside of Qubix OS

| Word | What It Means |
| --- | --- |
| **D-Bus** | It is the socket on which services of Linux, such as Bluetooth, take calls. |
| **Frame** | It is one picture of the screen. |
| **Framebuffer** | It is the memory that Linux shows on the display. |
| **Helper** | It is a small program that does one thing for an app, such as holding the power of a cap. |
| **Interface Revision** | It is the number of the interface between the kit and an app. Both must have the same. |
| **Launcher** | It is the program that has the screen when no app does: Qubix OS or the stock launcher. |
| **Manifest** | It is a file that lists other files with their sizes and checksums, such as those of a release or a backup. |
| **Overlay** | It is a file that tells Linux which hardware is connected to its pins. |
| **Package** | It is the file that installs Qubix OS, for Debian's program `apt`. |
| **Pseudoterminal** | It lets a program believe that it runs in a terminal. |
| **Slot** | It is one of two places on a card for a whole system. One runs while the other is updated. It is only [planned](3-changing-qubix-os/3-system/21-updates-and-images.md#track-2-the-image). |
| **SPI** | It is the set of wires over which the device talks to a chip on a cap. |
| **Stand-In** | It is a small program that plays the part of another in a test, such as `sudo`. |
| **Test Copy** | It is a second Qubix OS on the device, in the folder `~/qubix-dev`, to try a change. `./qubix push` sends it from the computer, and `./qubix stop` ends it. It has its own apps, settings and files. |
| **USB Gadget** | The device is one when it acts as a USB device, such as a keyboard, for a computer. |

## Rules for Names

- Each thing has one name. "Installed Qubix OS" is only for a sentence that also speaks of the test copy.
- A name says where a thing is or what it is for, not by which command it came there.
- Use the word that people know already. Make one up only when there is none.
- A new name goes into this page first, and is explained where a guide uses it first.
- Pages in `1-using-qubix-os/` never mention the test copy, as people who only use the device never meet it.

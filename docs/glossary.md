# Glossary

What the words in Qubix OS and in these pages mean. Each thing has one name, on the screen and in every document.

**On this page:** [on the device](#on-the-device) · [the screens of Qubix OS](#the-screens-of-qubix-os) ·
[radio and sound](#radio-and-sound) · [making apps](#making-apps) · [the inside of Qubix OS](#the-inside-of-qubix-os) ·
[rules for names](#rules-for-names)

## On the Device

| Word | What It Means |
| --- | --- |
| **The Device** | The M5Stack CardputerZero. |
| **Qubix OS** | The system that these pages are about: a home screen and its apps. It is installed on the device and stays there. |
| **Stock Launcher** | The home screen that the device came with. |
| **Side Switch** | The switch on the case with two positions. On **Host** the device uses keyboards, USB sticks and Ethernet. On **Slave** a computer can use the device. |
| **Cap** | A module that plugs into the 14-pin connector of the device. The LoRa cap has LoRa radio and GPS. The CC1101 cap has a radio below 1 GHz and NFC. |
| **Grove Port** | A small socket for sensors and other units. |
| **EXT Power**, **Grove Power** | The 5 volts for a cap, and for the Grove port. |
| **ADB** | The Android Debug Bridge: a program on your computer that copies files to the device and runs commands there, over USB. |
| **Command Line**, **Shell** | A screen where you type commands. The Terminal app has one. |
| **Root**, **`sudo`** | Root is the user who may change everything. `sudo` lets you do one thing as root, after your password. |
| **`apt`** | The program that installs and removes software on Debian, the Linux of the device. |
| **Home Folder**, `~` | The folder with your own files, such as `/home/ada`. |
| **SSH** | A way to use the command line of one computer from another, over a network. |

## The Screens of Qubix OS

| Word | What It Means |
| --- | --- |
| **Home** | The first screen: your apps as tiles, on pages. |
| **tile** | The square of an app on Home. |
| **favourite key** | One of the keys 7, 8, 9 and 0, which opens an app from every page of Home. |
| **All apps** | The list of every app, also those that aren't on Home. **A** on Home opens it. |
| **hidden** | Not on Home. The app is still in All apps. |
| **Quick Controls** | Six settings that you can change at once. **D** on Home opens them. |
| **hint** | A key and what it does, in the bar at the bottom. |
| **app switcher** | The row of open apps. **Fn+Tab** opens it. |
| **official app** | An app from the catalogue of M5Stack. It wasn't made for Qubix OS, but it works there. |
| **Store** | The app that installs other apps. |
| **theme** | The colours of Qubix OS. |
| **clipboard** | The text that you copied last. All apps share it. |
| **Pinyin** | The spelling of Chinese in Latin letters. |
| **Rime** | A program that finds whole Chinese sentences for Pinyin. You can install it once. |
| **macro** | A text or a shortcut that Keyboard types for you. |

## Radio and Sound

| Word | What It Means |
| --- | --- |
| **LoRa** | A radio for short messages over long distances, without a network. |
| **squelch** | Silence while a radio signal is weaker than a level that you set. |
| **ADS-B** | The radio message in which an aircraft says where it is. |
| **tag** | A sticker or card with a small NFC chip that keeps a text or a link. |
| **pairing** | Making two Bluetooth devices known to each other, once. Often both show the same code. |
| **airplane mode** | Wi-Fi and Bluetooth off with one switch. |
| **airtime** | How long a radio sends. The law allows only a part of each hour on some frequencies. |
| **USB receiver** | A USB stick that receives radio, for Radio and Aircraft. It is also called an RTL-SDR. |
| **waterfall** | A picture of a radio band over time: bright is strong, and the newest line is at the edge. |
| **pass** | The minutes in which a satellite is above your horizon. |
| **GPX** | A kind of file for a track, which most map programs open. |
| **codec** | The way in which sound is packed for sending. |
| **Bluetooth LE** | The kind of Bluetooth for keyboards and sensors. Music uses the other kind, Bluetooth Classic. A phone may pair once for each. |

## Making Apps

| Word | What It Means |
| --- | --- |
| **your app** | An app that you write. It is a folder on your computer until you install it. |
| **emulator** | A program on your computer that shows the device in a window and runs Qubix OS there. It puts nothing on the device. |
| **kit** | The library that apps for Qubix OS are made with: text, lists, forms, colours, keys. |
| **screen** | What an app shows at one moment, and what its keys do there. An app has one or more. |
| **view** | The function of an app that says what its screen shows. |
| **component** | A ready-made part of a screen, such as a list, a button or a dialog. |
| **role** | A colour by its job, such as `highlight`, instead of a number. Each theme gives it another colour. |
| **tick** | The call that an app gets every so many milliseconds, when it asks for them. |
| **starter** | The small app that `./qubix new` makes for you. |
| **catalogue** | An app with 72 small demos of what the kit can do. The catalogue of the Store is something else: its list of apps. |
| **state** | What an app remembers while it runs, such as the row that is selected. |
| **element** | A piece of a screen: a text, a row, or a box with other elements in it. |
| **layout** | How elements share the room on the screen. |
| **form** | Fields to fill in, with one that has the keys. |
| **binding** | A key together with what it does and its hint. Also: the part of the kit for another language. |
| **model** | The data of an app and its rules, apart from what is drawn. |
| **snapshot** | A saved picture of a screen, which a test compares with the screen of today. |
| **headless** | Without a window or a display, as tests run. |
| **desktop entry** | The small file with the name, the icon and the command of an official app. |
| **share code** | Up to eight letters or digits by which people find an app in the Store. |

## The Inside of Qubix OS

| Word | What It Means |
| --- | --- |
| **test copy** | A second Qubix OS on the device, in the folder `~/qubix-dev`, to try a change. `./qubix push` sends it from the computer, and `./qubix stop` ends it. It has its own apps, settings and files. |
| **package** | The file that installs Qubix OS, for Debian's program `apt`. |
| **launcher** | The program that has the screen when no app does: Qubix OS or the stock launcher. |
| **framebuffer** | The memory that Linux shows on the display. |
| **frame** | One picture of the screen. |
| **overlay** | A file that tells Linux which hardware is connected to its pins. |
| **USB gadget** | The device when it acts as a USB device, such as a keyboard, for a computer. |
| **SPI** | The wires over which the device talks to a chip on a cap. |
| **D-Bus** | The socket on which services of Linux, such as Bluetooth, take calls. |
| **pseudoterminal** | What lets a program believe that it runs in a terminal. |
| **interface revision** | The number of the interface between the kit and an app. Both must have the same. |
| **helper** | A small program that does one thing for an app, such as holding the power of a cap. |
| **stand-in** | A small program that plays the part of another in a test, such as `sudo`. |

## Rules for Names

- Each thing has one name. "Installed Qubix OS" is only for a sentence that also speaks of the test copy.
- A name says where a thing is or what it is for, not by which command it came there.
- Use the word that people know already. Make one up only when there is none.
- A new name goes into this page first, and is explained where a guide uses it first.
- Pages in `use/` never mention the test copy: who only uses the device never meets it.

# Hardware tests

These tests are for a person with a CardputerZero. GPS, Listener, NFC and Messages need a cap; the others don't. **No test
with a cap has been done yet**: so far, simulated chips have answered. Where a test was tried, its section says so. Each
test stands alone, so do them in any order and stop after any of them.

**On this page:** [safety](#safety) · [before you start](#before-you-start) · [1 Infrared](#1-infrared) ·
[2 GPS](#2-gps) (cap) · [3 Listener](#3-listener) (cap) · [4 NFC](#4-nfc) (cap) · [5 Messages](#5-messages) (cap) ·
[6 Keyboard](#6-keyboard) · [7 Installing in the Store](#7-installing-in-the-store) · [8 Music](#8-music) ·
[9 Settings](#9-settings) · [10 Copying in Files](#10-copying-in-files) · [11 Satellites](#11-satellites) ·
[12 Aircraft](#12-aircraft) · [13 External keyboards](#13-external-keyboards) · [14 Radio](#14-radio) ·
[15 The installed package](#15-the-installed-package)

Write what you saw into the Result column, such as `ok` or what was different.

## Safety

- **Turn the device off before you plug in or remove a cap.** Caps can't be changed while it runs.
- **Never power the LoRa cap without its antenna.** It can break. This also counts for GPS,
  which uses the same cap.
- Nothing here sends by radio, except NFC, whose field reaches a few centimetres. If a later
  version sends over LoRa, the frequency has to be legal where you are: 868 MHz in Europe, 915
  MHz in the USA.
- Keyboard over USB needs the side switch on **Slave**. That turns off Ethernet, the USB-A port and the
  left USB-C port, and ADB drops for some seconds. Do that part of the Keyboard test last, and have another way in,
  such as SSH over Wi-Fi.
- Don't read out or share a GPS track of your home. `--check` never prints a position.

## Before you start

1. Send a test copy: [install it](install.md#install). A developer can use a
   [test copy](qubix.md#which-command-do-i-need) instead, which `./qubix push` sends from the computer.
2. Open a shell **as your own user**, in Qubix's Terminal or over SSH. A shell from `adb shell` is
   root, so it doesn't show whether your user has the permission.
3. Go to the programs: `cd /usr/lib/qubix`, or `cd ~/qubix-dev/bin` for a test copy.

Where a table names a folder such as `~/tracks`, a test copy has it as `~/qubix-dev/home/tracks`.

Each app has a self-check, such as `./qubix-infrared --check`. It prints one line for each thing
it finds and ends by itself. Close the app before you run its check. If a test fails, note:

- everything that `--check` prints,
- the output of `./qubix log` on the computer, which has the raw values,
- what the screen says, or `./qubix screenshot`.

What the lines mean, for every app with a cap:

| Line | Good | Otherwise |
| --- | --- | --- |
| `node`, `port` | `is there, may be used` | `is missing`: a driver isn't loaded. `no permission`: see its group with `ls -l` |
| `power` | `on` | what couldn't be switched |
| `chip` | the chip's name | `NotFound` with `0x00` or `0xFF`: nothing answers, so check that the cap sits right |

SPI needs the line `dtparam=spi=on` in `/boot/firmware/config.txt`. The stock image has it. If
`/dev/spidev0.1` is missing, add the line and restart. **This changes a boot file**: first copy it with
`sudo cp /boot/firmware/config.txt /boot/firmware/config.txt.bak`. To undo, copy it back and restart.

## 1. Infrared

**Needed:** a remote control with buttons, such as one of a TV, and its appliance. No cap.

**Prepare:** nothing. The stock image loads both drivers. If one is missing, load it until the
next restart with `sudo dtoverlay gpio-ir gpio_pin=13` (receiver) or
`sudo dtoverlay gpio-ir-tx gpio_pin=12` (transmitter).

| Step | What you should see | Result |
| --- | --- | --- |
| Run `./qubix-infrared --check` and press a button of the remote within 5 seconds, close to the device | Two `node` lines, `transmitter found, not tried`, `receiver found`, then `first data` with a number of timings, such as 67 | |
| Open Infrared on Home, select the empty button Mute, press `L`, press Mute on the remote | `nec` or `raw` on the button; Enter saves it | |
| Point the device at the appliance and press Enter | The appliance reacts as to its remote | |
| Learn a volume button, then hold Enter for 2 seconds | The volume keeps changing, and stops when you let go | |

**If it fails:** nothing arrives: try the remote from another side and at 10 cm. The appliance
doesn't react: look at the transmitter through a phone's camera while sending; it may show a
faint light.

## 2. GPS

**Needed:** the LoRa cap **with its antenna**, and the open sky or a window. A GPS unit in the
Grove port works too, but not together with the cap: both use the same serial port.

**Prepare:** turn the device off, plug in the cap, turn it on.

| Step | What you should see | Result |
| --- | --- | --- |
| Run `./qubix-gps --check` | `power on`, `console not on this port`, some `sentence` lines such as `$GNGGA`, and more than 0 sentences | |
| Open GPS | Numbers, not `The GPS says nothing.` Satellites in view rise within a minute or two | |
| Wait outside, up to 15 minutes the first time | A fix, with speed, altitude and course | |
| Press Enter, walk 200 m, press Enter | The trail on the left; a notification with the name of the saved track. The file is in `~/tracks` | |
| Record again, hold Esc to go Home, open another app for a minute, come back | The recording went on | |

**If it fails:** 0 bytes: no power, or the receiver isn't on this port. Bytes but 0 sentences:
the speed is wrong. `console` names `cmdline.txt`: the system itself uses the port. Then turn it off in
`sudo raspi-config`, Interface Options, Serial Port: no login shell, hardware on. **This changes
boot files**; choose the login shell again there to undo it.

## 3. Listener

**Needed:** the CC1101 cap, and something that sends at 433.92 MHz, such as a weather sensor, a
doorbell or a garage remote. The app only listens.

**Prepare:** turn the device off, plug in the cap, turn it on.

| Step | What you should see | Result |
| --- | --- | --- |
| Run `./qubix-listener --check` | `chip CC1101, version 0x14`, five `signal` lines around -110 to -80 dBm, `state 0x0D` | |
| Open Listener | Six channels, each with a bar that moves a little | |
| Select 433.92 and press the button of the sender a few times | The bar jumps while it sends | |
| Press `C` for Scope, then again for Bursts, and send again | A high bar over "now" in Scope, a new row in Bursts | |
| Press Enter | The line says what was saved. The file is in `~/sub-ghz` | |
| Quit with Esc and use Home for a minute | **The display still changes.** If it stands still, note it, and run `echo 1 > /sys/class/leds/ext_5v_out/brightness` over SSH | |

**If it fails:** the signal never moves although the sender works: note which channel and the
distance.

## 4. NFC

**Needed:** the CC1101 cap, a blank NTAG213, 215 or 216 tag that you may overwrite, and a phone
that reads NFC tags.

**Prepare:** turn the device off, plug in the cap, turn it on. The chip needs an overlay, which
root loads. Open NFC once: it asks for your password and loads the overlay, until the app ends.
`--check` only looks and never asks, so for `--check` load it by hand, until the next restart:

```
sudo dtoverlay spi0-spidev2-gpio22-overlay
```

To undo it without a restart: `sudo dtoverlay -r spi0-spidev2-gpio22-overlay`. Do that before you use the LoRa cap.

| Step | What you should see | Result |
| --- | --- | --- |
| Open NFC before you load the overlay by hand | `The NFC cap needs your password`. After the right one `Setting up the cap`, then `Hold a tag near the cap` | |
| Quit, open it again and press Esc in the prompt | The screen says why there is no reader | |
| Load the overlay by hand and run `./qubix-nfc --check` | `chip ST25R3916, identity 0x2A` (0x28 to 0x2F are good), `supply` near 5000 mV | |
| Open NFC | `Hold a tag near the cap` | |
| Hold the blank tag flat on the cap | Its type and ID within a second. Take it away: the screen waits again | |
| Press `N`, type `Doors open at 6`, Enter; choose the tag, confirm, hold the tag still | `Written and verified` | |
| Read the tag with the phone | The phone shows the text | |
| Write a web link on a tag with the phone and hold it at the cap | The whole address. Enter asks before it opens it | |
| Hold a bank or travel card at the cap | It is seen but not read, and nothing is written | |
| Take the tag away in the middle of writing | A message that the tag is gone, not `Written and verified` | |
| Quit with Esc and use Home for a minute | The display still changes, as after Listener | |

Sharing by tap isn't built for the cap: `Tap isn't built for this cap yet` is right.

**If it fails:** the chip answers but no tag is seen: try all places of the cap, and a second tag.
Note the supply, and the log's lines with `nfc:`.

## 5. Messages

**Needed:** the LoRa cap **with its antenna**. It only listens for now: sending waits for
verified radio rules, so a second device can't receive anything from it either.

**Prepare:** turn the device off, plug in the cap, turn it on. If you loaded NFC's overlay since the last restart,
remove it as above.

| Step | What you should see | Result |
| --- | --- | --- |
| Run `./qubix-messages --check` | `antenna its switch is on` (the older cap has none), `chip SX1262` with a status of 0x20 to 0x2F, `errors 0x0000`, five `signal` lines around -120 to -90 dBm | |
| Open Messages | The chat, not `No radio.` | |
| Type a text and press Enter | `Not sent: region unverified`. That is right for now | |
| Open GPS, go Home, open Messages, quit GPS from the app switcher | Messages keeps its radio: both apps share the cap's power, and the last one turns it off | |
| Quit both, then run `cat /sys/class/leds/ext_5v_out/brightness` | `0`, as before | |
| Run `sudo apt install codec2`, open Messages, press Tab and hold Space | `Not sent: region unverified`, at once. The microphone stays off | |

**Voice, without the radio.** Nothing here sends, and the cap isn't needed. Install the program first:
`sudo apt install codec2`. Use headphones, or the
speaker reaches the microphone and howls.

First only the sound, over SSH or in Terminal. Speak for ten seconds:

```sh
timeout 10 parec --raw --format=s16le --channels=1 --rate=8000 --latency-msec=50 |
    c2enc 1300 - - | c2dec 1300 - - |
    pacat --playback --raw --format=s16le --channels=1 --rate=8000 --latency-msec=50
```

Then the app with a simulated peer, as an app of its own on Home:

```sh
app=~/qubix-dev/home/.local/share/qubix/apps/voice-try
mkdir -p $app
printf '#!/bin/sh\nQUBIX_LORA_SIM=peer exec ~/qubix-dev/bin/qubix-messages\n' > $app/app
chmod +x $app/app
echo 'name = voice-try' > $app/app.conf
```

| Step | What you should see and hear | Result |
| --- | --- | --- |
| Run the command above and speak | Your voice, thin but clear enough to follow. Note what you can't understand | |
| Close Qubix, start it again, open voice-try, press Tab and wait 16 seconds | `Listening / Peer` with moving bars, and a made-up voice without words for 3 seconds. Note clicks and gaps | |
| Hold Space at once after Tab and count to five, then release | The bars follow your voice. About a second later the peer says it back, from `one` to `five` | |
| Tap Space for a moment and say one word | The word comes back whole. Note if its start is missing | |
| Hold Space for 8 seconds | `Talk limit: 6 s per turn` | |
| Talk, press Tab, open Editor before the answer | The answer sounds there too | |
| Run `top` during a turn | Note CPU and RES of `qubix-messages`, `c2enc`, `c2dec`, `parec` and `pacat` | |
| Leave Radio, run `pgrep parec` | Nothing: the microphone is off | |
| `rm -r $app` | voice-try is gone from Home after a restart of Qubix | |

**If it fails:** `PinTaken`: the overlay of NFC is still loaded. `RadioStuckBusy` or `errors` other
than 0: note the number.

## 6. Keyboard

**Needed:** a computer and a USB data cable. This test cuts ADB for some seconds at its start and its end.

**Have a second way in,** such as SSH. In a first try ADB didn't come back until the cable was plugged in again. The step needs root, so the app asks for your
password. Esc there changes nothing, and is safe to try now.

**Prepare:** set the side switch to **Slave** and connect the right USB-C port. Have SSH over Wi-Fi
open as another way in. Run `./qubix-keyboard --check` first: it only looks.

| Step | What you should see | Result |
| --- | --- | --- |
| `./qubix-keyboard --check` | The controller, `g1 has the controller`, no `left over` line, and what sudo says | |
| Open Keyboard, USB cable, Enter, then Esc | `Keyboard over USB needs your password`. After Esc the list says `Password needed` | |
| Again, with a wrong password | About two seconds of `Checking`, then `Wrong password. 2 tries left.` | |
| Type the right password and press Enter | `Setting up USB`, and after about 5 to 10 seconds a session. A computer may first ask to allow the accessory | |
| Type in an editor on the computer, also with Shift | The same text, no key that stays down | |
| Fn+Space, Mouse: move and click | The pointer moves and clicks | |
| Esc to end | The computer loses the keyboard. ADB is back within a minute: `adb devices` on the computer lists the device | |
| Start a session again and pull the cable | `Connection lost`, back in the list | |
| Set the switch back to Host | Ethernet and the USB ports work again | |

**If ADB doesn't come back:** unplug the cable, wait 5 seconds, plug it in again. If that doesn't
help, restart the device: the gadget is as before after a restart.

### Over Bluetooth

**Needed:** a laptop and a phone. No cable, no password. The switch stays on **Host**. On Dec 22, 2026 an iPhone paired and
was typed on. The rest is to try.

**Prepare:** turn Bluetooth on in Settings, Wireless. In Terminal, run `bluetoothctl show` and note Pairable, PairableTimeout and
Discoverable. Open an editor on the laptop, so that a wrong key does no harm.

**A laptop**

| Step | What you should see | Result |
| --- | --- | --- |
| `./qubix-keyboard --check` | `bluetooth`: ready, and the name of this device | |
| Open Keyboard, Bluetooth LE, Enter | The name to choose, and `Waiting for a computer` | |
| On the laptop add a Bluetooth device and choose the name | It is shown as a keyboard. Here: `Let … use this as its keyboard?` and a code, the same on both | |
| Press Enter, which is **No** | The laptop says that it failed. `bluetoothctl devices` doesn't list it | |
| Esc, Enter, and pair again. Choose **Allow** with C and Enter | A session within a few seconds, with the laptop's name at the top | |
| Type, also with Shift, and hold a letter for two seconds | The same text. The letter repeats and stops at once when you let go | |
| Fn+Space, 2: move, click, drag with D, scroll | The pointer follows without long pauses | |
| Fn+Space, 3: Q, S, D | Play or pause and the volume, on the laptop | |
| Fn+Space, 5: send a long text, and press Esc in the middle | It stops, and no key repeats on the laptop | |
| Hold a letter and press Fn+Tab to another app | The letter stops on the laptop. Nothing that you type there reaches it | |
| Back to Keyboard, type | It types at once: the connection stayed | |
| Esc | The laptop loses the keyboard. `bluetoothctl show` has the values from before | |
| Enter on the laptop's line in the list | It connects within some seconds, by itself or after you choose it on the laptop. No question | |
| Turn Bluetooth off on the laptop while a letter is held | `Connection lost`, and the letter stops on the laptop | |
| Start a long macro and turn Bluetooth off on the laptop. Turn it on and reconnect | The macro doesn't go on | |
| `bluetoothctl power off`, then Enter on the laptop's line | `Bluetooth is off`. It stays off | |
| Power on, connect, hold a letter, and end the app from another shell with `pkill -9 qubix-keyboard` | Note whether the letter stops on the laptop, and after how long | |

**A phone**

| Step | What you should see | Result |
| --- | --- | --- |
| Pair the phone in the same way, with the laptop still saved | The question, with a code or `It shows no code. Is it yours?` The phone's name may only come once it has paired | |
| Type in a note, change the volume | Both work. An iPhone needs AssistiveTouch for the mouse | |
| Esc, then Enter on the laptop's line, with Bluetooth on the phone on | The laptop connects. The phone gets no key, also when it connects by itself | |
| Look at the phone's list of devices before and after pairing | `… Keyboard` before. Note the name after it, and whether Music has a line of its own | |
| Play music from the phone in Music, then type on the **laptop** with Keyboard for five minutes | No gaps in the sound, no lost or repeated letters | |
| The same with the phone for both. Then Esc in Keyboard | The music goes on | |
| While Keyboard waits for a computer, connect the phone for Music | It connects and plays | |
| D on the phone's line, Enter | `Forgotten`. Remove this device on the phone too. After that it pairs again | |
| If the phone plays through Music: pair it there first, then here | It pairs once more: music and the keyboard pair separately. If the phone doesn't ask again, the question here says `It has paired before`. After a No Music still works | |

**If it fails:** note the notice in the list, the system of the computer, and
`journalctl -u bluetooth -n 50`. Take addresses out before you share it.

## 7. Installing in the Store

*Checked on Dec 22, 2026: the prompt, Esc, a wrong password, an installation and a removal. The other steps are open.*

**Needed:** a network, and the password of your user. The Store installs and removes a real package.

| Step | What you should see | Result |
| --- | --- | --- |
| Open Store, the official catalogue, choose a small app, Enter, Enter | The download, then `Installing … needs your password` with your user's name | |
| Type three characters, go Home and come back | The field is empty: `Type it again.` | |
| Press Esc | `Cancelled. Nothing changed.` | |
| Start again and type a wrong password | About two seconds of `Checking`, then `Wrong password. 2 tries left.` | |
| Type the right one | apt's progress, then `Installed` with the version | |
| Remove the app at once | It asks `Remove`, but not for the password | |
| Run `./qubix log` on the computer | The password is nowhere in it | |

**If it fails:** note the line under the message, which has `sudo`'s own words.

## 8. Music

**Needed:** a few songs of your own, wired headphones, a laptop and a phone. The songs by ear, on the speaker and with
headphones, are still to try.

**Prepare:** copy an album with a cover to the Music folder: `adb push` it to `~/Music`, or to
`~/qubix-dev/home/Music` for a test copy. Turn Bluetooth on in
Settings, Wireless. Start with a low volume.

**Songs**

| Step | What you should see and hear | Result |
| --- | --- | --- |
| Open Music and press Enter | The songs within a few seconds, with title, artist, length and small covers | |
| Choose one and press Enter | It plays within some seconds, from its first sound. The cover has its own colours | |
| Press V three times | Cassette, record, minimal. The moving parts don't stutter, and neither does the sound | |
| Press Space, wait, press Space | It pauses at once and goes on from the same place | |
| Press C, then Z, wait 5 seconds, press Z | The next song, the one before, and then this one from its start | |
| Let a song end | The next one follows without a gap | |
| Press F and X, then Fn+S and Fn+D | Louder and quieter, and one number for both | |
| Hold Esc, open Editor and type | The music goes on. Fn+Tab shows Music as running | |
| Run `top` in Terminal while it plays | Note the CPU and RES of `qubix-music`, `ffmpeg` and `pacat`, once with Music in front and once behind | |

**Headphones**

| Step | What you should see and hear | Result |
| --- | --- | --- |
| Run `cat /proc/bus/input/devices` | One device whose name says headphone or jack, with a line `B: SW=`. Note both lines | |
| Plug them in, play a song, pull them out | The song pauses at once: `Headphones out: paused.` The speaker stays silent | |
| Press Space | It goes on from the speaker | |

**Another device.** Do this with the laptop, then with the phone. On Dec 22, 2026 an iPhone paired, but it lost the
connection as soon as it played, because [Wi-Fi gave Bluetooth no time](device.md#checked-on-a-device). The package now changes that.
**To try again:** install the new package and restart the device. `ls /usr/lib/firmware/updates/brcm` then lists one file.

| Step | What you should see and hear | Result |
| --- | --- | --- |
| Run `bluetoothctl show` and note Discoverable and Pairable | Usually `no` and `no` | |
| In Music press S, choose Bluetooth, press Enter | `visible 3:00`, counting down, and the name of this device | |
| Choose that name on the other device | The question, with the same code as over there | |
| Press Esc | The other device says that it failed. `bluetoothctl devices` doesn't list it | |
| Choose the name again | Nothing asks: a refused device waits for the next time | |
| Press Enter to stop, Enter to start, and choose the name again. Allow it | It connects, and `visible` goes | |
| Run `bluetoothctl show` again | Discoverable and Pairable as before | |
| Play a song here, then start one there | The song here pauses. The other one sounds, with its title, artist and time | |
| Press Space, Space, C and Z | It pauses, goes on and skips over there | |
| Pull out the headphones while it plays | `Headphones out.` and silence. Space brings the sound back | |
| Press Enter on a song here | It plays, and the other device pauses | |
| Turn Bluetooth off on the other device while it plays | Music shows the song from here again, paused | |
| Connect it again from over there | No question, and it plays | |
| Run `bluetoothctl power off` and press S in Music | `Bluetooth is off.` Music doesn't turn it on | |

**If it fails:** `You may not use Bluetooth here.`: note what `id` prints. No sound from another device:
note `wpctl status -n` while it should play. If the connection ends, note what `sudo dmesg | grep -c 'continuation frame'`
prints: more than a few mean that Wi-Fi still talks over Bluetooth.

## 9. Settings

**Needed:** no cap. A second way in, such as the USB cable while you test Wi-Fi, and Wi-Fi while you test
ADB. Bluetooth headphones or a keyboard for one step.

**What can go wrong:** you lose the connection that you use the device with. The keys of the device always
work, so turn the same switch on again there. After a restart ADB comes back only if it was on.

| Step | What you should see | Result |
| --- | --- | --- |
| Wireless: Z on Wi-Fi, wait, then C | `Off`, the bars go, then they come back within half a minute | |
| Z and C on Bluetooth, then open Bluetooth devices | The list says that Bluetooth is off, then shows this device's name | |
| C on Airplane mode, then C on Bluetooth | Both radios off. Then Bluetooth is on, Wi-Fi stays off and Airplane mode is off | |
| Networks: Enter on a network, type a wrong password | `The password doesn't fit.`, and the network isn't saved | |
| The same with the right password | `Joined`. A test copy may ask for your account's password first; Qubix OS doesn't. After a restart it joins by itself | |
| Tab on it, Forget | It loses `saved` | |
| Bluetooth devices: Enter on headphones that wait for pairing | `connected`. Music plays through them | |
| Date and time: another time zone, then yours again | The clock changes within a minute | |
| Z on Set by network, set the time an hour back, then C | The clock follows, and goes right again by itself | |
| Wired: Z on ADB, answer Turn off, then C | `adb devices` on the computer loses the device, then lists it | |
| Device, Updates: Enter | The number of updates. **Install them only if you want to**: it can take more than an hour | |
| Power: Restart | The device restarts | |

**The screen and its picture**

| Step | What you should see | Result |
| --- | --- | --- |
| Press Fn+J on Home, in an app of Qubix and in an official app | A notice twice, then a short blink. Files has three pictures in `screenshots` | |
| Set Screen timeout to 30 s, open Terminal and wait | The backlight goes off. The first letter turns it on and isn't typed, the next one is | |
| The same in an official app, on Home and on the lock screen | The same | |
| Play music, and wait | The screen goes off and the music plays on | |
| Open Camera and wait a minute | The screen stays on | |
| Let it go dark, then `./qubix stop` | The stock launcher comes with the light on | |

**The 5 V outputs, without a cap and with nothing in the Grove port:** note
`cat /sys/class/leds/ext_5v_out/brightness` first. Z and C on EXT power change it between 0 and 255, the
same with `grove_5v_out` and Grove power. At the end put both back as they were.

## 10. Copying in Files

**Needed:** a file of about 500 MB, such as one made with `head -c 500M /dev/urandom > big` in Terminal.
A USB stick for the last two steps. Use copies of your files, not the only ones.

| Step | What you should see | Result |
| --- | --- | --- |
| Choose a small file, Ctrl+C, open another folder, Ctrl+V | It is there at once, selected. The original is still in its place | |
| Press Ctrl+V again | `This name is taken`. Enter gives a second one with a 2 in its name | |
| Choose `big`, Ctrl+C, another folder, Ctrl+V | A bar that moves. Note how long it takes, and whether it waits at `Waiting for the disk` | |
| During such a copy hold Esc, open another app, come back | The bar has gone on | |
| Start it again and press Esc in the middle | `Cancelled, nothing changed`, within a second. Press `.`: no hidden file is left | |
| Choose `big`, Ctrl+X, another folder, Ctrl+V | It moves at once: the disk is the same | |
| Mount the stick on a folder in `~`, and move `big` there | A bar, then `big` is on the stick and gone here | |
| Copy more than the stick holds | `The disk is full`, and nothing new on the stick | |

## 11. Satellites

**Needed:** a network, once, and for the last steps a clear evening.

**Prepare:** nothing. If you did the [GPS test](#2-gps), the place is there already.

| Step | What you should see | Result |
| --- | --- | --- |
| Open Satellites | `U` for data and `P` for a place, whatever is missing | |
| Press P, choose By hand, type your place, press Enter | A mark at By hand. A place such as `95 0` is refused | |
| Press U, then Enter | Three lists, one after another, each with its number of satellites and `0 s old` | |
| Press Enter again at once | It says that the lists are new and when it can fetch again | |
| Press Esc | `Searching`, then passes. Note how many seconds it takes, and RES of `qubix-satellites` in `top` | |
| Turn the network off, quit and open the app again | The same passes, without a network | |
| Compare a pass of the space station with a web site for your place | Times within some seconds, and the same directions | |
| Open a pass by eye shortly before it starts, and go outside | The countdown ends, the dot moves, and the satellite is where the dot is | |

**If it fails:** all passes at a wrong time: note what `date` prints. `curl isn't installed.`:
`sudo apt install curl`.

## 12. Aircraft

**Needed:** a USB receiver with an RTL2832U chip, an antenna for 1090 MHz, and a window with much
sky. A whip antenna of 6.9 cm, or the shortest that came with the receiver, is enough. The app only receives.

**Prepare:** install the program with `sudo apt install rtl-sdr`. Set the side switch to **Host**, and plug the
receiver into the USB-A port.

| Step | What you should see | Result |
| --- | --- | --- |
| Before the installation, open Aircraft | `rtl-sdr isn't installed.` and the command | |
| Before you plug the receiver in, open Aircraft | `No USB receiver.` | |
| Plug it in and wait 10 seconds | It starts by itself | |
| Quit the app and run `./qubix-aircraft --check` as your own user | `receiver works`, and after ten seconds the number of lines with a right checksum. `The receiver may not be used.` means a missing permission: note what `id` prints | |
| Open Aircraft and press P | The place from GPS or Satellites | |
| Look at the radar for some minutes | Arrows with trails that move smoothly. None jumps | |
| Press C and compare one with an aircraft you see, or with a web site | The same call sign, and nearly the same altitude and direction | |
| Choose one, press Enter | `Look` says where in the sky it is. Look there | |
| Run `top` in Terminal while Aircraft is behind it, then over SSH while it is in front | Behind: no `rtl_adsb`. In front: note CPU and RES of `rtl_adsb` and `qubix-aircraft` | |
| Pull out the receiver, wait, and plug it in again | It says that the receiver is gone, and goes on by itself | |
| Note the battery before and after ten minutes | | |

**If it fails:** 0 lines: the antenna or its place. Many lines but few with a right checksum: that is normal for noise.
`The receiver is in use.`: maybe the driver for television holds it. Note what `lsmod | grep dvb` prints.

## 13. External keyboards

**Needed:** a USB keyboard, a Bluetooth keyboard, or both. The side switch on **Host** for USB.
**What can go wrong:** nothing. The keys of the device always work. So far only simulated keyboards have been tried.

| Step | What you should see | Result |
| --- | --- | --- |
| Open Terminal and plug in the USB keyboard | It types at once. `./qubix log` has `external keyboards: 1` | |
| Type every symbol, with and without Shift | The characters that a US keyboard has there | |
| Press Caps Lock and type | Capital letters, and the light is on | |
| Hold a letter, and pull the cable meanwhile | The letter repeats and stops | |
| Press the logo key with Tab, H and J | The app switcher, help, and a picture in `screenshots` | |
| Press the volume keys | The volume changes. If not, note what `cat /proc/bus/input/devices` prints for the keyboard | |
| Open an official app and use it, then hold Esc for 3 seconds | It gets the keys. Then you are Home | |
| Settings, Wireless, Bluetooth devices: pair the Bluetooth keyboard | A code to type on it, then `connected`, and it types | |
| Leave it until it sleeps, then press a key | After a moment it types again | |
| Let the screen go dark and press a key | The screen comes on, and the key isn't typed | |
| Settings, Keys: Z on External keyboards | The keyboard does nothing more. C brings it back | |

## 14. Radio

**Needed:** the USB receiver of the test before, with an antenna for FM broadcast. A wire of 75 cm is enough. It only
receives.

**Prepare:** as for [Aircraft](#12-aircraft). Know the frequency of one local FM station.

| Step | What you should see or hear | Result |
| --- | --- | --- |
| Run `./qubix-radio --check` as your own user | `receiver works`, and close to 1.44 million samples a second. Much less means that the USB port or the processor is too slow | |
| Open Radio, type your station such as `98.5`, press Enter | Its sound, with a hump in the middle of the spectrum | |
| Listen for five minutes | No gaps, clicks or growing delay. The sound is neither dull nor sharp | |
| Look at the middle of the hump | It is at the mark. If all stations stand to one side, note by how many kHz | |
| Press N some times, then B | It stops at stations that you can hear, and not beside them | |
| Hold C for some seconds and let go | The numbers run, and the sound is back within half a second | |
| Press Enter, N, type a name, Enter. Quit and open the app again | It plays the same station. The name is in the list | |
| Type `121.5` or an airport's frequency near you, press F and X | AM and silence, or a voice. With squelch `off`, noise | |
| Use NFM with a handheld radio, if you may use one | The voice is clear. Silence when it stops sending | |
| Hold Esc, open Editor and type for a while | The sound goes on without gaps | |
| Open Aircraft | `radio lets go of the receiver.`, and Aircraft works within three seconds | |
| Hold Esc | Radio goes on by itself | |
| Pull out the receiver, wait, and plug it in again | It says that the receiver is gone or missing, and goes on by itself | |
| Press Space, then run `pgrep rtl_tcp` in Terminal. Again after quitting Radio | Nothing | |
| Run `top` over SSH, with Radio in front and behind | Note CPU and RES of `rtl_tcp` and `qubix-radio` | |
| Play with headphones, and over Bluetooth | The sound follows, as in Music | |

**If it fails:** `starting` that doesn't end: run `rtl_test` in Terminal and note what it prints. A station that is
everywhere: the signal is too strong, so take a shorter antenna and note it.

## 15. The installed package

**Needed:** the package from `./qubix package`, ADB or SSH, and ten minutes. **What can go wrong:** the screen stays empty. Then run
`qubix launcher set stock --now` over ADB. If that doesn't help, `apt-get remove qubix-os` and a restart of the device.

| Step | What you should see | Result |
| --- | --- | --- |
| [Install it](install.md#install) while the stock launcher runs | The stock launcher goes on. `qubix launcher status` says Stock twice | ok |
| Look for the Qubix tile, without a restart | Its picture, beside Settings | ok |
| Open the tile | The greeting of Qubix OS within three seconds. Nothing of the stock launcher flickers through | ok, 0.7 s |
| Open Network and Settings, Wireless, Networks | The networks around you, without a password prompt | ok. Joining one is to try |
| Play music | Sound | The device played it. Listen to it with the [Music tests](#8-music) |
| Settings, Launcher, Stock launcher | A question, then the stock launcher | ok, 4.5 s |
| Open the tile, then Settings, Launcher: C on Start with. Restart from Settings, Power | The device restarts without a password, into Qubix OS. **Look at the display itself:** a screenshot doesn't show whether the picture gets there | ok, tried by the owner after a fix. Before it the display kept the maker's logo |
| Leave it for two minutes, let the screen go dark, press a key | It wakes. The keys work | ok with written key events. Try a real key |
| `pkill -KILL -x qubix-system` over ADB | Qubix OS is back after a second | ok |
| The same, until it has ended four times within a minute | The stock launcher comes back. `qubix launcher status` tells the reason | ok |
| `./qubix push`, then `./qubix stop` | The launcher from before comes back | ok |
| Home and All apps in Qubix OS | The official apps, and no tile for Qubix itself | ok |
| `./qubix package --install` while Qubix OS runs, then one restart | Qubix OS goes on until the restart, and is back after it with Wi-Fi connected | ok, 50 s |
| Look at the Qubix tile in the stock launcher | A cube in three colours | ok |
| Set Qubix again, then `apt-get remove qubix-os` over ADB | The stock launcher at once, and after a restart. Its Qubix tile is gone | ok, without the restart |

The results are from Dec 22, 2026, over ADB with written key events.

---

[README](../README.md#documentation) · [Using Qubix OS](user-guide.md) · [Building](building.md) · [Making apps](make-apps.md) · [The ./qubix command](qubix.md) · **Hardware tests** · [Device](device.md)

# Hardware Tests

Tests for a person with a CardputerZero in the hand. Each stands alone: do them in any order, and stop after any of them.

**No test with a cap has been done yet.** So far simulated chips have answered. When you do a test, write what you saw into the Result column, such as `ok` or what was different. An empty Result means that nobody has noted one.

## What Is Still Open

| Test | State | What It Needs |
| --- | --- | --- |
| [1. Infrared](#1-infrared) | Open | A remote control and its appliance. |
| [2. GPS](#2-gps) | Open | The LoRa cap with its antenna, or a GPS unit for the Grove port. Open sky. |
| [3. Listener](#3-listener) | Open | The CC1101 cap, and something that sends at 433.92 MHz. |
| [4. NFC](#4-nfc) | Open | The CC1101 cap, a blank NTAG tag, a phone that reads tags. |
| [5. Messages](#5-messages) | Open. A turn of talk with the simulated radio was tried, but nobody has listened to it. | The LoRa cap with its antenna. For the voice only headphones. |
| [6. Keyboard](#6-keyboard), USB | Open. A first try failed, and the app was changed since. | A computer, a USB data cable, SSH as a second way in. |
| [6. Keyboard](#over-bluetooth), Bluetooth | Partly: works with a Mac, also with Music at the same time. An iPhone doesn't show it in its list. | A laptop and a phone. |
| [7. Installing in the Store](#7-installing-in-the-store) | Partly: two steps are open. | A network, and your password. |
| [8. Music](#8-music) | Partly: music from an iPhone over Bluetooth works. Listening to your own songs and pulling out headphones are open. | Songs, wired headphones, a laptop, a phone. |
| [9. Settings](#9-settings) | Partly: pictures and the screen timeout were tried. Radios, networks, clock, ADB and 5 V are open. | A second way in, Bluetooth headphones. |
| [10. Copying in Files](#10-copying-in-files) | Partly: a big file was copied in the background, and a copy cancelled. The USB stick is open. | A file of 500 MB, a USB stick. |
| [11. Satellites](#11-satellites) | Partly: the lists and the passes came. Comparing them with the sky is open. | A network once, a clear evening. |
| [12. Aircraft](#12-aircraft) | Open | A USB receiver with an RTL2832U chip, an antenna for 1090 MHz. |
| [13. External keyboards](#13-external-keyboards) | Open: only a keyboard that Linux simulates was tried. | A USB or a Bluetooth keyboard. |
| [14. Radio](#14-radio) | Open | The same USB receiver, an antenna for FM. |
| [15. The installed package](#15-the-installed-package) | Done. Joining a network, a real key and listening are left. | The package, ADB or SSH. |

## Safety

- **Turn the device off before you plug in or remove a cap.** Caps can't be changed while it runs.
- **Never power the LoRa cap without its antenna.** It can break. This also counts for GPS,
  which uses the same cap.
- No cap sends in these tests, except NFC, whose field reaches a few centimetres. If a later
  version sends over LoRa, the frequency has to be legal where you are: 868 MHz in Europe, 915
  MHz in the USA.
- Keyboard over USB needs the side switch on **Slave**. That turns off Ethernet, the USB-A port and the
  left USB-C port, and ADB drops for some seconds. Do that part of the Keyboard test last, and have another way in,
  such as SSH over Wi-Fi.
- Don't read out or share a GPS track of your home. `--check` never prints a position.

## Before You Start

1. [Install Qubix OS](../1-using-qubix-os/1-install.md#install), or send a [test copy](../2-making-apps/06-qubix-command.md#send-a-test-copy) from your computer with `./qubix push`.
2. Open a shell **as your own user**, in Qubix's Terminal or over SSH. A shell from `adb shell` is
   root, so it doesn't show whether your user has the permission.
3. Go to the programs: `cd /usr/lib/qubix`, or `cd ~/qubix-dev/bin` for a test copy.

Where a table names a folder such as `~/tracks`, a test copy has it as `~/qubix-dev/home/tracks`.

Apps for hardware have a self-check, such as `./qubix-infrared --check`. It prints one line for each thing
it finds and ends by itself. Close the app before you run its check. If a test fails, note:

- Everything that `--check` prints,
- What `./qubix log` prints on the computer, which has the raw values,
- What the screen says. `./qubix screenshot` on the computer saves a picture of it.

What the lines mean, for every app with a cap:

| Line | Good | Otherwise |
| --- | --- | --- |
| `node`, `port` | `is there, may be used` | `is missing`: a driver isn't loaded. `no permission`: see its group with `ls -l`. |
| `power` | `on` | What couldn't be switched. |
| `chip` | The Chip's Name | `NotFound` with `0x00` or `0xFF`: nothing answers, so check that the cap sits right. |

SPI needs the line `dtparam=spi=on` in `/boot/firmware/config.txt`. The stock image has it. If
`/dev/spidev0.1` is missing, add the line and restart. **This changes a boot file**: first copy it with
`sudo cp /boot/firmware/config.txt /boot/firmware/config.txt.bak`. To undo, copy it back and restart.

## 1. Infrared

**Needed:** a remote control with buttons, such as one of a TV, and its appliance. No cap.

**Prepare:** nothing. The stock image loads both drivers. If one is missing, load it until the
next restart with `sudo dtoverlay gpio-ir gpio_pin=13` (receiver) or
`sudo dtoverlay gpio-ir-tx gpio_pin=12` (transmitter).

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-infrared --check` and press a button of the remote within 5 seconds, close to the device. | `node` lines, `transmitter found, not tried`, `receiver found`, then `first data` with a number of timings, such as 67. | |
| 2 | Open Infrared on Home, select the empty button Mute, press `L`, press Mute on the remote. | `nec` or `raw` on the button; Enter saves it. | |
| 3 | Point the device at the appliance and press Enter. | The appliance reacts as to its remote. | |
| 4 | Learn a volume button, then hold Enter for 2 seconds. | The volume keeps changing, and stops when you let go. | |

**If it fails:** nothing arrives: try the remote from another side and at 10 cm. The appliance
doesn't react: look at the transmitter through a phone's camera while sending; it may show a
faint light.

## 2. GPS

**Needed:** the LoRa cap **with its antenna**, and the open sky or a window. A GPS unit in the
Grove port works too, but not together with the cap: both use the same serial port.

**Prepare:** turn the device off, plug in the cap, turn it on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-gps --check` | `power on`, `console not on this port`, some `sentence` lines such as `$GNGGA`, and more than 0 sentences. | |
| 2 | Open GPS | Numbers, not `The GPS says nothing.` Satellites in view rise within a minute or two. | |
| 3 | Wait outside, up to 15 minutes the first time. | A fix, with speed, altitude and course. | |
| 4 | Press Enter, walk 200 m, press Enter. | The trail on the left; a notification with the name of the saved track. The file is in `~/tracks`. | |
| 5 | Record again, hold Esc to go Home, open another app for a minute, come back. | The recording went on. | |

**If it fails:** 0 bytes: no power, or the receiver isn't on this port. Bytes but 0 sentences:
the speed is wrong. `console` names `cmdline.txt`: the system itself uses the port. Then turn it off in
`sudo raspi-config`, Interface Options, Serial Port: no login shell, hardware on. **This changes
boot files**; choose the login shell again there to undo it.

## 3. Listener

**Needed:** the CC1101 cap, and something that sends at 433.92 MHz, such as a weather sensor, a
doorbell or a garage remote. The app only listens.

**Prepare:** turn the device off, plug in the cap, turn it on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-listener --check` | `chip CC1101, version 0x14`, five `signal` lines around -110 to -80 dBm, `state 0x0D`. | |
| 2 | Open Listener | Six channels, each with a bar that moves a little. | |
| 3 | Select 433.92 and press the button of the sender a few times. | The bar jumps while it sends. | |
| 4 | Press `C` for Scope, then again for Bursts, and send again. | A high bar over "now" in Scope, a new row in Bursts. | |
| 5 | Press Enter | The line says what was saved. The file is in `~/sub-ghz`. | |
| 6 | Quit with Esc and use Home for a minute. | **The display still changes.** If it stands still, note it, and run `echo 1 > /sys/class/leds/ext_5v_out/brightness` over SSH. | |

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

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open NFC before you load the overlay by hand. | `The NFC cap needs your password`. After the right one `Setting up the cap`, then `Hold a tag near the cap`. | |
| 2 | Quit, open it again and press Esc in the prompt. | The screen says why there is no reader. | |
| 3 | Load the overlay by hand and run `./qubix-nfc --check`. | `chip ST25R3916, identity 0x2A` (0x28 to 0x2F are good), `supply` near 5000 mV. | |
| 4 | Open NFC | `Hold a tag near the cap` | |
| 5 | Hold the blank tag flat on the cap. | Its type and ID within a second. Take it away: the screen waits again. | |
| 6 | Press `N`, type `Doors open at 6`, Enter; choose the tag, confirm, hold the tag still. | `Written and verified` | |
| 7 | Read the tag with the phone. | The phone shows the text. | |
| 8 | Write a web link on a tag with the phone and hold it at the cap. | The whole address. Enter asks before it opens it. | |
| 9 | Hold a bank or travel card at the cap. | It is seen but not read, and nothing is written. | |
| 10 | Take the tag away in the middle of writing. | A message that the tag is gone, not `Written and verified`. | |
| 11 | Quit with Esc and use Home for a minute. | The display still changes, as after Listener. | |

Sharing by tap isn't built for the cap: `Tap isn't built for this cap yet` is right.

**If it fails:** the chip answers but no tag is seen: try all places of the cap, and a second tag.
Note the supply, and the log's lines with `nfc:`.

## 5. Messages

**Needed:** the LoRa cap **with its antenna**. It only listens for now: sending waits for
verified radio rules, so a second device can't receive anything from it either.

**Prepare:** turn the device off, plug in the cap, turn it on. If you loaded NFC's overlay since the last restart,
remove it as above.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-messages --check` | `antenna its switch is on` (the older cap has none), `chip SX1262` with a status of 0x20 to 0x2F, `errors 0x0000`, five `signal` lines around -120 to -90 dBm. | |
| 2 | Open Messages | The chat, not `No radio.`. | |
| 3 | Type a text and press Enter. | `Not sent: region unverified`. That is right for now. | |
| 4 | Open GPS, go Home, open Messages, quit GPS from the app switcher. | Messages keeps its radio: both apps share the cap's power, and the last one turns it off. | |
| 5 | Quit both, then run `cat /sys/class/leds/ext_5v_out/brightness`. | `0`, As Before | |
| 6 | Run `sudo apt install codec2`, open Messages, press Tab and hold Space. | `Not sent: region unverified`, at once. The microphone stays off. | |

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

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run the command above and speak. | Your voice, thin but clear enough to follow. Note what you can't understand. | |
| 2 | Close Qubix, start it again, open voice-try, press Tab and wait 16 seconds. | `Listening / Peer` with moving bars, and a made-up voice without words for 3 seconds. Note clicks and gaps. | |
| 3 | Hold Space at once after Tab and count to five, then release. | The bars follow your voice. About a second later the peer says it back, from `one` to `five`. | |
| 4 | Tap Space for a moment and say one word. | The word comes back whole. Note if its start is missing. | |
| 5 | Hold Space for 8 seconds. | `Talk limit: 6 s per turn` | |
| 6 | Talk, press Tab, open Editor before the answer. | The answer sounds there too. | |
| 7 | Run `top` during a turn. | Note CPU and RES of `qubix-messages`, `c2enc`, `c2dec`, `parec` and `pacat`. | |
| 8 | Leave Radio, run `pgrep parec`. | Nothing: the microphone is off. | |
| 9 | `rm -r $app` | Voice-try is gone from Home after a restart of Qubix. | |

**If it fails:** `PinTaken`: the overlay of NFC is still loaded. `RadioStuckBusy` or `errors` other
than 0: note the number.

## 6. Keyboard

### Over USB

**State:** open. The first try was started by hand as root. The computer took the keyboard and the mouse only after the cable was plugged in again, and the way back failed. Both were changed since.

**Needed:** a computer and a USB data cable. **What can go wrong:** you lose ADB. The test cuts it for some seconds at its start and its end, and in a first try it didn't come back until the cable was plugged in again. So have SSH over Wi-Fi open
as a second way in.

**Prepare:** set the side switch to **Slave** and connect the right USB-C port. USB needs root, so the app asks for your password. Esc there changes nothing.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-keyboard --check`. It only looks. | The controller, `g1 has the controller`, no `left over` line, and what sudo says. | |
| 2 | Open Keyboard, USB cable, Enter, then Esc. | `Keyboard over USB needs your password`. After Esc the list says `Password needed`. | |
| 3 | Again, with a wrong password. | About two seconds of `Checking`, then `Wrong password. 2 tries left.`. | |
| 4 | Type the right password and press Enter. | `Setting up USB`, and after about 5 to 10 seconds a session. A computer may first ask to allow the accessory. | |
| 5 | Type in an editor on the computer, also with Shift. | The same text, no key that stays down. | |
| 6 | Fn+Space, Mouse: move and click. | The pointer moves and clicks. | |
| 7 | Esc to end. | The computer loses the keyboard. ADB is back within a minute: `adb devices` on the computer lists the device. | |
| 8 | Start a session again and pull the cable. | `Connection lost`, back in the list. | |
| 9 | Set the switch back to Host. | Ethernet and the USB ports work again. | |

**If ADB doesn't come back:** unplug the cable, wait 5 seconds, plug it in again. If that doesn't
help, restart the device: the gadget is as before after a restart.

### An iPhone That Doesn't List the Keyboard

**The guess to check:** the iPhone paired with the device for Music. It may then count the device as known and leave the keyboard out of its list. While
Keyboard waited, no connection from the iPhone came (Dec 22, 2026).

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | On the iPhone, open Settings, Bluetooth, tap the **i** beside the CardputerZero, and choose **Forget This Device**. | It is gone from the list. | |
| 2 | On the device, open Settings, Wireless, Bluetooth devices, press Tab on the iPhone and choose **Forget**. | It is gone here too. | |
| 3 | Open Keyboard, choose Bluetooth LE, press Enter, and look at the list on the iPhone. | If the guess is right: the name with `Keyboard` at its end. | |
| 4 | Pair it, allow it here, and type in a note. | The text comes on the iPhone. | |
| 5 | Open Music, press S, choose Bluetooth, press Enter, and pair the iPhone again. | Note whether the iPhone lists the device now, and whether music plays. | |

If step 3 shows nothing, the guess is wrong. Note the version of iOS.

### Over Bluetooth

**Needed:** a laptop and a phone. No cable, no password. The side switch stays on **Host**.

**State (Dec 22, 2026, tried by the owner):**

- Keyboard works with a Mac. Keyboard and Music at the same time work too, also with a Mac.
- An iPhone paired once and was typed on. But it doesn't show the keyboard in its list of Bluetooth devices. The cause is being looked for, so the steps with an iPhone may stop there.
- No result was noted for each step, so the tables are still empty.

**Prepare:** turn Bluetooth on in Settings, Wireless. In Terminal, run `bluetoothctl show` and note Pairable, PairableTimeout and
Discoverable. Open an editor on the laptop, so that a wrong key does no harm.

**A laptop**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-keyboard --check` | `bluetooth`: ready, and the name of this device. | |
| 2 | Open Keyboard, Bluetooth LE, Enter. | The name to choose, and `Waiting for a computer`. | |
| 3 | On the laptop add a Bluetooth device and choose the name. | It is shown as a keyboard. Here: `Let … use this as its keyboard?` and a code, the same on both. | |
| 4 | Press Enter, which is **No**. | The laptop says that it failed. `bluetoothctl devices` doesn't list it. | |
| 5 | Esc, Enter, and pair again. Choose **Allow** with C and Enter. | A session within a few seconds, with the laptop's name at the top. | |
| 6 | Type, also with Shift, and hold a letter for two seconds. | The same text. The letter repeats and stops at once when you let go. | |
| 7 | Fn+Space, 2: move, click, drag with D, scroll. | The pointer follows without long pauses. | |
| 8 | Fn+Space, 3: Q, S, D. | Play or pause and the volume, on the laptop. | |
| 9 | Fn+Space, 5: send a long text, and press Esc in the middle. | It stops, and no key repeats on the laptop. | |
| 10 | Hold a letter and press Fn+Tab to another app. | The letter stops on the laptop. Nothing that you type there reaches it. | |
| 11 | Back to Keyboard, type. | It types at once: the connection stayed. | |
| 12 | Esc | The laptop loses the keyboard. `bluetoothctl show` has the values from before. | |
| 13 | Enter on the laptop's line in the list. | It connects within some seconds, by itself or after you choose it on the laptop. No question. | |
| 14 | Turn Bluetooth off on the laptop while a letter is held. | `Connection lost`, and the letter stops on the laptop. | |
| 15 | Start a long macro and turn Bluetooth off on the laptop. Turn it on and reconnect. | The macro doesn't go on. | |
| 16 | `bluetoothctl power off`, then Enter on the laptop's line. | `Bluetooth is off`. It stays off. | |
| 17 | Power on, connect, hold a letter, and end the app from another shell with `pkill -9 qubix-keyboard`. | Note whether the letter stops on the laptop, and after how long. | |

**A phone**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Pair the phone in the same way, with the laptop still saved. | The question, with a code or `It shows no code. Is it yours?` The phone's name may only come once it has paired. | |
| 2 | Type in a note, change the volume. | Both work. An iPhone needs AssistiveTouch for the mouse. | |
| 3 | Esc, then Enter on the laptop's line, with Bluetooth on the phone on. | The laptop connects. The phone gets no key, also when it connects by itself. | |
| 4 | Look at the phone's list of devices before and after pairing. | `… Keyboard` before. Note the name after it, and whether Music has a line of its own. | |
| 5 | Play music from the phone in Music, then type on the **laptop** with Keyboard for five minutes. | No gaps in the sound, no lost or repeated letters. | |
| 6 | The same with the phone for both. Then Esc in Keyboard. | The music goes on. | |
| 7 | While Keyboard waits for a computer, connect the phone for Music. | It connects and plays. | |
| 8 | D on the phone's line, Enter. | `Forgotten`. Remove this device on the phone too. After that it pairs again. | |
| 9 | If the phone plays through Music: pair it there first, then here. | It pairs once more: music and the keyboard pair separately. If the phone doesn't ask again, the question here says `It has paired before`. After a No Music still works. | |

**If it fails:** note the notice in the list, the system of the computer, and
`journalctl -u bluetooth -n 50`. Take addresses out before you share it.

## 7. Installing in the Store

**State:** partly done, on Dec 22, 2026.

**Needed:** a network, and the password of your user. The Store installs and removes a real package.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Store, the official catalogue, choose a small app, Enter, Enter. | The download, then `Installing … needs your password` with your user's name. | Ok |
| 2 | Type three characters, go Home and come back. | The field is empty: `Type it again.`. | |
| 3 | Press Esc | `Cancelled. Nothing changed.` | Ok |
| 4 | Start again and type a wrong password. | About two seconds of `Checking`, then `Wrong password. 2 tries left.`. | Ok |
| 5 | Type the right one. | Apt's progress, then `Installed` with the version. | Ok |
| 6 | Remove the app at once. | It asks `Remove`, but not for the password. | Ok |
| 7 | Run `./qubix log` on the computer. | The password is nowhere in it. | |

**If it fails:** note the line under the message, which has `sudo`'s own words.

## 8. Music

**Needed:** a few songs of your own, wired headphones, a laptop and a phone.

**State:** partly done, on Dec 22, 2026. Music from an iPhone over Bluetooth works, with covers and the orange keys, and so does music from a Mac while Keyboard types on it. All three looks and one song after another without a gap were tried on the device. Listening to your own songs, on
the speaker and with headphones, is still to try. No result was noted for each step.

**Prepare:** copy an album with a cover to the Music folder: `adb push` it to `~/Music`, or to
`~/qubix-dev/home/Music` for a test copy. Turn Bluetooth on in
Settings, Wireless. Start with a low volume.

**Songs**

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Open Music and press Enter. | The songs within a few seconds, with title, artist, length and small covers. | |
| 2 | Choose one and press Enter. | It plays within some seconds, from its first sound. The cover has its own colours. | |
| 3 | Press V three times. | Cassette, record, minimal. The moving parts don't stutter, and neither does the sound. | |
| 4 | Press Space, wait, press Space. | It pauses at once and goes on from the same place. | |
| 5 | Press C, then Z, wait 5 seconds, press Z. | The next song, the one before, and then this one from its start. | |
| 6 | Let a song end. | The next one follows without a gap. | |
| 7 | Press F and X, then Fn+S and Fn+D. | Louder and quieter, and one number for both. | |
| 8 | Hold Esc, open Editor and type. | The music goes on. Fn+Tab shows Music as running. | |
| 9 | Run `top` in Terminal while it plays. | Note the CPU and RES of `qubix-music`, `ffmpeg` and `pacat`, once with Music in front and once behind. | |

**Headphones**

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `cat /proc/bus/input/devices` | One device whose name says headphone or jack, with a line `B: SW=`. Note both lines. | |
| 2 | Plug them in, play a song, pull them out. | The song pauses at once: `Headphones out: paused.` The speaker stays silent. | |
| 3 | Press Space | It goes on from the speaker. | |

**Another device.** Do this with the laptop, then with the phone. The package of Qubix OS sets up Wi-Fi so that it [gives Bluetooth time](5-hardware.md#checked-on-a-device). That needs one restart after the
installation, and `ls /usr/lib/firmware/updates/brcm` then lists one file.

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `bluetoothctl show` and note Discoverable and Pairable. | Usually `no` And `no` | |
| 2 | In Music press S, choose Bluetooth, press Enter. | `visible 3:00`, counting down, and the name of this device. | |
| 3 | Choose that name on the other device. | The question, with the same code as over there. | |
| 4 | Press Esc | The other device says that it failed. `bluetoothctl devices` doesn't list it. | |
| 5 | Choose the name again. | Nothing asks: a refused device waits for the next time. | |
| 6 | Press Enter to stop, Enter to start, and choose the name again. Allow it. | It connects, and `visible` goes. | |
| 7 | Run `bluetoothctl show` Again | Discoverable and Pairable as before. | |
| 8 | Play a song here, then start one there. | The song here pauses. The other one sounds, with its title, artist and time. | |
| 9 | Press Space, Space, C and Z. | It pauses, goes on and skips over there. A new cover comes a few seconds after the song, if the device gives covers. | |
| 9A | Go Home and press Fn+Q, Fn+Q, Fn+E and Fn+W. | The same, from Home. | Ok with an iPhone, without Fn+W. |
| 10 | Pull out the headphones while it plays. | `Headphones out. Space goes on.` and silence. Space brings the sound back. | |
| 11 | Press Enter on a song here. | It plays, and the other device pauses. | |
| 12 | Turn Bluetooth off on the other device while it plays. | Music shows the song from here again, paused. | |
| 13 | Connect it again from over there. | No question, and it plays. | |
| 14 | Run `bluetoothctl power off` and press S in Music. | `Bluetooth is off.` Music doesn't turn it on. | |

**If it fails:** `You may not use Bluetooth here.`: note what `id` prints. No sound from another device:
note `wpctl status -n` while it should play. If the connection ends, note what `sudo dmesg | grep -c 'continuation frame'`
prints: more than a few mean that Wi-Fi still talks over Bluetooth.

## 9. Settings

**State:** partly done. Pictures, and the screen timeout on Home, in Files, in Camera and in an official app, were tried. So was stopping Qubix OS while the screen is dark. Turning radios, ADB and the 5 V off, joining a network, setting the clock and installing updates are open.

**Needed:** no cap. A second way in, such as the USB cable while you test Wi-Fi, and Wi-Fi while you test
ADB. Bluetooth headphones or a keyboard for one step.

**What can go wrong:** you lose the connection that you use the device with. The keys of the device always
work, so turn the same switch on again there. After a restart ADB comes back only if it was on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Wireless: Z on Wi-Fi, wait, then C. | `Off`, the bars go, then they come back within half a minute. | |
| 2 | Z and C on Bluetooth, then open Bluetooth devices. | The list says that Bluetooth is off, then shows this device's name. | |
| 3 | C on Airplane mode, then C on Bluetooth. | Both radios off. Then Bluetooth is on, Wi-Fi stays off and Airplane mode is off. | |
| 4 | Networks: Enter on a network, type a wrong password. | `The password doesn't fit.`, and the network isn't saved. | |
| 5 | The same with the right password. | `Joined`. A test copy may ask for your account's password first; Qubix OS doesn't. After a restart it joins by itself. | |
| 6 | Tab on it, Forget. | It Loses `saved` | |
| 7 | Bluetooth devices: Enter on headphones that wait for pairing. | `connected`. Music plays through them. | |
| 8 | Date and time: another time zone, then yours again. | The clock changes within a minute. | |
| 9 | Z on Set by network, set the time an hour back, then C. | The clock follows, and goes right again by itself. | |
| 10 | Wired: Z on ADB, answer Turn off, then C. | `adb devices` on the computer loses the device, then lists it. | |
| 11 | Device, Updates: Enter. | The number of updates. **Install them only if you want to**: it can take more than an hour. | |
| 12 | Power: Restart | The device restarts. | |

**The screen and its picture**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Press Fn+J on Home, in an app of Qubix and in an official app. | A notice twice, then a short blink. Files has three pictures in `screenshots`. | |
| 2 | Set Screen timeout to 30 s, open Terminal and wait. | The backlight goes off. The first letter turns it on and isn't typed, the next one is. | |
| 3 | The same in an official app, on Home and on the lock screen. | The Same | |
| 4 | Play music, and wait. | The screen goes off and the music plays on. | |
| 5 | Open Camera and wait a minute. | The screen stays on. | |
| 6 | Let it go dark, then `./qubix stop`. | The stock launcher comes with the light on. | |

**The 5 V outputs.** Do this without a cap, and with nothing in the Grove port.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `cat /sys/class/leds/ext_5v_out/brightness` and the same with `grove_5v_out`. | Two numbers. Note them: 0 is off, a number above 0 is on. | |
| 2 | Settings, Power: Z and C on EXT power. Run `cat` again after each. | `0`, then a number above 0. Note which. | |
| 3 | The same with Grove power. | The same in `grove_5v_out`. | |
| 4 | Put both back as they were. | The numbers from the first step. | |

## 10. Copying in Files

**State:** partly done, on Dec 22, 2026: a file of 300 MB was copied while Calculator was in front, and a copy was cancelled. The USB stick is open.

**Needed:** a file of about 500 MB, such as one made with `head -c 500M /dev/urandom > big` in Terminal.
A USB stick for the last two steps. Use copies of your files, not the only ones.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Choose a small file, Ctrl+C, open another folder, Ctrl+V. | It is there at once, selected. The original is still in its place. | |
| 2 | Press Ctrl+V again. | `This name is taken`. Enter gives a second one with a 2 in its name. | |
| 3 | Choose `big`, Ctrl+C, another folder, Ctrl+V. | A bar that moves. Note how long it takes, and whether it waits at `Waiting for the disk`. | |
| 4 | During such a copy hold Esc, open another app, come back. | The bar has gone on. | |
| 5 | Start it again and press Esc in the middle. | `Cancelled, nothing changed`, within a second. Press `.`: no hidden file is left. | |
| 6 | Choose `big`, Ctrl+X, another folder, Ctrl+V. | It moves at once: the disk is the same. | |
| 7 | Mount the stick on a folder in `~`, and move `big` there. | A bar, then `big` is on the stick and gone here. | |
| 8 | Copy more than the stick holds. | `The disk is full`, and nothing new on the stick. | |

## 11. Satellites

**State:** partly done, on Dec 22, 2026: the app fetched 326 satellites and had their passes a few seconds later. Comparing a pass with the sky is open.

**Needed:** a network, once, and for the last steps a clear evening.

**Prepare:** nothing. If you did the [GPS test](#2-gps), the place is there already.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Satellites | `U` for data and `P` for a place, whatever is missing. | |
| 2 | Press P, choose By hand, type your place, press Enter. | A mark at By hand. A place such as `95 0` is refused. | |
| 3 | Press U, then Enter. | Three lists, one after another, each with its number of satellites and `0 s old`. | |
| 4 | Press Enter again at once. | `The newest there are. More in …` with the time until it can fetch again. | |
| 5 | Press Esc | `Searching`, then passes. Note how many seconds it takes, and RES of `qubix-satellites` in `top`. | |
| 6 | Turn the network off, quit and open the app again. | The same passes, without a network. | |
| 7 | Compare a pass of the space station with a web site for your place. | Times within some seconds, and the same directions. | |
| 8 | Open a pass by eye shortly before it starts, and go outside. | The countdown ends, the dot moves, and the satellite is where the dot is. | |

**If it fails:** all passes at a wrong time: note what `date` prints. `curl isn't installed.`:
`sudo apt install curl`.

## 12. Aircraft

**Needed:** a USB receiver with an RTL2832U chip, an antenna for 1090 MHz, and a window with much
sky. A whip antenna of 6.9 cm, or the shortest that came with the receiver, is enough. The app only receives.

**Prepare:** install the program with `sudo apt install rtl-sdr`. Set the side switch to **Host**, and plug the
receiver into the USB-A port.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Before the installation, open Aircraft. | `rtl-sdr isn't installed.` and the command. | |
| 2 | Before you plug the receiver in, open Aircraft. | `No USB receiver.` | |
| 3 | Plug it in and wait 10 seconds. | It starts by itself. | |
| 4 | Quit the app and run `./qubix-aircraft --check` as your own user. | `receiver works`, and after ten seconds the number of lines with a right checksum. `The receiver may not be used.` means a missing permission: note what `id` prints. | |
| 5 | Open Aircraft and press P. | The place from GPS or Satellites. | |
| 6 | Look at the radar for some minutes. | Arrows with trails that move smoothly. None jumps. | |
| 7 | Press C and compare one with an aircraft you see, or with a web site. | The same call sign, and nearly the same altitude and direction. | |
| 8 | Choose one, press Enter. | `Look` says where in the sky it is. Look there. | |
| 9 | Run `top` in Terminal while Aircraft is behind it, then over SSH while it is in front. | Behind: no `rtl_adsb`. In front: note CPU and RES of `rtl_adsb` and `qubix-aircraft`. | |
| 10 | Pull out the receiver, wait, and plug it in again. | It says that the receiver is gone, and goes on by itself. | |
| 11 | Note the battery before and after ten minutes. | |  |

**If it fails:** 0 lines: the antenna or its place. Many lines but few with a right checksum: that is normal for noise.
`The receiver is in use.`: maybe the driver for television holds it. Note what `lsmod | grep dvb` prints.

## 13. External Keyboards

**Needed:** a USB keyboard, a Bluetooth keyboard, or both. The side switch on **Host** for USB.

**State:** open. Only a keyboard that Linux simulates was tried on the device.

**What can go wrong:** nothing. The keys of the device always work.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Terminal and plug in the USB keyboard. | It types at once. `./qubix log` has `external keyboards: 1`. | |
| 2 | Type every symbol, with and without Shift. | The characters that a US keyboard has there. | |
| 3 | Press Caps Lock and type. | Capital letters, and the light is on. | |
| 4 | Hold a letter, and pull the cable meanwhile. | The letter repeats and stops. | |
| 5 | Press the logo key with Tab, H and J. | The app switcher, help, and a picture in `screenshots`. | |
| 6 | Press the volume keys. | The volume changes. If not, note what `cat /proc/bus/input/devices` prints for the keyboard. | |
| 7 | Open an official app and use it, then hold Esc for 3 seconds. | It gets the keys. Then you are Home. | |
| 8 | Settings, Wireless, Bluetooth devices: pair the Bluetooth keyboard. | A code to type on it, then `connected`, and it types. | |
| 9 | Leave it until it sleeps, then press a key. | After a moment it types again. | |
| 10 | Let the screen go dark and press a key. | The screen comes on, and the key isn't typed. | |
| 11 | Settings, Keys: Z on External keyboards. | The keyboard does nothing more. C brings it back. | |

## 14. Radio

**Needed:** the USB receiver of the test before, with an antenna for FM broadcast. A wire of 75 cm is enough. It only
receives.

**Prepare:** as for [Aircraft](#12-aircraft). Know the frequency of one local FM station.

| # | Step | What You Should See or Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-radio --check` as your own user. | `receiver works`, and close to 1.44 million samples a second. Much less means that the USB port or the processor is too slow. | |
| 2 | Open Radio, type your station such as `98.5`, press Enter. | Its sound, with a hump in the middle of the spectrum. | |
| 3 | Listen for five minutes. | No gaps, clicks or growing delay. The sound is neither dull nor sharp. | |
| 4 | Look at the middle of the hump. | It is at the mark. If all stations stand to one side, note by how many kHz. | |
| 5 | Press N some times, then B. | It stops at stations that you can hear, and not beside them. | |
| 6 | Hold C for some seconds and let go. | The numbers run, and the sound is back within half a second. | |
| 7 | Press Enter, N, type a name, Enter. Quit and open the app again. | It plays the same station. The name is in the list. | |
| 8 | Type `121.5` or an airport's frequency near you, press F and X. | AM and silence, or a voice. With squelch `off`, noise. | |
| 9 | Use NFM with a handheld radio, if you may use one. | The voice is clear. Silence when it stops sending. | |
| 10 | Hold Esc, open Editor and type for a while. | The sound goes on without gaps. | |
| 11 | Open Aircraft | `radio lets go of the receiver.`, and Aircraft works within three seconds. | |
| 12 | Hold Esc | Radio goes on by itself. | |
| 13 | Pull out the receiver, wait, and plug it in again. | It says that the receiver is gone or missing, and goes on by itself. | |
| 14 | Press Space, then run `pgrep rtl_tcp` in Terminal. Again after quitting Radio. | Nothing | |
| 15 | Run `top` over SSH, with Radio in front and behind. | Note CPU and RES of `rtl_tcp` and `qubix-radio`. | |
| 16 | Play with headphones, and over Bluetooth. | The sound follows, as in Music. | |

**If it fails:** `starting` that doesn't end: run `rtl_test` in Terminal and note what it prints. A station that is
everywhere: the signal is too strong, so take a shorter antenna and note it.

## 15. The Installed Package

**Needed:** the package from `./qubix package`, ADB or SSH, and ten minutes. **What can go wrong:** the screen stays empty. Then run
`qubix launcher set stock --now` over ADB. If that doesn't help, `apt-get remove qubix-os` and a restart of the device.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | [Install it](../1-using-qubix-os/1-install.md#install) while the stock launcher runs. | The stock launcher goes on. `qubix launcher status` says Stock twice. | Ok |
| 2 | Look for the Qubix tile, without a restart. | Its picture, beside Settings. | Ok |
| 3 | Open the tile. | The greeting of Qubix OS within three seconds. Nothing of the stock launcher flickers through. | Ok, 0.7 S |
| 4 | Open Network and Settings, Wireless, Networks. | The networks around you, without a password prompt. | Ok. Joining one is to try. |
| 5 | Play Music | Sound | The device played it. Listen to it with the [Music tests](#8-music). |
| 6 | Settings, Launcher, Stock launcher. | A question, then the stock launcher. | Ok, 4.5 S |
| 7 | Open the tile, then Settings, Launcher: C on Start with. Restart from Settings, Power. | The device restarts without a password, into Qubix OS. **Look at the display itself:** a screenshot doesn't show whether the picture gets there. | Ok, tried by the owner after a fix. Before it the display kept the maker's logo. |
| 8 | Leave it for two minutes, let the screen go dark, press a key. | It wakes. The keys work. | Ok with written key events. Try a real key. |
| 9 | `pkill -KILL -x qubix-system` Over ADB | Qubix OS is back after a second. | Ok |
| 10 | The same, until it has ended four times within a minute. | The stock launcher comes back. `qubix launcher status` tells the reason. | Ok |
| 11 | `./qubix push`, Then `./qubix stop` | The launcher from before comes back. | Ok |
| 12 | Home and All apps in Qubix OS. | The official apps, and no tile for Qubix itself. | Ok |
| 13 | `./qubix package --install` while Qubix OS runs, then one restart. | Qubix OS goes on until the restart, and is back after it with Wi-Fi connected. | Ok, 50 S |
| 14 | Look at the Qubix tile in the stock launcher. | A cube in three colours. | Ok |
| 15 | Set Qubix again, then `apt-get remove qubix-os` over ADB. | The stock launcher at once, and after a restart. Its Qubix tile is gone. | Ok, without the restart. |

The results are from Dec 22, 2026, over ADB with written key events.

**Next:** [Plan](7-plan.md) · **Back:** [Changing Qubix OS](README.md)

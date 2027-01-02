# Hardware Tests

These tests are for a person with a CardputerZero in the hand. Each one needs something special: you turn the device off, disconnect ADB, or
connect extra hardware. A few others are here because the owner put them off, such as songs of your own. What needs none of this is tried
right after it is built.

Each test stands alone: do them in any order, and stop after any of them.

**Few tests with a cap have been done yet.** The owner has read a tag with NFC, and tried Public of Messages with the official apps. With [their old version](../1-using-qubix-os/6-apps/15-messages.md#write-with-the-official-apps) 1.0.1 no text arrived on either side, because it only knows another frequency. With new versions texts arrived, over LoRa and over Sub-GHz (Dec 24, 2026). A LoRa cap has also answered to `--check`, and its GPS has sent sentences without a fix (Dec 26, 2026). One short packet has gone out in a private channel, and the cap listened again after it (Dec 27, 2026). No second device was there to hear it. In the rest, simulated chips have answered. When you do a test, write what you saw into the Result column, such as "It worked." or what was different. An empty Result means that nobody has noted one.

## What Is Still Open

| Test | State | What It Needs |
| --- | --- | --- |
| [1. Infrared](#1-infrared) | It is open. | You need a remote control and its appliance. |
| [2. GPS](#2-gps) | It is open. | You need the LoRa cap with its antenna, or a GPS unit for the Grove port, and open sky. |
| [3. Listener](#3-listener) | It is open. | You need the CC1101 cap, and something that sends at 433.92 MHz. |
| [4. NFC](#4-nfc) | It is partly done. Reading a tag was tried. Writing, and sharing by tap with a phone, are open. | You need the CC1101 cap, two NTAG tags that you may overwrite, and a phone that reads tags. |
| [5. Messages](#5-messages) | It is partly done. Texts in Public arrived between Messages and the official apps, over LoRa and over Sub-GHz (Dec 24, 2026). Nobody noted the region and the version for each step, so those stay open. Private channels and talk between two devices are open. | You need the LoRa cap with its antenna or the CC1101 cap, and a second device with the same one for the main part. For the voice you only need headphones. |
| [6. Keyboard](#6-keyboard), over USB | It is open. A first try failed, and the app was changed since. | You need a computer, a USB data cable, and SSH as a second way in. |
| [6. Keyboard](#over-bluetooth), over Bluetooth | It is partly done. It works with a Mac, also with Music at the same time. An iPhone connects if it pairs with Keyboard before Music. | You need a laptop and a phone. |
| [7. Installing in the Store](#7-installing-in-the-store) | It is partly done. Two steps are open. | You need a network, and your password. |
| [8. Music](#8-music) | It is partly done. Music from an iPhone over Bluetooth works. Listening to your own songs and pulling out headphones are open. | You need songs, wired headphones, a laptop and a phone. |
| [9. Settings](#9-settings) | It is partly done. Pictures and the screen timeout were tried. Radios, networks, the clock, ADB and 5 V are open. | You need a second way in, and Bluetooth headphones. |
| [10. Copying in Files](#10-copying-in-files) | It is partly done. A big file was copied in the background, and a copy was cancelled. The USB stick is open. | You need a file of 500 MB, and a USB stick. |
| [11. Satellites](#11-satellites) | It is partly done. The lists and the passes came. Comparing them with the sky is open. | You need a network once, and a clear evening. |
| [12. Aircraft](#12-aircraft) | It is open. | You need a USB receiver with an RTL2832U chip, such as the RTL-SDR Blog V3, and an antenna for 1090 MHz. |
| [13. External Keyboards](#13-external-keyboards) | It is open. Only a keyboard that Linux simulates was tried. | You need a USB or a Bluetooth keyboard. |
| [14. Radio](#14-radio) | It is open. | You need the same USB receiver, and an antenna for FM. |
| [15. The Installed Package](#15-the-installed-package) | It is done. Joining a network, a real key and listening are left. | You need the package, and ADB or SSH. |
| [16. The Battery Warning](#16-the-battery-warning) | It is open. | You need a nearly empty battery, and no cable. |
| [17. Turn Off and Restart](#17-turn-off-and-restart) | It is mostly done. Turn Off and Restart work on one device. The second device and some details are open. | You need ten minutes, and a watch. |
| [18. The Tour with a Cap](#18-the-tour-with-a-cap) | It is open. | You need the CC1101 cap, and ten minutes. |
| [19. The Cap on the Lock Screen](#19-the-cap-on-the-lock-screen) | It is done. | You need a cap, better both, and five minutes. |
| [20. Tank Battle for Two](#20-tank-battle-for-two) | It is open. A device and a computer have played over Wi-Fi. | You need a second device, and for the radio the same cap on both. |
| [21. New Year with Firework](#21-new-year-with-firework) | It is open. | You need the device at midnight on Dec 31. |
| [22. Updates and Backups](#22-updates-and-backups) | The update from one published version to the next worked for the owner, so steps 12 and 13 are done (Dec 30, 2026). `--rollback` wasn't run again in that pass. Steps 1 to 11 have no written result. | You need a package of the next version, ADB or SSH, a charger and half an hour. |
| [23. Outputs and Microphones](#23-outputs-and-microphones) | It is open. Only the built-in microphone was measured. | You need earphones without a microphone, a wired headset, and Bluetooth headphones. |
| [24. Camera and Pictures](#24-camera-and-pictures) | It is open. Only times were measured, in a dark room. | You need daylight, a JPEG from a phone, and ten minutes. |
| [25. Games under Two Thumbs](#25-games-under-two-thumbs) | It is open. Only programs have played the games on the device. | You need half an hour, and headphones or a place where sound is fine. |

## Safety

- **Turn the device off before you plug in or remove a cap.** Caps can't be changed while it runs.
- **Never power the LoRa cap without its antenna.** It can break. This also counts for GPS,
  which uses the same cap.
- **Messages sends** over LoRa with up to 22 dBm in Europe, in New Zealand and in Public with an amateur radio licence, 14 dBm in Australia and 11 dBm in North America, and over the CC1101 cap with up to 9.4 dBm, plus the gain of the antenna. Use only an antenna that came
  with the cap, and the one [for your region](../1-using-qubix-os/6-apps/15-messages.md#connect-the-cap): [the calculation](../../apps/messages/README.md#regions) holds for no other, and nothing was measured. Choose the region where you are on **every**
  device before you send: the frequencies of another one may be forbidden. An official app sends too, by its own rules: do only the steps that the table names for your region. Don't send outside of the USA, Canada, the EU, Australia and New Zealand. Nothing else sends through a cap, except NFC, whose field reaches a few centimetres. Infrared sends light, and Wi-Fi and Bluetooth send as they always do.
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
it finds and ends by itself. Close the app before you run its check. If a test fails, do this:

- Note everything that `--check` prints.
- Note what `./qubix log` prints on the computer, which has the raw values.
- Note what the screen says. `./qubix screenshot` on the computer saves a picture of it.

The lines mean the same for every app with a cap:

| Line | Good | Otherwise |
| --- | --- | --- |
| `node`, `port` | It says `is there, may be used`. | With `is missing`, a driver isn't loaded. With `no permission`, see its group with `ls -l`. |
| `power` | It says `on`. | It says what couldn't be switched. |
| `chip` | It has the name of the chip. | It says `NotFound` with `0x00` or `0xFF`. Nothing answers, so check that the cap sits right. |

SPI needs the line `dtparam=spi=on` in `/boot/firmware/config.txt`. The stock image has it. If
`/dev/spidev0.1` is missing, add the line and restart. **This changes a boot file**: first copy it with
`sudo cp /boot/firmware/config.txt /boot/firmware/config.txt.bak`. To undo, copy it back and restart.

## 1. Infrared

**You need** a remote control with buttons, such as one of a TV, and its appliance. You need no cap.

**Prepare:** There is nothing to do, because the stock image loads both drivers. If one is missing, load it until the
next restart with `sudo dtoverlay gpio-ir gpio_pin=13` (receiver) or
`sudo dtoverlay gpio-ir-tx gpio_pin=12` (transmitter).

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-infrared --check`, and press a button of the remote within 5 seconds, close to the device. | You see `node` lines, `transmitter found, not tried`, `receiver found`, and then `first data` with a number of timings, such as 67. | |
| 2 | Open Infrared on Home, select the empty button Mute, press `L`, and press Mute on the remote. | The button shows `nec` or `raw`. Enter saves it. | |
| 3 | Point the device at the appliance and press Enter. | The appliance reacts as it does to its remote. | |
| 4 | Learn a volume button, and then hold Enter for 2 seconds. | The volume keeps changing, and stops when you let go. | |
| 5 | Press Enter on a button that says `Example`. | A question comes, with Cancel selected. Nothing is sent before you choose Send. | |

**If it fails:** When nothing arrives, try the remote from another side and at 10 cm. When the appliance
doesn't react, look at the transmitter through a phone's camera while sending. It may show a
faint light.

## 2. GPS

**You need** the LoRa cap **with its antenna**, and the open sky or a window. A GPS unit in the
Grove port works too, but not together with the cap, because both use the same serial port.

**Prepare:** Turn the device off, plug in the cap, and turn it on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-gps --check`. | You see `power on`, `console not on this port`, some `sentence` lines such as `$GNGGA`, more than 0 sentences and 0 damaged. | It worked: 73 sentences in 5 seconds, also `$GNGSA` (Dec 26, 2026). |
| 2 | Open GPS. | It shows numbers, not `There is no GPS.` The satellites in view rise within a minute or two. | |
| 3 | Wait outside, up to 15 minutes the first time. Then press Z on the first page. | It says `2D Fix`, and then `3D Fix`, with speed, altitude and course. The page Receiver has PDOP, HDOP, VDOP and the date, and `Damaged` stays near 0. | |
| 4 | Press Enter, walk 200 m, and press Enter. | The trail is on the left, and a notification has the name of the saved track. The file is in `~/tracks`. | |
| 5 | Record again, hold Esc to go Home, open another app for a minute, and come back. | The recording went on. | |
| 6 | Go on recording, and close GPS from the App Switcher. Open Files. | The track is in `tracks`. | |
| 7 | Record for 6 minutes, and cut the power without shutting down. Turn the device on and open GPS. | You see `A track cut short was saved.` The track has at least its first 5 minutes. | |
| 8 | With GPS open, run `./qubix-gps --check`. Then quit GPS, open the official GPS app, and open GPS beside it. | `--check` says that another app uses the port. GPS says `The GPS is in use.` After you quit the official app, Enter finds the receiver. | |
| 9 | Turn EXT Power off in Settings while GPS is open, turn it on again, and press Enter in GPS. | GPS says what is missing, and finds the receiver again without a restart. | |

**If it fails:** With 0 bytes, there is no power, or the receiver isn't on this port. With bytes but 0 sentences,
the speed is wrong. When `console` names `cmdline.txt`, the system itself uses the port. Then turn it off in
`sudo raspi-config`, Interface Options, Serial Port: say no to the login shell and yes to the hardware. **This changes
boot files.** Choose the login shell again there to undo it.

## 3. Listener

**You need** the CC1101 cap with its 433 MHz antenna, and something harmless of your own that sends at 433.92 MHz, such as a weather sensor or a
wireless doorbell. Don't use the remote of a garage, a gate or a car. The app only listens.

**Prepare:** Turn the device off, screw on the antenna, plug in the cap, and turn it on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-listener --check`. | You see `chip CC1101, version 0x14` or `0x04`, five `signal` lines around -110 to -80 dBm, and `state 0x0D`. | |
| 2 | Open Listener. | It shows six channels, each with a bar that moves a little. | |
| 3 | Select 433.92 and let the sender send a few times. | The bar jumps while it sends. | |
| 4 | Press `C` for Scope, and send again. Press `C` again for Bursts, and send again. | Scope has a high bar over "now", and Bursts has a new row. | |
| 5 | Press Enter. | The line says what was saved. The file is in `~/sub-ghz`. | |
| 6 | In Scope, open Editor for ten seconds, and come back. | About ten seconds of Scope are empty, and then the bars go on. | |
| 7 | Go Home with Listener open, and open Messages. | It says `Another app uses the cap.` Back in Listener, the bars still move. | |
| 8 | Quit both. Turn EXT Power on in Quick Controls, open Listener and quit it. | The display still changes, and EXT Power is still on. Turn it off again. | |
| 9 | Quit with Esc and use Home for a minute. | **The display still changes.** If it stands still, note it, and run `echo 1 > /sys/class/leds/ext_5v_out/brightness` over SSH. | |

**If it fails:** When the signal never moves although the sender works, note which channel it was and the
distance.

## 4. NFC

**You need** the CC1101 cap, two blank NTAG213, 215 or 216 tags that you may overwrite, one of them an NTAG215 or 216 if you can, a spare test card
of another type, such as an empty MIFARE Classic card, and a phone that reads NFC tags.

**Prepare:** Turn the device off, plug in the cap, and turn it on. The chip needs an overlay, which
root loads. Open NFC once: it asks for your password and loads the overlay, until the app ends.
`--check` only looks and never asks, so for `--check` load it by hand, until the next restart:

```
sudo dtoverlay spi0-spidev2-gpio22-overlay
```

To undo it without a restart, run `sudo dtoverlay -r spi0-spidev2-gpio22-overlay`. Do that before you use the LoRa cap.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open NFC before you load the overlay by hand. | It says `The NFC cap needs your password.` After the right one it says `The cap is being set up.`, and then `Hold a tag near the cap.` | |
| 2 | Quit, open it again and press Esc in the prompt. | The screen says why there is no reader. | |
| 3 | Load the overlay by hand and run `./qubix-nfc --check`. | You see `chip ST25R3916, identity 0x2A` (0x28 to 0x2F are good), and `supply` near 5000 mV. | |
| 4 | Open NFC. | It says `Hold a tag near the cap.` | |
| 5 | Hold the blank tag flat on the cap. | You see its type and ID within a second. When you take it away, its details stay until you hold another tag there. | |
| 6 | Press `N`, choose Text, type `Doors open at 6`, and press Enter. Choose the tag, confirm, and hold the tag still. | It says `Written and verified.` | |
| 7 | Read the tag with the phone. | The phone shows the text. | |
| 8 | Write a web link on a tag with the phone and hold it at the cap. | You see the whole address. Enter asks before it opens it. | |
| 9 | With the phone, write a tag that has a text and a link, as two records. Read it with NFC, press C, then S and C. | You see `Record 2/2`. Share says `Whole Tag` and `2 Records`, and names both kinds. | |
| 10 | Hold the spare test card at the cap. Don't use a bank, travel or door card. | It says `This tag can't be read.`, names the kind of the card, such as `MIFARE Classic 1K`, and shows its ID. Nothing is written. | |
| 11 | Write a long text on the second blank tag. Take it away in the middle of writing, and once at the very end. Hold it there again. | It says `Writing stopped` and what that means for the tag, or `The result is unknown.`, never `Written and verified.` With the tag back, it asks to write again, or says what the tag holds. | |
| 12 | Leave a tag with a note on the cap. Go to Home, wait a moment and come back to NFC. | The note is still there. Another tag is read as before. | |
| 13 | With an NFC reader app on the phone, or a field detector card, look at the cap while NFC is open, then from Home. | The field is there only while NFC is open. | |
| 14 | Take the tag of step 6. Press `E`, add a few words, press Enter and write it to the same tag. | It says what is on the tag. `Cancel` is selected. After `Overwrite` it says `Written and verified.`. Back in Read you see the new text without `Edited`, and the phone shows it too. | |
| 15 | Write another text to that tag. Keep Enter held when the question comes. Then choose `Overwrite`, swap in the other tag, and press Enter. | The held key does nothing. The other tag gets a question of its own, and nothing is written before you answer it. | |
| 16 | Make one of each kind with `N` and write it to the larger tag: Web Link, Contact, Place, Event, and a Custom Record `text/plain` with `hello`. Read each with the phone. | The phone offers what fits: the browser, the contact, the map and the calendar. Note what your phone does with each one. | |
| 17 | Press `N`, make a text, and choose Share by Tap. Hold the unlocked phone against the cap. | The phone shows the text. NFC says `Read once. The card has ended.` | |
| 18 | Do the same with a long text of about 800 letters, and with a contact. | Both arrive whole. | |
| 19 | Share by Tap again, and take the phone away as soon as it reacts. Hold it there again. | It says `The phone left too soon. Hold it again.`, and the second try works. If it says `The phone may have it. Check there.`, note whether the phone has the message. | |
| 20 | Share by Tap without a phone and wait. Then once with Esc, and once with Home. | It ends after 30 seconds, and at once with the keys. A tag is read right after that. | |
| 21 | Look at the ID in an NFC reader app on the phone, during two shares. | It starts with `08`, differs each time, and is never that of a tag that you read. | |
| 22 | Write a long text over a tag with a note, and press Esc in the middle. Then read the tag with the phone. | It says `Cancelled. The tag is unchanged.`, and the phone shows the old note. | |
| 23 | Share by Tap five times, and leave the phone on the cap until NFC says something. | It says `Read once. The card has ended.` each time. Note how often it says `The phone may have it. Check there.` instead. | |
| 24 | In the evening or early in the morning, press `N` and choose Event. | The date is today's date in your time zone. | |
| 25 | Hold two tags at the cap at once, and then only one. | It says `There is more than one tag.`, and then reads the one. | |
| 26 | Hold a FeliCa card at the cap, if you have a spare one. Some phones answer like one too. | It names FeliCa and shows an ID of eight bytes. | |
| 27 | Quit with Esc and use Home for a minute. | The display still changes, as after Listener. | |

**If Share by Tap fails:** Note the phone and its system, where you held it, whether it reacted at all, and the lines of the log with `nfc:`. Try another phone. When none reacts, the settings of the antenna as a tag
are the first thing to look at.

**If it fails:** When the chip answers but no tag is seen, try all places of the cap, and a second tag.
Note the supply, and the lines of the log with `nfc:`.

## 5. Messages

**You need** the LoRa cap **with its antenna**, or the CC1101 cap **with its antenna** for the parts over Sub-GHz. The steps from 14 on need a second CardputerZero with the same cap and its antenna. **The official apps have
received texts of Public (Dec 24, 2026). As far as we know, nobody has received a private channel or speech yet.** Keep the devices at least a metre apart. Put them on a table, and [stay away from the antennas](../1-using-qubix-os/6-apps/15-messages.md#before-it-sends) while they may send.

**What isn't known:** Nobody has measured what these caps send. The power is [calculated](../../apps/messages/README.md#what-nobody-has-measured), and a calculation can be wrong. The LoRa cap has certificates, but they [cover less power and other frequencies](../../apps/messages/README.md#what-the-certificates-cover) than private channels use. In North America and Australia
they send with [as much power as an estimate allows](../../apps/messages/README.md#the-power-in-3-khz). If a calculation isn't enough for you, stop before step 5 over LoRa, where the first packet goes out: do steps 1 to 4 over LoRa, 1 and 2 over Sub-GHz, and the voice without the radio. The emulator has a simulated peer for the rest.

**Prepare** each device in this order, before it has power:

1. Check that you are in the USA, Canada, the EU, Australia or New Zealand. **Anywhere else, do only steps 1 to 3 over LoRa, and 1 and 2 over Sub-GHz.** They send nothing, because
   Messages only listens until you press Enter in Region. Don't press it there.
2. Turn the device off.
3. Screw the antenna [for your region](../1-using-qubix-os/6-apps/15-messages.md#connect-the-cap) on the cap, and plug the cap in. The CC1101 cap needs the one for 868 MHz in the USA and Canada, and the one for 433 MHz in the EU, Australia and New Zealand.
4. Turn the device on. If you loaded the overlay of NFC since the last restart, remove it as above.
5. Confirm the region on both devices when a step says so. Both need the same one: the place where you are.

**Over LoRa**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-messages --check`. | You see `antenna its switch is on` with its registers before and now (the older cap has no switch), `chip SX1262` with a status of 0x20 to 0x2F, `errors 0x0000`, `registers` with the sync word 0x34 or 0x12, a high gain and a clamp that is set, `listening` with a status of 0x50 to 0x5F or 0xD0 to 0xDF, and five `signal` lines around -120 to -90 dBm. | It worked (Dec 27, 2026). |
| 2 | Open Messages. | The title says `LoRa / Open`, and it doesn't say `There is no radio.` If you chose a region on another day, `Confirm Your Region to Send` stands over the text field. | |
| 3 | Leave Messages open, and run `./qubix-messages --check` in Terminal. | The line `chip` says that another app uses the cap. Messages goes on as before. | |
| 4 | Type a text in Public and press Enter once. Look at the list of regions, and press Esc. | The list starts with `Not Chosen`, or with the region of last time selected and `Are you there now?` below. Nothing was sent, and the text is still there. Open the list again, select your place and press **L**: it says `Messages only listens now.`, and again nothing was sent. | |
| 5 | Press Enter, choose the place where you are, and **hold** Enter for two seconds. Release it, and press Enter once more. | The held Enter only goes back to the text, and sends nothing. Over the text field stands `Stay away from the antenna.`, and after 4 seconds `You Write as` with your name. Then the text shows `Sending`, and after some seconds `Sent`. No notice says that the radio doesn't answer. | |
| 6 | Quit Messages, open it again, and send another text in Public. In Europe, look at Airtime in Talk before and after you quit. | It doesn't ask for the region again. In Europe the airtime that is left doesn't go back to 360 s. | |
| 7 | Restart the device, and open Messages. | It says `Confirm Your Region to Send`. Press Enter twice: the region of last time was selected. In Europe Airtime in Talk still counts what was sent before. | |
| 8 | Open GPS, go Home, open Messages, and quit GPS from the App Switcher. | Messages keeps its radio. Both apps share the cap's power, and the last one turns it off. | |
| 9 | Quit both, and then run `cat /sys/class/leds/ext_5v_out/brightness`. | It prints `0`, as before. | It worked, with `--check` in place of the open app (Dec 27, 2026). |
| 10 | Turn on EXT Power in Settings, open Messages, send a text, quit it, and run the command of step 9. | Messages works. Afterwards it prints `1`: the 5 V were on before, so they stay on. Turn them off again. | |
| 11 | Add a private channel, and open it. Type a text there without sending it, go to Public, and come back. | The text isn't in Public, and it is there when you come back. The title says `Private` in one and `Open` in the other. | |
| 12 | Send that text, and open Public at once. | It says `Public waits for your text.` When the text has `No Reply`, it says `Private channels are paused.` | |
| 13 | Run `sudo apt install codec2`, open Messages **in the private channel**, press Tab and hold Space for 3 seconds. | You see `Talking` and bars. Note any message. In Public it does the same, and says `Private channels are paused.` or `Public texts are paused.` when the radio changes. | |
| 14 | Start Messages on both devices with the same region. Send a text each way in Public. | It arrives once, after about 2 seconds, and shows `Sent` at the sender. | |
| 15 | Add a channel with the same name and password on both, compare the codes, and send a text each way. | The codes are the same, the texts arrive, and the sender sees `OK`. | |
| 16 | Add a channel with the same name and another password on one device, and send a text there. | The codes differ. The other device shows nothing, and the sender `No Reply`. | |
| 17 | Talk in the private channel, each way. | You understand the speech. Note `Lost` packets, the strength in dBm and the delay. | |
| 18 | Open Public on both, press Tab on both, and talk each way. Then go back to Chat on one, and talk to it. | With Talk open on both you hear each other. The one in Chat hears nothing, and gets texts again. | |
| 19 | Hold Space for 35 seconds. | The turn ends after 30 seconds. | |
| 20 | Speak a sentence without a key. Stop, wait a second, press Space and hold it for 2 seconds in silence. | The other device plays nothing of the sentence. | |
| 21 | Press Space, wait a moment, say "one, two, three", and release Space with the last sound. | The other device plays all three words. Note whether the start or the end is cut. | |
| 22 | Leave Messages open for 10 minutes on both devices, and change between Public and a private channel now and then. | `Radio Stopped` never appears. | One device was open for a minute without it (Dec 27, 2026). |
| 23 | Turn on EXT Power in Settings, open Messages, and turn EXT Power off again there. | Note what Messages says. If `Radio Stopped` comes, it does so within about two seconds. Turn EXT Power on and press Enter: it says that the radio works again. Then turn EXT Power off. | |
| 24 | Walk away and send texts in a private channel, until they show `No Reply`. Then do the same in Public, and let the other person look which texts arrive: in Public the sender always sees `Sent`. | Note both distances, the last strength in dBm, and whether houses stood between. In North America and Australia private channels should do for chatting nearby. | |

**With the Official Apps**

One device has Messages, and the other the official chat app of the same cap. **Both have the antenna for your region. The Sub-GHz chat is set [without its cap](../1-using-qubix-os/6-apps/15-messages.md#set-subg-chat-without-the-cap)
first,** because it answers by itself with the settings of last time as soon as it opens. If the file there doesn't have the values of the table, leave the cap off. In the LoRa app choose the region before anyone writes. The
official app also sends, with a frequency and a power of its own, so not every step is for every region. [The guide](../1-using-qubix-os/6-apps/15-messages.md#write-with-the-official-apps) says why. Compared were the
[LoRa app](https://github.com/CardputerZero/Cap-LoRa-1262/releases) 1.0.3 and 1.0.5, and the [Sub-GHz chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/releases) 1.0.2 and 1.0.3. Use one of these, and write its version into the Result
column.

**Write only with the letters, digits and marks of an English keyboard** in these steps. SubG Chat shows a dot for each byte of anything else, so a text can have `OK` and nobody can read it. Try `Zoë 你好` between two devices with Messages: there it has to look the same on both.

| Your Region | LoRa App | Sub-GHz Chat |
| --- | --- | --- |
| North America | Region `US`. Do steps 1, 2 and 5. | 915.000 MHz and -10 dBm. Do steps 1 and 6. |
| Europe | Region `EU_868`. Do steps 1 to 5. | 433.920 MHz and 5 dBm. Do steps 1 and 6. |
| Australia | Region `ANZ`. Do steps 1, 2 and 5. | 433.920 MHz and 7 dBm. Do steps 1 and 6. |
| New Zealand | Region `ANZ`. Do steps 1 to 5. | 433.920 MHz and 7 dBm. Do steps 1 and 6. |
| N. America, Amateur | Region `US`. Only two licensed amateurs do steps 1 to 5, each with their own call sign as the name. | As in North America |

**With an amateur radio licence** the USA asks for the call sign at the end and at least every 10 minutes, and Canada at the beginning, at the end and at least every 30 minutes. The USA also asks for no more power than the contact needs. [The guide](../1-using-qubix-os/6-apps/15-messages.md#with-an-amateur-radio-licence) has more. That a name looks like a call sign gives nobody a licence.

**In Europe the time of both apps counts together.** Messages doesn't know what the official app has sent, nor the other way round. Before you change the app on one device, [add up both or wait for 61 minutes](../1-using-qubix-os/6-apps/15-messages.md#why-they-only-read-in-two-places).

**Steps 3 and 4 in North America without a licence, and in Australia:** the official LoRa app sends with 22 dBm there, which is more than we calculate for its narrow signal. The radios hear each other in that direction too, so Messages has to show the text. Whoever
writes decides whether to send it. On a computer this direction was compared with [packets that their code made](../../apps/messages/README.md#where-this-comes-from).

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Update the official app in the stock launcher, in its settings under **Update apps**. Run `QUBIX_LORA_REGION=north-america /usr/lib/qubix/qubix-messages --check` on that device, with your own region. | The line `official` says that the version is new enough, what to set, and whether to write there or only to read, with the reason. An older version has no setting that fits. Without a region it names no setting. | |
| 2 | Over LoRa, open Public in Messages and send a text. | While Public is empty, it names the version and the setting that the other side needs, and whether they should only read. The official app shows the text with your name. | |
| 3 | Write in the official LoRa app. | Messages shows the text, and the name that is set there. | |
| 4 | Reply to a text in the official LoRa app. | Messages shows only the text of the reply. | |
| 5 | Send a text from Messages in a private channel. | The official app shows nothing. | |
| 6 | With two CC1101 caps and the Sub-GHz chat, send a text each way in Public, and one from Messages in a private channel. | Those in Public arrive, and yours shows `OK`. Neither side shows a text twice. The official app shows nothing of the private one. | |

**Over Sub-GHz with Two CC1101 Caps**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-messages --check`. | You see `chip CC1101, version 0x14` or `0x04`, and five `signal` lines. The display goes on changing. | |
| 2 | Open Messages. | The title says `Sub-GHz / Open`. | |
| 3 | Choose or confirm the same region on both. Send a text each way in Public, and in a private channel. Then send one of 100 letters in the private channel. | Each arrives once and shows `OK`. The long one takes about 2 seconds. | |
| 4 | Stay in Public while the other device writes in the private channel. | A notice names the channel of the new text. | |
| 5 | Press Tab on both, in the same private channel, and talk each way. Do the same in Public. | Both say `Ready / Both Open Talk`, and `Texts are paused in Talk.` shows once. You understand the speech. Note `Lost` packets, the strength and the distance. | |
| 6 | Open Listener while Messages is open. | Listener says that another app uses the cap, and Messages goes on. | |
| 7 | Quit both, and open Listener. | Listener works as before. | |

**Voice Without the Radio**

Nothing here sends, and the cap isn't needed. Install the program first:
`sudo apt install codec2`. Use headphones, or the
speaker reaches the microphone and howls.

First try only the sound, over SSH or in Terminal. Speak for ten seconds:

```sh
timeout 10 parec --raw --format=s16le --channels=1 --rate=8000 --latency-msec=50 |
    c2enc 1300 - - | c2dec 1300 - - |
    pacat --playback --raw --format=s16le --channels=1 --rate=8000 --latency-msec=50
```

Then try the app with a simulated peer, as an app of its own on Home. It has settings of its own, so your channels of Messages aren't in it. Add a private channel first, so that you try the voice there and in Public. The peer talks aloud in a made-up voice, also when you haven't said anything, so turn the volume down first:

```sh
app=~/qubix-dev/home/.local/share/qubix/apps/voice-try
mkdir -p $app
printf '#!/bin/sh\nQUBIX_LORA_SIM=peer QUBIX_MESSAGES_RADIO=lora exec ~/qubix-dev/bin/qubix-messages\n' > $app/app
chmod +x $app/app
echo 'name = voice-try' > $app/app.conf
```

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run the command above and speak. | You hear your voice, thin but clear enough to follow. Note what you can't understand. | |
| 2 | Close Qubix, start it again, and open voice-try. Press Esc, open Add a Channel, and type any name and a password of 8 letters. Open that channel: the title says `LoRa / Private`. Press Tab and wait 16 seconds. | You see `Listening / Ada` with moving bars, and hear a made-up voice without words for 3 seconds. Note clicks and gaps. | |
| 3 | Hold Space at once after Tab, count to five, and then release it. | The bars follow your voice. About a second later the peer says it back, from `one` to `five`. | |
| 4 | Tap Space for a moment and say one word. | The word comes back whole. Note if its start is missing. | |
| 5 | Hold Space for 8 seconds. | It says `A turn ends after 6 s.` | |
| 6 | Talk, press Tab, and open Editor before the answer. | The answer sounds there too. | |
| 7 | Run `top` during a turn. | Note CPU and RES of `qubix-messages`, `c2enc`, `c2dec`, `parec` and `pacat`. | |
| 8 | Leave Talk, and run `pgrep parec`. | It prints nothing, because the microphone is off. | |
| 9 | Run `rm -r $app`. | The app voice-try is gone from Home after a restart of Qubix. | |

**How loud it is.** Leave the volume at 50% first. Put headphones on only after you have heard that they are quiet, held away from your ears.

| # | Step | What You Should Hear | Result |
| --- | --- | --- | --- |
| 1 | Let the peer say something back over the speaker, at 50% and at 100%. | You understand it from an arm's length away. Note crackling, and at which volume. | |
| 2 | Speak once close to the microphone and once from an arm's length away. | Both answers are about as loud. | |
| 3 | Plug in wired headphones and try again. | It is clear and much quieter than on the speaker. | |
| 4 | Plug them in in the middle of an answer, and pull them out in the next one. | It gets quiet within a fifth of a second, and loud again. Note a loud start in the headphones. | |
| 5 | Try Bluetooth headphones. Then connect them in the middle of an answer, held away from your ears. | It is as quiet as with wired ones. After the sound moves to them there can be a loud part, then a gap in a word, and then it is quiet. **Keep them away from your ears until then.** Note how long the loud part lasts and how loud it is. By the code it is about a second at most, and Bluetooth only plays it later. Longer is a fault. | |
| 5A | If you have a USB headset or sound card, choose it as the output and try again. | It is as quiet as with wired headphones, although no plug is in the jack. | |

**If it fails:** `PinTaken` means that the overlay of NFC is still loaded. When you see `RadioStuckBusy`, or `errors` other
than 0, note the number.

## 6. Keyboard

### Over USB

**State:** It is open. The first try was started by hand as root. The computer took the keyboard and the mouse only after the cable was plugged in again, and the way back failed. Both were changed since.

**You need** a computer and a USB data cable. **What can go wrong:** You lose ADB. The test cuts it for some seconds at its start and its end, and in a first try it didn't come back until the cable was plugged in again. So have SSH over Wi-Fi open
as a second way in.

**Prepare:** Set the side switch to **Slave** and connect the right USB-C port. USB needs root, so the app asks for your password. Esc there changes nothing.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-keyboard --check`. It only looks. | You see the controller, `g1 has the controller`, no `left over` line, and what sudo says. | |
| 2 | Open Keyboard, choose USB Cable, press Enter, and then press Esc. | It says `Keyboard over USB needs your password.` After Esc the list says `Password Needed`. | |
| 3 | Do it again, with a wrong password. | It says `Checking` for about two seconds, and then `Wrong password. 2 tries left.` | |
| 4 | Type the right password and press Enter. | It says `Setting Up USB`, and after about 5 to 10 seconds a session starts. A computer may first ask to allow the accessory. | |
| 5 | Type in an editor on the computer, also with Shift. | The same text appears, and no key stays down. | |
| 6 | Press Fn+Space, choose Mouse, move and click. | The pointer moves and clicks. | |
| 7 | Press Esc to end. | The computer loses the keyboard. ADB is back within a minute, and `adb devices` on the computer lists the device. | |
| 8 | Start a session again and pull the cable. | It says `The connection is lost.`, and you are back in the list. | |
| 9 | Set the switch back to Host. | Ethernet and the USB ports work again. | |

**If ADB doesn't come back:** Unplug the cable, wait 5 seconds, and plug it in again. If that doesn't
help, restart the device. The gadget is as before after a restart.

### An iPhone That Doesn't List the Keyboard

**What we know (Dec 22, 2026):** The iPhone was paired for Music. It was connected only over Bluetooth Classic, the kind that music uses, and not over Bluetooth LE,
which keys need. That pairing also stored the keys for Bluetooth LE, so the iPhone knows this device already and probably leaves the keyboard out of its list. After Bluetooth was turned off and on there, it
read the keyboard over the connection for music. Keyboard then asked whether to allow it, and nothing could be typed. Now it shows `is connected for Music only` instead.

**What helped:** Both forgot each other, and Keyboard was paired first. **What is still to check:** whether music works afterwards.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | On the iPhone, open Settings, Bluetooth, tap the **i** beside the CardputerZero, and choose **Forget This Device**. | It is gone from the list. | |
| 2 | On the device, open Settings, Wireless, Bluetooth Devices, press Tab on the iPhone and choose **Forget**. | It is gone here too. | |
| 3 | Open Keyboard, choose Bluetooth LE, press Enter, and look at the list on the iPhone. | It has the name, maybe without `Keyboard` at its end. | It had the name without `Keyboard`. |
| 4 | Pair it, allow it here, and type in a note. | The text appears on the iPhone. | It connected over Bluetooth LE, and the owner said that it worked. |
| 5 | Open Music, press S, choose Bluetooth, press Enter, and connect the iPhone. | Note whether the iPhone lists the device for music, and whether music plays. | |
| 6 | Go back to Keyboard and type again. | Note whether the text still appears. | |

If step 3 shows nothing, there is another cause. Note the version of iOS.

### Over Bluetooth

**You need** a laptop and a phone. You need no cable and no password. The side switch stays on **Host**.

**State (Dec 22, 2026, tried by the owner):**

- Keyboard works with a Mac. Keyboard and Music at the same time work too, also with a Mac.
- An iPhone that had paired for Music didn't list the keyboard. After [the steps above](#an-iphone-that-doesnt-list-the-keyboard) it connected over Bluetooth LE. Music after that is open.
- No result was noted for each step, so the tables are still empty.

**Prepare:** Turn Bluetooth on in Settings, Wireless. In Terminal, run `bluetoothctl show` and note Pairable, PairableTimeout and
Discoverable. Open an editor on the laptop, so that a wrong key does no harm.

**A Laptop**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-keyboard --check`. | It says that `bluetooth` is ready, and has the name of this device. | |
| 2 | Open Keyboard, choose Bluetooth LE, and press Enter. | You see the name to choose, and `Waiting for a Computer`. | |
| 3 | On the laptop add a Bluetooth device and choose the name. | The laptop shows it as a keyboard. The device asks `Let … use this as its keyboard?` and shows a code, the same on both. | |
| 4 | Press Enter, which is **No**. | The laptop says that it failed. `bluetoothctl devices` doesn't list it. | |
| 5 | Press Esc and Enter, and pair again. Choose **Allow** with C and Enter. | A session starts within a few seconds, with the laptop's name at the top. | |
| 6 | Type, also with Shift, and hold a letter for two seconds. | The same text appears. The letter repeats and stops at once when you let go. | |
| 7 | Press Fn+Space and 2. Move, click, drag with D, and scroll. | The pointer follows without long pauses. | |
| 8 | Press Fn+Space and 3, and then Q, S and D. | They play or pause, and change the volume, on the laptop. | |
| 9 | Press Fn+Space and 5, send a long text, and press Esc in the middle. | It stops, and no key repeats on the laptop. | |
| 10 | Hold a letter and press Fn+Tab to another app. | The letter stops on the laptop. Nothing that you type there reaches it. | |
| 11 | Go back to Keyboard and type. | It types at once, because the connection stayed. | |
| 12 | Press Fn+Tab, go to another app and back, and type. Do it a few times. | Each letter arrives, and the line at the bottom names it. It doesn't stay at `Sent Next`. | It stayed there on Dec 22, 2026. After the fix, letters worked at once in Settings and Music. Keyboard itself is still to try. |
| 13 | Press Esc. | The laptop loses the keyboard. `bluetoothctl show` has the values from before. | |
| 14 | Press Enter on the laptop's line in the list. | It connects within some seconds, by itself or after you choose it on the laptop. There is no question. | |
| 15 | Turn Bluetooth off on the laptop while a letter is held. | It says `The connection is lost.`, and the letter stops on the laptop. | |
| 16 | Start a long macro and turn Bluetooth off on the laptop. Turn it on and reconnect. | The macro doesn't go on. | |
| 17 | Run `bluetoothctl power off`, and then press Enter on the laptop's line. | It says `Bluetooth is off.`, and it stays off. | |
| 18 | Turn the power on, connect, hold a letter, and end the app from another shell with `pkill -9 qubix-keyboard`. | Note whether the letter stops on the laptop, and after how long. | |

**A Phone**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Pair the phone in the same way, with the laptop still saved. | You see the question, with a code or `It shows no code. Is it yours?` The phone's name may only come once it has paired. | |
| 2 | Type in a note, and change the volume. | Both work. An iPhone needs AssistiveTouch for the mouse. | |
| 3 | Press Esc, and then Enter on the laptop's line, while Bluetooth on the phone is on. | The laptop connects. The phone gets no key, also when it connects by itself. | |
| 4 | Look at the phone's list of devices before and after pairing. | It has `… Keyboard` before. Note the name after it, and whether Music has a line of its own. | |
| 5 | Play music from the phone in Music, and then type on the **laptop** with Keyboard for five minutes. | The sound has no gaps, and no letters are lost or repeated. | |
| 6 | Do the same with the phone for both. Then press Esc in Keyboard. | The music goes on. | |
| 7 | While Keyboard waits for a computer, connect the phone for Music. | It connects and plays. | |
| 8 | Press D on the phone's line, and then Enter. | It says `Forgotten`. Remove this device on the phone too. After that it pairs again. | |
| 9 | If the phone plays through Music, pair it there first, and then here. | It pairs once more, because music and the keyboard pair separately. If the phone doesn't ask again, the question here says `It has paired before`. After a No Music still works. | |

**If it fails:** Note the notice in the list, the system of the computer, and
what `journalctl -u bluetooth -n 50` prints. Take addresses out before you share it.

## 7. Installing in the Store

**State:** It was partly done on Dec 22, 2026.

**You need** a network, and the password of your user. The Store installs and removes a real package.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Store, open the official catalogue, choose a small app, and press Enter twice. | You see the download, and then `Installing … needs your password.` with your user's name. | It worked. |
| 2 | Type three characters, go Home and come back. | The field is empty, and says `Type it again.` | |
| 3 | Press Esc. | It says `Cancelled. Nothing changed.` | It worked. |
| 4 | Start again and type a wrong password. | It says `Checking` for about two seconds, and then `Wrong password. 2 tries left.` | It worked. |
| 5 | Type the right one. | You see the progress of `apt`, and then `Installed` with the version. | It worked. |
| 6 | Remove the app at once. | It asks `Remove`, but not for the password. | It worked. |
| 7 | Run `./qubix log` on the computer. | The password is nowhere in it. | |

**If it fails:** Note the line under the message, which has the words of `sudo` itself.

## 8. Music

**You need** a few songs of your own, wired headphones, a laptop and a phone.

**State:** It was partly done on Dec 22, 2026. Music from an iPhone over Bluetooth works, with covers and the orange keys, and so does music from a Mac while Keyboard types on it. All three looks and one song after another without a gap were tried on the device. Listening to your own songs, on
the speaker and with headphones, is still to try. No result was noted for each step.

**Prepare:** Copy an album with a cover to the Music folder: `adb push` it to `~/Music`, or to
`~/qubix-dev/home/Music` for a test copy. Turn Bluetooth on in
Settings, Wireless. Start with a low volume.

**Songs**

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Open Music and press Enter. | The songs appear within a few seconds, with title, artist, length and small covers. | |
| 2 | Choose one and press Enter. | It plays within some seconds, from its first sound. The cover has its own colours. | |
| 3 | Press V three times. | You see the cassette, the record and the minimal look. The moving parts don't stutter, and neither does the sound. | |
| 4 | Press Space, wait, and press Space. | It pauses at once and goes on from the same place. | |
| 5 | Press C, then Z, wait 5 seconds, and press Z. | You hear the next song, the one before, and then this one from its start. | |
| 6 | Let a song end. | The next one follows without a gap. | |
| 7 | Press F and X, and then Fn+S and Fn+D. | It gets louder and quieter, and shows one number for both. | |
| 8 | Hold Esc, open Editor and type. | The music goes on. Fn+Tab shows Music as running. | |
| 9 | Run `top` in Terminal while it plays. | Note the CPU and RES of `qubix-music`, `ffmpeg` and `pacat`, once with Music in front and once behind. | |

**Headphones**

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `cat /proc/bus/input/devices`. | One device has a name with headphone or jack, and a line `B: SW=`. Note both lines. | |
| 2 | Plug them in, play a song, and pull them out. | The song pauses at once, and you see `The headphones are out, so the music is paused.` The speaker stays silent. | |
| 3 | Press Space. | It goes on from the speaker. | |

**Another Device**

Do this with the laptop, and then with the phone. The package of Qubix OS sets up Wi-Fi so that it [gives Bluetooth time](5-hardware.md#checked-on-a-device). That needs one restart after the
installation, and `ls /usr/lib/firmware/updates/brcm` then lists one file.

| # | Step | What You Should See and Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `bluetoothctl show` and note Discoverable and Pairable. | They are usually `no` and `no`. | |
| 2 | In Music press S, choose Bluetooth, and press Enter. | You see `Visible 3:00`, counting down, and the name of this device. | |
| 3 | Choose that name on the other device. | You see the question, with the same code as over there. | |
| 4 | Press Esc. | The other device says that it failed. `bluetoothctl devices` doesn't list it. | |
| 5 | Choose the name again. | Nothing asks, because a refused device waits for the next time. | |
| 6 | Press Enter to stop, press Enter to start, and choose the name again. Allow it. | It connects, and `visible` goes. | |
| 7 | Run `bluetoothctl show` again. | Discoverable and Pairable are as before. | |
| 8 | Play a song here, and then start one there. | The song here pauses. The other one sounds, with its title, artist and time. | |
| 9 | Press Space, Space, C and Z. | It pauses, goes on and skips over there. A new cover comes a few seconds after the song, if the device gives covers. | |
| 9A | Go Home and press Fn+Q, Fn+Q, Fn+E and Fn+W. | The same happens from Home. | It worked with an iPhone, without Fn+W. |
| 10 | Pull out the headphones while it plays. | You see `The headphones are out. Press Space to go on.` and hear nothing. Space brings the sound back. If you see `the sound may go on`, note what `wpctl status -n` prints. | |
| 10A | Pull them out again, and leave Music with Esc. Open Music and play on the other device. | It pauses when you leave, and nothing comes from the speaker. Later you hear it again, so it didn't stay muted. | |
| 11 | Press Enter on a song here. | It plays, and the other device pauses. | |
| 12 | Turn Bluetooth off on the other device while it plays. | Music shows the song from here again, paused. | |
| 13 | Connect it again from over there. | There is no question, and it plays. | |
| 14 | Run `bluetoothctl power off` and press S in Music. | It says `Bluetooth is off.` Music doesn't turn it on. | |

**If it fails:** When you see `You may not use Bluetooth here.`, note what `id` prints. When there is no sound from another device,
note what `wpctl status -n` prints while it should play. If the connection ends, note what `sudo dmesg | grep -c 'continuation frame'`
prints. More than a few mean that Wi-Fi still talks over Bluetooth.

## 9. Settings

**State:** It is partly done. Pictures, and the screen timeout on Home, in Files, in Camera and in an official app, were tried. So was stopping Qubix OS while the screen is dark. Turning radios, ADB and the 5 V off, joining a network, setting the clock and installing updates are open.

**You need** no cap. Have a second way in, such as the USB cable while you test Wi-Fi, and Wi-Fi while you test
ADB. One step needs Bluetooth headphones or a keyboard.

**What can go wrong:** You lose the connection that you use the device with. The keys of the device always
work, so turn the same switch on again there. After a restart ADB comes back only if it was on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Wireless, press Z on Wi-Fi, wait, and press C. | It says `Off`, and the bars go. Then they come back within half a minute. | |
| 2 | Press Z and C on Bluetooth, and then open Bluetooth Devices. | While Bluetooth is off, the list says so. Then it shows this device's name. | |
| 3 | Press C on Airplane Mode, go to Wi-Fi, and then press C on Bluetooth. | First both radios are off, and their rows and choices say `Off`. At Wi-Fi a line says that it comes back. Then Bluetooth is on, Wi-Fi stays off and Airplane Mode is off. | |
| 4 | Open Networks, press Enter on a network, and type a wrong password. | It says `The password doesn't fit.`, and the network isn't saved. | |
| 5 | Do the same with the right password. | It says `Joined`. A test copy may ask for your account's password first, but Qubix OS doesn't. After a restart it joins by itself. | |
| 6 | Press Tab on it and choose Forget. | It loses `Saved`. | |
| 7 | Open Bluetooth Devices, and press Enter on headphones that wait for pairing. | It says `Connected`. Music plays through them. | |
| 8 | Open Date and Time, choose another time zone, and then yours again. | The clock changes within a minute. | |
| 9 | Press Z on Set by Network, set the time an hour back, and then press C. | The clock follows, and goes right again by itself. | |
| 10 | Open Wired, press Z on ADB, answer Turn Off, and then press C. | `adb devices` on the computer loses the device, and then lists it. | |
| 11 | Open Device, Updates, and press Enter. | You see the number of updates. **Install them only if you want to**, because it can take more than an hour. | |
| 12 | Open Power and choose Restart. | The device restarts. | |

**The Screen and Its Picture**

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Press Fn+J on Home, in an app of Qubix and in an official app. | You see a notice twice, and then a short blink. Files has three pictures in `screenshots`. | |
| 2 | Set Screen Timeout to 30 s, open Terminal and wait. | The backlight goes off. The first letter turns it on and isn't typed, and the next one is. | |
| 3 | Do the same in an official app, on Home and on the lock screen. | The same happens. | |
| 4 | Play music, and wait. | The screen goes off and the music plays on. | |
| 5 | Open Camera and wait a minute. | The screen stays on. | |
| 6 | Let it go dark, and then run `./qubix stop`. | The stock launcher comes with the light on. | |

**The 5 V Outputs**

Do this without a cap, and with nothing in the Grove port.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Run `cat /sys/class/leds/ext_5v_out/brightness` and the same with `grove_5v_out`. | You see two numbers. Note them: 0 is off, and a number above 0 is on. | |
| 2 | Open Settings, Power, and press Z and C on EXT Power. Run `cat` again after each. | It prints `0`, and then a number above 0. Note which. | |
| 3 | Do the same with Grove Power. | The same happens in `grove_5v_out`. | |
| 4 | Put both back as they were. | You see the numbers from the first step. | |

## 10. Copying in Files

**State:** It was partly done on Dec 22, 2026. A file of 300 MB was copied while Calculator was in front, and a copy was cancelled. The USB stick is open.

**You need** a file of about 500 MB, such as one made with `head -c 500M /dev/urandom > big` in Terminal.
You need a USB stick for the last two steps. Use copies of your files, not the only ones.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Choose a small file, press Ctrl+C, open another folder, and press Ctrl+V. | It is there at once, selected. The original is still in its place. | |
| 2 | Press Ctrl+V again. | It says `This name is taken.` Enter gives a second one with a 2 in its name. | |
| 3 | Choose `big`, press Ctrl+C, open another folder, and press Ctrl+V. | You see a bar that moves. Note how long it takes, and whether it waits at `Waiting for the Disk`. | |
| 4 | During such a copy hold Esc, open another app, and come back. | The bar has gone on. | |
| 5 | Start it again and press Esc in the middle. | It says `Cancelled. Nothing changed.` within a second. Press `.` to see that no hidden file is left. | |
| 6 | Choose `big`, press Ctrl+X, open another folder, and press Ctrl+V. | It moves at once, because the disk is the same. | |
| 7 | Mount the stick on a folder in `~`, and move `big` there. | You see a bar, and then `big` is on the stick and gone here. | |
| 8 | Copy more than the stick holds. | It says `The disk is full.`, and nothing new is on the stick. | |
| 9 | Start copying `big` again, and cut the power in the middle. Turn the device on, open that folder and press `.`. Then copy a small file. | At first there is a hidden `.qubix-paste-` entry. After the small copy it is gone. | |

## 11. Satellites

**State:** It was partly done on Dec 22, 2026. The app fetched 326 satellites and had their passes a few seconds later. Comparing a pass with the sky is open.

**You need** a network once, and a clear evening for the last steps.

**Prepare:** There is nothing to do. If you did the [GPS test](#2-gps), the place is there already.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Satellites. | It shows `U` for data and `P` for a place, whatever is missing. | |
| 2 | Press P, choose By Hand, type your place, and press Enter. | By Hand has a mark. A place such as `95 0` is refused. | |
| 3 | Press U, and then Enter. | Three lists come one after another, each with its number of satellites. `Since Fetch` is some seconds, and `Orbit Age` some hours or days. | |
| 4 | Press Enter again at once. | It says `These are the newest. There are more in ….` with the time until it can fetch again. | |
| 5 | Press Esc. | You see `Searching`, and then passes. Note how many seconds it takes, and RES of `qubix-satellites` in `top`. | |
| 6 | Turn the network off, quit and open the app again. | It shows the same passes, without a network. | |
| 7 | Compare a pass of the space station with a web site for your place. | The times are within some seconds, and the directions are the same. | |
| 8 | Open a pass by eye shortly before it starts, and go outside. | The countdown ends, the dot moves, and the satellite is where the dot is. | |
| 9 | Press C for Downlinks, and open a pass before it starts. Wait until it does. | First it shows `At Rise` and `At Set`, and then `Tune`. **Data** is the age of this satellite's orbit. | |

**If it fails:** When all passes are at a wrong time, note what `date` prints. When you see `curl isn't installed.`,
run `sudo apt install curl`.

## 12. Aircraft

**You need** a USB receiver with an RTL2832U chip, one of the [three that the guides name](5-hardware.md#usb-receivers), an antenna for 1090 MHz, and a window with much
sky. A whip antenna of 6.9 cm, or the shortest that came with the receiver, is enough. The app only receives.

**Prepare:** Install the program with `sudo apt install rtl-sdr`. Set the side switch to **Host**, and plug the
receiver into the left USB-A port.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Before the installation, open Aircraft. | It says `rtl-sdr isn't installed.` and shows the command. | |
| 2 | Before you plug the receiver in, open Aircraft. | It says `There is no USB receiver.` | |
| 3 | Plug it in and wait 10 seconds. | It starts by itself. | |
| 4 | Quit the app and run `./qubix-aircraft --check` as your own user. | It says `receiver works`, and after ten seconds the number of lines with a right checksum. `The receiver may not be used.` means a missing permission. Then note what `id` prints. | |
| 5 | Open Aircraft and press P. | It shows the place from GPS or Satellites. | |
| 6 | Look at the radar for some minutes. | You see arrows with trails that move smoothly. None jumps. | |
| 7 | Press C and compare one with an aircraft you see, or with a web site. | It has the same call sign, and nearly the same altitude and direction. | |
| 8 | Choose one, and press Enter. | `Look` says where in the sky it is. Look there. | |
| 9 | Take the antenna away for half a minute, and then for longer. | After 15 seconds the arrows are pale and have no line ahead, and the list has `~`. After a minute they are gone. | |
| 10 | Run `top` in Terminal while Aircraft is behind it, and then over SSH while it is in front. | Behind, there is no `rtl_adsb`. In front, note CPU and RES of `rtl_adsb` and `qubix-aircraft`. | |
| 11 | Pull out the receiver, wait, and plug it in again. | It says that the receiver is gone, and goes on by itself. | |
| 12 | Note the battery before and after ten minutes. If you have a USB hub with its own power, do it again with that. | The receiver works all the time both ways. | |

**If it fails:** With 0 lines, the cause is the antenna or its place. Many lines but few with a right checksum are normal for noise.
When you see `The receiver is in use.`, maybe the driver for television holds it. Note what `lsmod | grep dvb` prints.

## 13. External Keyboards

**You need** a USB keyboard, a Bluetooth keyboard, or both. The side switch is on **Host** for USB.

**State:** It is open. Only a keyboard that Linux simulates was tried on the device.

**What can go wrong:** Nothing can, because the keys of the device always work.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Terminal and plug in the USB keyboard. | It types at once. `./qubix log` has `external keyboards: 1`. | |
| 2 | Type every symbol, with and without Shift. | You get the characters that a US keyboard has there. | |
| 3 | Press Caps Lock and type. | You get capital letters, and the light is on. | |
| 4 | Hold a letter, and pull the cable meanwhile. | The letter repeats and stops. | |
| 5 | Press the logo key with Tab, H and J. | You get the App Switcher, help, and a picture in `screenshots`. | |
| 6 | Press the volume keys. | The volume changes. If not, note what `cat /proc/bus/input/devices` prints for the keyboard. | |
| 7 | Open an official app and use it, and then hold Esc for 3 seconds. | It gets the keys. Then you are Home. | |
| 8 | Open Settings, Wireless, Bluetooth Devices, and pair the Bluetooth keyboard. | You see a code to type on it, and then `Connected`. It types. | |
| 9 | Leave it until it sleeps, and then press a key. | After a moment it types again. | |
| 10 | Let the screen go dark and press a key. | The screen comes on, and the key isn't typed. | |
| 11 | Open Settings, Keys, and press Z on External Keyboards. | The keyboard does nothing more. C brings it back. | |

## 14. Radio

**You need** the USB receiver of the [Aircraft](#12-aircraft) test, with an antenna for FM broadcast. A wire of 75 cm is enough. The app only
receives.

**Prepare:** Prepare the receiver as for [Aircraft](#12-aircraft). Know the frequency of one local FM station.

| # | Step | What You Should See or Hear | Result |
| --- | --- | --- | --- |
| 1 | Run `./qubix-radio --check` as your own user. | It says `receiver works`, and close to 1.44 million samples a second. Much less means that the USB port or the processor is too slow. | |
| 2 | Open Radio, type your station such as `98.5`, and press Enter. | You hear its sound, and see a hump in the middle of the spectrum. | |
| 3 | Listen for five minutes. | There are no gaps, clicks or growing delay. The sound is neither dull nor sharp. | |
| 4 | Look at the middle of the hump. | It is at the mark. If all stations stand to one side, note by how many kHz. | |
| 5 | Press N some times, and then B. | It stops at stations that you can hear, and not beside them. | |
| 6 | Hold C for some seconds and let go. | The numbers run, and the sound is back within half a second. | |
| 7 | Press Enter and N, type a name, and press Enter. Quit and open the app again. | It plays the same station. The name is in the list. | |
| 8 | Look up first whether you may listen to aircraft where you are, and skip this step if not. Type the frequency of the weather or information recording of an airport near you, and press F and X. | While you type, a line says the frequency in MHz. Then it shows AM, and you hear silence or a voice. With squelch `Off` you hear noise. | |
| 9 | Use NFM with a handheld radio, if you may use one. | The voice is clear. It is silent when the radio stops sending. | |
| 10 | Hold Esc, open Editor and type for a while. | The sound goes on without gaps. | |
| 11 | Open Aircraft. | It says `Radio lets go of the receiver.`, and Aircraft works within three seconds. | |
| 12 | Hold Esc. | Radio goes on by itself. | |
| 13 | Pull out the receiver, wait, and plug it in again. | It says that the receiver is gone or missing, and goes on by itself. | |
| 14 | Press Space, and then run `pgrep rtl_tcp` in Terminal. Run it again after you quit Radio. | It prints nothing. | |
| 15 | Run `top` over SSH, with Radio in front and behind. | Note CPU and RES of `rtl_tcp` and `qubix-radio`. | |
| 16 | Play with headphones, and over Bluetooth. | The sound follows, as in Music. | |
| 17 | Leave Radio open and hold Esc for Home. Change the name of a station in `~/.config/qubix/radio.conf` with Editor, and save. Go back to Radio. | The list has the new name, and a notice says that the file was read again. | |

**If it fails:** When `starting` doesn't end, run `rtl_test` in Terminal and note what it prints. When a station is
everywhere, the signal is too strong. Take a shorter antenna and note it.

## 15. The Installed Package

**You need** the package from `./qubix package`, ADB or SSH, and ten minutes. **What can go wrong:** The screen stays empty. Then run
`qubix launcher set stock --now` over ADB. If that doesn't help, run `apt-get remove qubix-os` and restart the device.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | [Install it](../1-using-qubix-os/1-install.md#install) while the stock launcher runs. | The stock launcher goes on. `qubix launcher status` says Stock twice. | It worked. |
| 2 | Look for the Qubix tile, without a restart. | Its picture is beside Settings. | It worked. |
| 3 | Open the tile. | The greeting of Qubix OS appears within three seconds. Nothing of the stock launcher flickers through. | It worked, in 0.7 s. |
| 4 | Open Network, and also Settings, Wireless, Networks. | You see the networks around you, without a password prompt. | It worked. Joining one is still to try. |
| 5 | Play music. | You hear sound. | The device played it. Listen to it with the [Music tests](#8-music). |
| 6 | Open Settings, Launcher, and choose Stock Launcher. | You see a question, and then the stock launcher. | It worked, in 4.5 s. |
| 7 | Open the tile, and then Settings, Launcher. Press C on Start With. Restart from Settings, Power. | The device restarts without a password, into Qubix OS. **Look at the display itself:** a screenshot doesn't show whether the picture gets there. | It worked, tried by the owner after a fix. Before it the display kept the maker's logo. |
| 8 | Leave it for two minutes, let the screen go dark, and press a key. | It wakes. The keys work. | It worked with written key events. Try a real key. |
| 9 | Run `pkill -KILL -x qubix-system` over ADB. | Qubix OS is back after a second. | It worked. |
| 10 | Do the same, until it has ended four times within a minute. | The stock launcher comes back. `qubix launcher status` tells the reason. | It worked. |
| 11 | Run `./qubix push`, and then `./qubix stop`. | The launcher from before comes back. | It worked. |
| 12 | Open Home and All Apps in Qubix OS. | You see the official apps, and no tile for Qubix itself. | It worked. |
| 13 | Run `./qubix package --install` while Qubix OS runs, and then restart once. | Qubix OS goes on until the restart, and is back after it with Wi-Fi connected. | It worked, in 50 s. |
| 14 | Look at the Qubix tile in the stock launcher. | You see a cube in three colours. | It worked. |
| 15 | Set Qubix again, and then run `apt-get remove qubix-os` over ADB. | The stock launcher comes at once, and also after a restart. Its Qubix tile is gone. | It worked, without the restart. |

The results are from Dec 22, 2026, over ADB with written key events.

**What Changed Since Then**

Steps 1 to 4 need the package of this change. Steps 5 and 16 need a second user with `sudo adduser`, step 6 the internet and 100 MB of storage, and steps 7, 8, 10, 12 and 13 the repository on a computer with a USB cable.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Restart the device from Settings, Power, and with P on Home. | Nothing asks for a password. | |
| 2 | Join a network in Network, and forget it again. | Nothing asks for a password. | |
| 3 | Run `sudo apt-get install --reinstall firmware-brcm80211`. | It ends with `Processing triggers for qubix-os`. `head -2 /usr/lib/firmware/updates/brcm/*` shows a line with a checksum. | |
| 4 | Run `adb shell qubix launcher status` while Qubix OS runs, and while the stock launcher runs. | It answers for your user both times. | |
| 5 | Log in as the second user over SSH, and choose Turn Off in Settings, Power. | A count can show for a moment. Then Settings asks for your password, and no count covers the question. After the password the count starts from 15. | |
| 6 | Run `qubix rime-ice install` twice. The second time, press Ctrl+C during the 30 examples, and type Chinese in Editor. | The dictionary from before still works. `qubix rime-ice status` says that it is in use. | |
| 7 | Run `./qubix push` twice, and then `./qubix stop`. Do it once with the stock launcher from before, and once with Qubix OS. | Each push ends when the test copy has the screen. After the stop the launcher from before is back, and no two programs ever draw over each other. | |
| 8 | Run `./qubix push`, and choose another launcher in Settings, Launcher in the test copy. | It says that a test copy has the screen, and nothing opens beside it. | |
| 9 | Restart with Qubix OS as the default, and run `journalctl --user -b -u qubix.service`. | It starts as fast as before, and no `ExecStartPre` has failed. | |
| 10 | Run `./qubix mirror --record short.mp4 --fps 1`, and end it at once with Ctrl+C. Do it again, and pull the cable instead. | The first command saves a short video that plays, or says that there was no picture. The second says that the device is gone, and keeps what it has. | |
| 11 | Open nine apps, one after the other. | The ninth opens, and the one that you haven't used for longest is closed. | |
| 12 | Run `./qubix push`. Then run `adb shell qubix launcher status`, and `sudo apt remove qubix-os` in the Terminal of the test copy. | The status says `Test Copy`, with `Next Boot` as before. The removal ends with a message, and the test copy goes on. | |
| 13 | Run `./qubix push` again while the test copy runs, and pull the cable while the files are copied. | The launcher from before is on the screen and stays there. After another push the new test copy runs. | |
| 14 | Run `qubix launcher set stock --now --help`. | It shows how the command is used, and nothing changes. | |
| 15 | Run `mkfifo ~/recordings/feed.wav`, open Recorder, and delete that file again. | Recorder starts at once and doesn't list it. | |
| 16 | Log in as the second user over SSH too, while Qubix OS has the screen. Then run `sudo apt remove qubix-os` as the first user over SSH. | The stock launcher comes once, for the first user, and nothing draws over it. | |

## 16. The Battery Warning

**You need** a device whose battery is a little above 20%, without a cable, and time until it is empty. ADB is off then. Save your work first: the device turns off at the end.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Unplug the device, open Editor and use it until the battery is at 20%. | A box says that 20% is left. Typing does nothing until Enter closes it. It doesn't come back at 19%. | |
| 2 | Plug in the charger for a minute, and unplug it. Look at the number at the top. | A bolt is beside it meanwhile. At 20% or less the box comes once more. Above that it comes when the battery is back at 20%. Close it. | |
| 3 | Go on until 5%. | Only the number at the top shows it. | |
| 4 | Go on until 4%. | `Connect the charger.` stands in place of the title. You can still type. | |
| 5 | Hold Tab to lock, and wait until 3%. The screen may turn off meanwhile. Plug in the charger during the countdown. | The screen turns on, and its top counts down from 15 seconds. That goes away within 5 seconds, and the device stays on. | |
| 6 | Leave the charger connected, unlock, and look at the number at the top. Open an official app, and only then unplug the charger. Wait. | At 3% or less, the app makes way for Home within 5 seconds. With a higher number that happens once the battery is at 3%. Home counts down from 15. Then the device turns off as with Turn Off, and the screen is dark at the end. | |
| 7 | **Leave the switch on until the screen is dark and the red light on the left side is off.** Then connect the charger. | A charging light may come on. It is another one than the red light on the left side. | |
| 8 | Slide the power switch off, wait 5 seconds, and slide it on. Open Editor. | The text is still there. | |

**If the screen never goes dark,** don't use the switch yet. [When It Doesn't Turn Off](../1-using-qubix-os/3-home-screen.md#when-it-doesnt-turn-off) says what each case means.

## 17. Turn Off and Restart

**You need** ten minutes, a watch, and no cable at first. On one device the screen stayed lit after **Turn Off**, and on another it went dark, so do this on both. It stayed lit when the stock launcher hadn't run since the power was switched on, because only that one set the [pin of the light](5-hardware.md#checked-on-a-device). Qubix OS sets it now. So don't open the stock launcher before step 10. Nobody
knows yet whether the power is really off then, or only the processor stops. **What can go
wrong:** The device doesn't start. Then slide the power switch off, wait 10 seconds, and slide it on.

**Before each P,** hold Esc for Home: in an app, P is a letter. **After each Turn Off,** wait as in step 5, and start the device as in step 6. Leave the cable out, except in step 8.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Editor, write a new text, and don't save it. Hold Esc for Home, and press P. | You see Turn Off and Restart. | |
| 2 | Choose Restart. | It says `Restarting`, and a number counts down each second. The screen stays lit. The device is back in Qubix OS after about a minute. | It worked, also after the fix of Turn Off (Dec 24, 2026). |
| 3 | Open Editor. | It offers your text as a draft. | |
| 4 | Hold Esc for Home. Press P and choose Turn Off. Look at the number. | It says `Turning Off` and counts down from 15 without a stop. Note the number at which the screen goes dark. In a dark room nothing glows. | On one device the screen stayed lit. After the fix it is dark there, tried from Settings (Dec 24, 2026). The number wasn't noted. |
| 5 | **Leave the switch on until the screen is dark and the red light on the left side is off.** Then press some keys, and look for any light on the case. | Nothing reacts. Note a light that stays on. If the screen isn't dark at 0, the number counts up: note how far. | |
| 6 | Slide the power switch off, wait 5 seconds, and slide it on. | The screen is lit from the logo on, and Qubix OS comes with the brightness that you chose. | It starts again (Dec 24, 2026). |
| 7 | Run `journalctl -b -1 -n 5` in Terminal. | It ends with `Journal stopped`. An end without that means that something was cut off. | |
| 8 | Connect the cable to a computer. Hold Esc for Home, and turn off with P again. | The screen goes dark. Note the number, whether the light comes back later, and whether the device stays off and charges. | The screen is dark (Dec 24, 2026). |
| 9 | Take the cable out, and start the device. Turn off from Settings, under Power. Press F and C while the number counts, with nothing in the Grove port. | The same number counts down, and the keys do nothing. Settings doesn't show in between. | Settings flickered through a few times. After the fix it doesn't (Dec 24, 2026). |
| 10 | Open the stock launcher, choose Qubix there, and turn off with P. | The same as in step 4. | |

**If a picture or white comes after the black:** The card was closed before, and something gave the light power again. Note after how long, and whether the cable was in.

**If the screen never goes dark:** Note what it says and whether a key does anything, and find that in [When It Doesn't Turn Off](../1-using-qubix-os/3-home-screen.md#when-it-doesnt-turn-off).
It says when the switch is the last resort, and what can be lost. Run `ls /usr/lib/systemd/system-shutdown` after the next start. `qubix-dark` has to be there.

**If step 5 shows a light:** Note which one, its colour, and when it was on. The light for charging stays on with a cable. The red one on the left side means that the card may still be written, so wait. A light says that there is power
somewhere, and not whether the processor has stopped. When only another light is left, slide the power switch off, or the battery runs down.

## 18. The Tour with a Cap

**You need** the CC1101 cap, and ten minutes. The lessons work with samples, so the cap must do nothing. The tour was tried on a computer, but not yet with a cap.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Turn the device off, plug in the cap, and turn the device on. Write a line in Editor and save it. | Your file is there. | |
| 2 | Press Space on Home, type `tour`, and press Enter. Press Tab for All Topics, and choose **Messages by Radio**. | The guide says that a made-up contact answers and that nothing is sent. | |
| 3 | Press Enter, and follow the task. | Messages opens at once, and asks for neither a password nor a region. The cap stays dark if it has a light. | |
| 4 | Do **NFC Cards**, **Sub-GHz Listener** and **Infrared Remote** in the same way. | Each one shows samples. NFC doesn't notice a tag that you hold against the cap. | |
| 5 | Do **Keyboard and Mouse**, with a computer beside you that is paired with Keyboard. | A made-up computer answers. The real one gets no key. | |
| 6 | Leave the tour. Open Editor, and then Messages. | Your file is as before. Messages has your own channels and texts, and none of the made-up contact. | |

## 19. The Cap on the Lock Screen

**You need** a cap, better both, and five minutes. Only change caps while the device is off. The LoRa cap needs its antenna before it gets power.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Plug in the CC1101 cap while the device is off, turn it on, and hold Tab for 3 seconds. | Beside **Cap** it says `Not Checked`, or `Was` and the last cap. | |
| 2 | Unlock, open Listener until it shows signals, leave it, and lock again. | It says `Radio + NFC`. | |
| 3 | Do the same with NFC after a restart. | It says `Was Radio + NFC` before NFC was open, and `Radio + NFC` after it. | |
| 4 | Turn the device off, change to the LoRa cap, turn it on, open Messages, and lock. | It says `LoRa + GPS`. | |
| 5 | Turn the device off, take the cap away, turn it on, open Messages, and lock. | Messages says that it needs a cap, and the Lock Screen says `None`. | |

## 20. Tank Battle for Two

**You need** a second CardputerZero with the same version of Qubix OS. For the radio both need the same cap, **with the antenna**, and for infrared you need no cap. Each step stands alone. [The guide](../1-using-qubix-os/6-apps/26-tank-battle-for-two.md) says how to host and how to join.

**Prepare for steps 4 to 6, 8 and 9:** They send, so read [Before It Sends](../1-using-qubix-os/6-apps/15-messages.md#before-it-sends) first. Put both devices on a table with the antenna [for your region](../1-using-qubix-os/6-apps/15-messages.md#connect-the-cap), and keep your head and body at least 20 cm away from it. That is a precaution and no tested distance. Check whether you may send with this cap where you are: the calculation in Messages is no approval. If you aren't sure, do only the other steps, which need no cap. Then open Messages on both devices and confirm your region. The game sends with the power of a private channel.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Play a Duel over **Network**, with both devices in the same Wi-Fi. | The guest sees the host in the list. Both screens show the same battle, and your tank reacts at once. | A device and a computer have played, and it worked (Dec 26, 2026). |
| 2 | Play over Tailscale, with one device in another network, such as the hotspot of a phone. | It feels a little slower, but doesn't stop. | |
| 3 | [Pair the two](../1-using-qubix-os/6-apps/26-tank-battle-for-two.md#pair-the-two-devices), and play a Duel over **Bluetooth**. Then walk ten metres apart. | It works as over the network. When the connection breaks, both say within ten seconds that the other player is gone. | |
| 4 | Host over **LoRa or Sub-GHz**, and type the code on the other device. Play three rounds with the LoRa Cap (`Cap-LoRa-1262`) on both. | After both have pressed Enter, both show the same three seconds. Note how long you wait for a plan. | |
| 5 | Type a wrong code on the guest. | It says that nobody has answered. The host still waits. | |
| 6 | Do step 4 with the CC1101 Cap (`Cap-CC1101`) on both. | It works too, but slower. A device sends its next plan at the earliest 8.2 seconds after the last one in Europe, and 3.3 seconds elsewhere. A busy channel and repeats add to that. What you see is something else, as you also plan and watch the round: note how long the game itself says that it waits. | |
| 7 | Play three rounds over **Infrared**, half a metre apart. Then try one metre, two and three. | Both show the same rounds. Note the largest distance, and which side of the device has to point at the other one. | |
| 8 | During a game over the radio, hold Esc for Home. Then open Messages and send a text in a private channel. | The text goes out, so the game has let go of the radio. The other player reads that you have left. If the radio had to be silent just then, they read after two and a half minutes at most that no plan came. Note which it was, and after how long. | |
| 9 | On the guest turn off **Set by Network** in Settings and set the clock 15 minutes ahead. Then try to join over the radio, and turn **Set by Network** on again. | The host says that the clocks differ by more than 10 minutes. With the clock right again, the same two screens meet. | |
| 10 | After a game over the radio, press Enter on the host for another one. Then do it once more with the guest's cap out of reach, such as in another room. | Note the time until both play. Out of reach, the host says `No answer`, and Enter tries again. | |
| 11 | Do a rematch over **Infrared**, with a hand between the devices for five seconds. | The rematch still starts. | |
| 12 | Send your plan over the radio. Then take the other device out of reach before it answers. | The one that sent its plan ends after two minutes, and the other after two and a half. No tank moves on either. | |
| 13 | Turn Bluetooth off during a game over Bluetooth, once on each side. Turn Wi-Fi off during a game over the network. | Both say why the game ended. Note the words and the seconds. | |
| 14 | Play alone or for two with your thumbs: F X Z C or W A S D under the left one, and Space, Enter, L or K under the right one. | The tank turns while it fires. Note a key that is hard to reach. | |

**If step 7 fails,** run `./qubix-infrared --check` on one device, and press Enter in [Infrared](#1-infrared) on the other. If data arrives there, note the distance and the angle.

## 21. New Year with Firework

**You need** the device before midnight on Dec 31, with the right date and time. The greeting names the new year from Dec 1 on.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Firework at 23:55, and turn its sound on with M. | The show runs smoothly. Note whether the sound is too loud or too soft. | |
| 2 | Wait for midnight. | It counts the last ten seconds, and a grand finale writes the new year into the sky. | |
| 3 | Go Home on Jan 6, and on Jan 21. | On Jan 6 the last page has Catalogue and Firework. On Jan 21 it has only Catalogue, and Home works as before. | |

## 22. Updates and Backups

**You need** 0.1.0 on the device, a package of the next version from `./qubix package` or from a rehearsal of the release, ADB or SSH, and the charger. **What can go wrong:** The screen stays empty, or the update stops halfway. Then
follow [Recover](../1-using-qubix-os/8-update-back-up-and-recover.md#recover) over ADB. Copy your files to a computer first.

The package and its `.sha256` file are in `/var/cache/qubix-updates` on the device. `./qubix package` makes both in `zig-out/package`. Steps 1 to 10 need no repository. Step 11 needs the first release after 0.1.0. Steps 12 and 13 need the second one,
as the version that you start from has to have `qubix-update` already, and 0.1.0 doesn't.

**Step 3 needs two different packages,** and `apt` in step 1 kept none. Download [0.1.0](../1-using-qubix-os/8-update-back-up-and-recover.md#go-back-to-010-by-hand) into the same folder without installing it. 0.1.0 has no `qubix-update`, so a copy of the tool does the work. Write the exact name of the package from step 1 after `new=`, as packages of other versions may be in the folder too:

```sh
cd /var/cache/qubix-updates
echo "7bb05b27902f220c0c00e8ccc1ceb313c60054fd9583ae8d40a4ecf116385465  qubix-os_0.1.0_arm64.deb" | sudo tee qubix-os_0.1.0_arm64.deb.sha256
new=qubix-os_0.1.2_arm64.deb
cp /usr/bin/qubix-update ~/qubix-update &&
sha256sum -c qubix-os_0.1.0_arm64.deb.sha256 "$new.sha256" &&
sudo ~/qubix-update --file qubix-os_0.1.0_arm64.deb &&
sudo ~/qubix-update --file "$new"
cat kept
```

`sha256sum -c` has to say `OK` for both packages. If it doesn't, nothing is installed. The checksum of 0.1.0 is that of the published package. The last line has to show the new version after `current`, 0.1.0 after `previous`, and two different checksums.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Install the new package over 0.1.0 with `sudo apt install --reinstall ./<package>` in Qubix's own Terminal, while Qubix OS runs. | Qubix OS goes on. After a restart the order of Home, the theme, the scores and your notes are as before. | |
| 2 | Run `sudo qubix-update --file <package>` in Qubix's own Terminal, and wait until it says that you may close this. Press Fn+Tab, choose Terminal in the App Switcher, and press Backspace to close it. | A minute later `qubix-update --last-result` says that it is installed, and `dpkg --verify qubix-os` prints nothing. | |
| 3 | After the lines above, run `sudo qubix-update --file <package>` once more, and type `cat kept` again. Run `time qubix-update --check`. Run `sudo qubix-update --rollback`, and look at `kept` again. Then run `sudo ~/qubix-update --rollback`. | Installing the same package changes neither line. `--check` names 0.1.0 after Rollback. Note its seconds. After the first rollback the two have changed places, and `dpkg-query -W qubix-os` says 0.1.0. After the second one everything is as before, with the new version. | |
| 4 | Run `qubix-backup --export` and `qubix-backup --verify <file>` as your user. | It names a file in your home folder and says that it is complete. Note its size and the seconds. | |
| 5 | Do it with `--include-media`, with photos and songs on the device. | It works, and Qubix OS still reacts meanwhile. Note the seconds and `free -m`. | |
| 6 | Run `qubix-backup --restore <file>` in Qubix's own Terminal. | It refuses, as Qubix OS runs. | |
| 7 | Change the theme. Run `qubix launcher open stock` over SSH, restore the backup, and run `qubix launcher open qubix`. | The theme from before is back. The replaced file is in `~/qubix-replaced-…`. | |
| 8 | Run `qubix-update --restore-launcher` over SSH, once in the stock launcher and once in Qubix OS. | The first time Qubix OS gets the screen, and starts next time too. The second time it says that nothing had to be done. | |
| 9 | Run `sudo qubix-update --file <package>`, and turn the power off in the middle of the installation. Start again, and follow [Recover](../1-using-qubix-os/8-update-back-up-and-recover.md#recover). | The device starts, with either launcher. Qubix OS works after the repair. | |
| 10 | Type `qubix launcher set qubix`. Remove the package over SSH, run `sudo apt update`, and install it again. Type `qubix launcher status`, and restart the device. | `apt update` doesn't complain about a missing key. Your files are there. `status` says `Next Boot  Qubix` again, and Qubix OS starts with the device. The version that you remove has to be newer than 0.1.1. | |
| 11 | Run `qubix-update --check --json`. Then add the line `127.0.0.1 apt.qubik65536.top` to `/etc/hosts`, and run it again. Take the line out afterwards. | `source` is `https://apt.qubik65536.top` the first time, and `https://apt.ixor.tech` the second time. Only `qubix-update` changes the mirror by itself: `sudo apt update` fails with that line, until you [write another mirror](../1-using-qubix-os/8-update-back-up-and-recover.md#update-with-apt) into its file. | |
| 12 | With the first release after 0.1.0 installed, type `qubix launcher set qubix`. Run `sudo qubix-update --install`, close Terminal as in step 2 during the download, and wait. Type `cat kept` and `ls` in `/var/cache/qubix-updates`. **Restart the device before you go back.** Type `qubix launcher status` and `ls -l /run/user/1000/qubix-launcher`. Only then run `sudo qubix-update --rollback`, and type `cat kept` again. | The update and the way back work, and your files are the same. After the restart the new version has the screen, `Running` and `Next Boot` both say `Qubix`, and the file `qubix-launcher` is there with the time of this start. `--rollback` installs the package that was after `previous`. [Its checksum](../1-using-qubix-os/8-update-back-up-and-recover.md#what-rollback-installs) says whether that is the released one. After the update `kept` has no line with `pending` or `mark`. Folders like `run.…` and `staging.…` from before are gone, except for a `run.…` that is younger than a day. | Done. `sudo qubix-update --install` worked, from 0.1.2 to 0.1.3 (Dec 30, 2026). `--rollback` wasn't run again in this pass, and nothing was noted about `kept` and the launcher after the restart. |
| 13 | With the same older release installed, open Settings, Device, Updates. | Note whether `qubix-os` is in the list, and whether Update All installs it and Settings survives it. | Done. The update in Settings worked (Dec 30, 2026). |

## 23. Outputs and Microphones

**You need** earphones without a microphone, whose plug has two rings, and a wired headset, whose plug has three. Bluetooth headphones, a USB headset and a screen with HDMI are for the last steps. **What can go wrong:** The sound can be loud. Set the volume to 20% first, and hold
everything away from your ears until you have heard it.

After a recording, listen whether your voice is in it. In Terminal, `amixer -c ES8389Audio cget name='PGAL Select'` says which microphone is on: 1 is the built-in one, and 2 that of the plug.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open Settings, Sound, without a plug. | Output says `Automatic (Speaker)`, and Input `Automatic (Built-in)`. | |
| 2 | Plug the earphones in, and wait a second. | Output says `Automatic (Headphones)`. Input stays as it is. | |
| 3 | Record in Recorder with the earphones in, and play it. | Your voice from the built-in microphone is in your ears, and the speaker is silent. | |
| 4 | Start a recording without a plug, plug the earphones in, speak, pull them out, and speak again. | Your voice is there all the time, with a click at each change. Note how long a gap is. | |
| 5 | Talk in Messages with the earphones in, to another device or with the simulated peer. | The others hear you, and you hear them in the earphones. | |
| 6 | Turn the device off with the earphones in. Pull them out, turn it on, and record. | Your voice is in the recording. | |
| 7 | Plug the headset in, and choose **Headset Microphone** in Settings. Record while you speak at the microphone of the headset, and cover the one of the device. | Your voice is there. If it is silent, note the name of the headset and whether it is for a phone: its plug may be wired the other way. | |
| 8 | Pull the headset out, and look at Input. Record. Plug it in again, and look once more. | Input says `Built-in for Now`, and the recording has your voice. Then it says `Headset` again. | |
| 9 | Set Input back to Automatic. Choose **Headset Microphone** only in Recorder, with **A**. Record in Recorder, then talk in Messages. | Recorder uses the headset, and Messages the built-in microphone. | |
| 10 | Connect Bluetooth headphones. Look at Output and Input, and record. | Output names them. Input names them only if they have a microphone that the device can use. Otherwise it stays `Automatic (Built-in)`. Note which. | |
| 11 | Choose **Speaker** for Messages in Channels, Audio. Let the peer talk while the Bluetooth headphones play music from another app. | The music stays in the headphones, and the voice comes from the speaker. | |
| 12 | Choose the headphones in Settings, and turn them off. Turn them on again. | Their row says `Away`, and the sound goes to the speaker. Later it is back in them. | |
| 13 | Plug in a USB headset, and do steps 10 and 12 with it. | It is the same. | |
| 14 | Connect a screen over HDMI, with Output on Automatic. | Note what `Now` says, and where the sound is. Nobody knows yet which one PipeWire takes. Choose the screen, and then Automatic again. | |
| 15 | With the earphones in, press Fn+A twice. | Note whether the earphones get silent, and whether the speaker stays silent afterwards. | |
| 16 | Press **A** in Scope, and choose the other microphone. | The picture goes on with it after half a second. | |

## 24. Camera and Pictures

**State:** It is open. The times were measured on Jan 2, 2027, without the display and in a dark room.

**You need** daylight, and a JPEG from a phone. Copy it [to the device](../1-using-qubix-os/2-first-steps.md#where-your-files-are), into `~/photos`.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Restart the device, and open Camera. Leave it, and open it once more. | The picture is there in about two seconds the first time, and in less than one the second time. Note both. | |
| 2 | Move the device, and wave a hand in front of it. Then do it in a dark room. | The picture follows quickly and is upright, with the right colours. Note whether it is darker or has more noise than before. | |
| 3 | Put something at each edge of the picture, and take a photo. Zoom to 2x, pan to a corner and take another one. Press 4. | The picture stands still for about one and a half seconds. Each photo shows exactly what the screen showed. | |
| 4 | Open Files, go to `photos`, and press Enter on a photo. Hold C, and then press Z a few times. | Each photo fills in from the top in less than half a second. The keys never wait, and the title has the name of the picture that shows. | |
| 5 | Go to the JPEG in the same way, and press Esc while it says `Reading the Picture`. Open it again, and wait. | Esc works at once. The picture comes after one to four seconds. Note the time. A photo that a phone took upright may lie on its side. | |
| 6 | Press Fn+J on any screen, and open the new picture in Files. | It is sharp and fills the height between the bars. | |

## 25. Games under Two Thumbs

**State:** It is open. Programs pressed the keys on the device until now, without the display and without sound.

Hold the device with both hands, and play with your thumbs. To see a guide again that you have skipped, choose **How to Play** in the menu of a pause.

| # | Step | What You Should See | Result |
| --- | --- | --- | --- |
| 1 | Open each game for the first time: Snake, Tank Battle, Road Fighter, Trace, Bank Shot, and the five on the next page. | Its guide opens by itself. Note which step was hard to understand or to do. | |
| 2 | Leave a guide with Esc, close the game, and open it again. | The guide stays away. | |
| 3 | In each game press Esc three times while you play. | It pauses, goes on, and pauses. Nothing is lost. Quit to Menu leaves the game. | |
| 4 | Play one round of each game with F X Z C, and one with W A S D. | Both do the same. Note which one lies better, and whether you ever hit the wrong key. | |
| 5 | In Brickfall move with Z and C, and drop with F, W and Space. Hold a piece with E. | Note whether you dropped a piece when you wanted to hold it. | |
| 6 | In Apex drive three laps of Practice on Royal Park in a GT3. | The road moves evenly, without jerks. The sign comes early enough to brake. Note whether you can hold the car in the corners. | |
| 7 | Race there with Easy, Normal and Hard. | Note your place with each. Easy should be winnable soon, and Hard not at once. | |
| 8 | Drive F1 in Harbour, and Rally on Lakes and Snowfield. Pull K in a hairpin. | The classes feel different. The car jumps at the crests of Lakes. | |
| 9 | Drive a whole Weekend. | The board shows who starts where, and the grid of the race is the same. | |
| 10 | Turn the sound on in each game. | Each sound fits what happens. Note those that disturb. | |

**Next:** [Plan](7-plan.md) · **Back:** [Changing Qubix OS](README.md)

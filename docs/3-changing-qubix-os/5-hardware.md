# The Hardware

![The Front of the CardputerZero in the Emulator, with All Key Labels](../pictures/emulator-gray.png)

*This is the gray skin of the emulator. The Qubix cube stands in for the maker's logo.*

> [!IMPORTANT]
> **Every fact here has a mark.** *Official* means that it is from M5Stack's documents or product photos. *Checked* means that it was seen on a device. *To check* means neither yet. A fact from other software for this device has a section of its own.

| Section | What It Has |
| --- | --- |
| [Official](#official) | It has the chips, the ports, and the [caps](#caps) with their pins. |
| [Keyboard](#keyboard) | It has the layers of the keys, and what the driver sends. |
| [Checked on a Device](#checked-on-a-device) | It has Linux files, services, sound, radios and power. |
| [Found in Other CardputerZero Software](#found-in-other-cardputerzero-software) | These facts are not official and not checked. |
| [To Check](#to-check) | It has what somebody has to try. |

Qubix OS first ran on a CardputerZero on Dec 21, 2026. Both caps have been tried on it in part. What was found is in [Checked on a Device](#checked-on-a-device), and what is open in the [Hardware Tests](6-hardware-tests.md#what-is-still-open).

## Official

The source is M5Stack's [CardputerZero specifications and pin map](https://docs.m5stack.com/en/CardputerZero).

| Part | What It Is |
| --- | --- |
| Chip | It is an RP3A0 with four Cortex-A53 cores at 1 GHz and 512 MB of memory. |
| Screen | It has 1.9 inches, 320x170 pixels and an ST7789v3. |
| Keyboard | It has 46 keys and a TCA8418. |
| Size | It is 84 x 54 x 23.1 mm. |
| Battery | It has 1750 mAh, with a BQ27220 gauge. |
| Ports | It has USB-A, two USB-C, microSD, Grove, an audio jack, Ethernet through USB, and a 14-pin cap connector. |
| Audio | It has an ES8389 codec, a MEMS microphone, a speaker and a 3.5 mm TRRS input/output jack. |
| Headphones in the Jack | GPIO17 detects the plug, and the output changes to the headphones by itself. The amplifier of the speaker, on GPIO24, is only on without a plug. |
| Headset Microphone | There are two ways to wire the plug of a headset, CTIA and OMTP. The pin `PYG6_MIC_SW` of the chip M5IOE1 chooses: low is CTIA, and high is OMTP. Nothing in the documents says that the device can tell whether a plug has a microphone. |
| Wireless | It has 2.4 GHz Wi-Fi, Bluetooth 4.2 and BLE. |
| Infrared | It has a transmitter and a receiver. |
| Also Inside | It has a camera and a motion sensor, which the Lite doesn't have, and a clock. |

For [Keyboard](4-apps/05-keyboard.md) over USB, the right USB-C port
supports USB device mode. M5Stack calls this switch position *Slave*.
It disconnects the internal hub, so Ethernet, the left USB-A and USB-C
ports and the expansion bus USB connection are unavailable. Host mode
reconnects the hub. See [M5Stack's USB 2.0 description](https://docs.m5stack.com/en/CardputerZero).

The [official first-use guide](https://docs.m5stack.com/en/compute/cardputerzero/usage)
says to charge through USB-C2. The Lite ships without a microSD card.
Prepare one with the [official flashing guide](https://docs.m5stack.com/en/compute/cardputerzero/image)
and insert it with power off. Slide the switch right to start. First boot
can take longer than usual. An image with Qubix OS is [planned](7-plan.md#later).

**The red indicator** shows that the storage is read or written, and errors at the start. It repeats the yellow light of the CM0 inside. The light for charging is
another one: red while it charges, and green when the battery is full. The specifications say both. The owner found the red indicator on the left side, and waits until it is off before using the power switch (Dec 24, 2026).

### Caps

The cap connector uses these GPIO numbers. SPI has clock 11, data out 10, data in 9 and select 7.
The serial port has out 14 and in 15. I2C has data 2 and clock 3.

| Cap | What It Does | Chips |
| --- | --- | --- |
| [LoRa-1262](https://docs.m5stack.com/en/cap/Cap_LoRa-1262) | It has LoRa at 868 to 923 MHz, and GPS. | SX1262, ATGM336H-6N |
| [CC1101](https://docs.m5stack.com/en/cap/Cap_CC1101) | It has radio at 315, 433, 868 and 915 MHz, and NFC at 13.56 MHz. | CC1101, ST25R3916 |

These are the 14 pins of the cap connector, as printed in the official pin map:

| Pin | Signal | Pin | Signal |
| --- | --- | --- | --- |
| 1 | GPIO26 | 2 | 5 V In |
| 3 | GPIO23 | 4 | Ground |
| 5 | GPIO22 | 6 | 5 V Out |
| 7 | GPIO11, SPI Clock | 8 | GPIO2, I2C Data |
| 9 | GPIO10, SPI Data Out | 10 | GPIO3, I2C Clock |
| 11 | GPIO9, SPI Data In | 12 | GPIO14, Serial Out |
| 13 | GPIO7, SPI Select 1 | 14 | GPIO15, Serial In |

**No pin says that a cap is there,** and neither cap has a memory with its name. A chip answers only when the cap has 5 V, and the CC1101 also needs pin 1 high.
[The Lock Screen](3-system/07-screen-lock-and-battery.md#the-cap) says what an app has found.

Pins 1 and 3 are either these GPIO lines or a port of the USB hub. The 5 V of the connector
and of the Grove port is off until software turns it on. The Grove port shares its two lines with
the serial port or with I2C, so a Grove GPS and the LoRa cap's GPS can't be used at once.

| Cap | How Its Chips Are Reached |
| --- | --- |
| LoRa-1262 | The SX1262 sends with up to +22 dBm. The maker gives 3 dBi for the antenna that comes with it, and the certificate for the EU 3.54 dBi. [Its certificates](../../apps/messages/README.md#what-the-certificates-cover) cover 903.0 to 914.9 MHz with 8 mW in the USA, and 868.0 to 868.6 MHz with 9.69 dBm ERP in the EU. An antenna switch is on when P0 of an I2C expander, a PI4IOE5V6408, is high. The GPS sends on the serial port at 115200 baud, 8N1. |
| CC1101 | Pin 1 is POWER_EN. The CC1101 is on SPI select 1, and its GDO0 on pin 14. The antenna's path is chosen with RF_SW0, pin 12, and RF_SW1, the CC1101's GDO2. They are 0 and 1 for 315 MHz, 1 and 0 for 433 MHz, and 1 and 1 for 868 and 915 MHz. The ST25R3916's select is pin 5, and its interrupt pin 3. |

**Turn the device off before you plug in or remove a cap. Screw the antenna on the LoRa cap before
you plug the cap in, because a cap that gets power without its antenna can break.** The CC1101 cap comes with
three antennas: use the one for the frequency. The maker gives no number for how strong they are, and lists no certificate for this cap (read on Dec 23, 2026).

The [CC1101 cap specifications](https://docs.m5stack.com/en/cap/Cap_CC1101)
list NFC-A, NFC-B, NFC-F and NFC-V for reading and writing tags.
The [ST25R3916](https://www.st.com/en/nfc/st25r3916.html) also supports
card emulation for NFC-A and NFC-F. In that mode a reader sees the device
as a card.

See the [CC1101 cap ideas](7-plan.md#ideas).

### What the Apps Need

| Connect | For These Apps | Where |
| --- | --- | --- |
| LoRa Cap, `Cap-LoRa-1262` | Messages and Tank Battle over LoRa, and GPS | The Cap Connector, with the Device Turned Off |
| CC1101 Cap, `Cap-CC1101` | Messages and Tank Battle over Sub-GHz, Listener, and NFC | The Same |
| A [USB Receiver](#usb-receivers) with an RTL2832U, such as the RTL-SDR Blog V3 | Radio and Aircraft | The Left USB-A Port, with the Side Switch on Host |

#### USB Receivers

All three sticks that the guides name have an RTL2832U and a USB-A plug, and only receive. The numbers are from their makers. The software side is in [Checked on a Device](#checked-on-a-device).

| Choice | Stick | Tuner | Oscillator | Socket and Antennas | Current |
| --- | --- | --- | --- | --- | --- |
| Budget | [Nooelec NESDR Mini 2](https://www.nooelec.com/store/nesdr-mini-2.html) | R820T2, 25 to 1,750 MHz | It has no temperature compensation. | It is MCX, and a small telescopic antenna comes along. | The maker gives no number for this model. |
| Balanced | [RTL-SDR Blog V3](https://www.rtl-sdr.com/wp-content/uploads/2018/02/RTL-SDR-Blog-V3-Datasheet.pdf) | R820T2 or R860, 24 to 1,766 MHz | It is compensated, within about 1 ppm. | It is SMA. The kit has two rods of 23 to 100 cm and two of 5 to 13 cm. | It takes 270 to 280 mA typically. That isn't a limit. |
| Newer | [Nooelec NESDR SMArt v5](https://nooelec.com/datasheets/100700) | R820T2 or R860, 0.1 to 1,750 MHz | It is compensated, within 0.5 ppm. | It is SMA. The bundle has a telescopic antenna, one for 433 MHz and one for UHF. | It takes 270 mA at least, 300 mA typically and 330 mA at most. |

Each works for both apps, and [the guide](../1-using-qubix-os/6-apps/14-radio.md#which-antenna-for-which-app) says which antenna is for which. A quarter of the wave is 77 cm at 98 MHz and 6.9 cm at 1090 MHz, and a rod is a little shorter. Those lengths are calculated, and nobody has tried them with this device.
The [FlightAware Pro Stick Plus](https://flightaware.com/adsb/prostick/) lets through 1,075 to 1,105 MHz and lowers the rest by 30 dB, so it is only for Aircraft.

At 1090 MHz, 1 ppm is about 1.1 kHz. Aircraft and FM stations use signals hundreds of kHz wide, so the oscillator matters only for narrow FM and AM. The makers promise more range and less noise for the newer sticks. Nobody has measured that with this device.

| About Them | What Is Known | Mark |
| --- | --- | --- |
| Where They Are Sold | Searches show the V3 and the v5 on Amazon in the United States and in Canada, and the Mini 2 in the United States. For Canada the maker of the Mini 2 links to its shop there (Dec 27, 2026). A program couldn't read the pages themselves, so stock and prices weren't seen. | Checked in Search Results |
| The RTL-SDR Blog V4 and V4L | The V4 (R828D) works with librtlsdr from 2.0.2 on, but is hard to buy now. The V4L (R828S) [needs newer drivers](https://www.rtl-sdr.com/V4l/) than Debian has, and receives nothing without them. | Official, from the Maker of the Stick |
| The Current of the USB Ports | M5Stack gives no number. Use a powered USB hub if the receiver stops or the device restarts. | To Check |
| A Receiver with USB-C | The V3 is also sold with a USB-C socket in place of the plug, without a cable. In Host mode the left USB-C port is on the same USB hub as the USB-A port. An adapter to the USB-A port is another option. | Official for the Hub, To Check with a Receiver |

## Keyboard

**Official.** The [keyboard guide](https://docs.m5stack.com/en/compute/cardputerzero/usage)
describes three ways to use Shift, Sym or Fn. Hold for as long as needed
(steady indicator), tap for one key (slow flash), or tap twice to lock
(fast flash). Tap the locked key once to release it.

Each key has up to three legends:

| Colour | Layer | Example on F, H and U |
| --- | --- | --- |
| Black or White | The Key Itself | `f`, `h`, `u` |
| Orange | With Fn | Up, Help, Darker |
| Blue | With Sym | Nothing, `<`, `[` |

- **There are no separate arrow keys.** Fn with `F X Z C` is up, down, left, right.
- **Media symbols** (checked against a device photo). The orange symbols
  on `Q W E` are play/pause, previous and next.
  On `A S D` they are mute, quieter and louder. See the
  [emulator keyboard layout](../../emulator/src/keyboard.rs) and
  [Media Remote](4-apps/05-keyboard.md#media-remote).
- **Shift with a number has no code of its own.** The driver sends Shift and the number, and the kit makes the symbol of a PC keyboard of it.
- **The Sym characters have codes of their own.** `!` arrives with the code that means `[` on a PC keyboard.
  [keyboard.zig](../../kit/keyboard.zig) maps those codes to their printed symbols.
- **The two keys beside the screen do two things.** A dot means tap, a bar means hold: Esc and
  Home on the left, Tab and Lock on the right.
- **Shift and held keys** (official for Linux, see its
  [input event codes](https://www.kernel.org/doc/html/latest/input/event-codes.html)).
  Shift is code 42 on the left and 54 on the right. A key event's value is 1 for a press,
  0 for a release and 2 for a repeat while the key is held.
  [keyboard.zig](../../kit/keyboard.zig) passes Shift and repeats on to apps. Checked on the
  device: Shift is 42, and the driver sends **no repeats** (value 2) at all, so a held key
  arrives as one press and one release.
- **A key keeps its code while it is down** (read in the code of the driver on the device on Dec 29, 2026, not tried by hand). The driver notes the code at the
  press and sends the same one at the release, also when Fn or Sym changed meanwhile. On Linux the kit [relies on it](3-system/15-how-apps-run.md#one-owner-for-each-press):
  it drops the release of a code that didn't go down.
- **Sym** (checked on the device). [keyboard.zig](../../kit/keyboard.zig) takes code 383 for Sym,
  and also reports Sym for a code that only the Sym layer sends, such as that of `!`.
- **Tapped modifiers** (checked on the device). The driver latches Shift, Sym and Fn itself: a
  tapped one is sent as down at the tap and up right after the next key, so it is still down
  when that key arrives. A double tap locks it, sent as down until the next tap. Ctrl is
  not latched: a tap sends down and up at once, so Ctrl has to be held.

## Checked on a Device

These facts were checked on one CardputerZero with the stock image, over ADB, on Dec 21, 2026 unless a row has its own date.

| Part | What the Device Has |
| --- | --- |
| System | It runs Debian 13 (trixie) with Linux 6.18 for the Raspberry Pi, on arm64. Linux has 352 MB of memory and 351 MB of swap. The root has 29 GB, on `/dev/mmcblk0p2`. |
| Board | It is a Raspberry Pi Compute Module 0 Rev 1.0, with the chip BCM2710 and the device tree `bcm2710-rpi-cm0.dtb`. It has no EEPROM with a bootloader, as the Raspberry Pi 4 and 5 have (Dec 28, 2026). |
| Start | The chip reads `bootcode.bin` from the card, and then come `start.elf`, `config.txt`, `cmdline.txt`, `kernel8.img` (10 MB), `initramfs8` (23 MB), the device tree and `overlays/`. `CardputerZero_splash_custom.bin` is there too (Dec 28, 2026). |
| Card | `/dev/mmcblk0p1` is the boot partition, with 512 MB of FAT on `/boot/firmware`. `/dev/mmcblk0p2` is `/`, with ext4 (Dec 28, 2026). |
| Memory for Files | `/tmp` is a `tmpfs` of 177 MB in the memory. About 140 MB of the memory are free when nothing is open, so a large download belongs on the card. The swap is `zram0` and `loop0` (Dec 28, 2026). |
| Display | It is `/dev/fb_lcd`, a link to `/dev/fb0` (`panel-mipi-dbid`), with 320 x 170 pixels, 16 bits per pixel and 640 bytes per row. Its device file is 110,592 bytes, the frame rounded up to whole 4 KB pages. The group `video` may open it. The panel is on SPI and the driver doesn't wait for it, so fast motion can show a seam. |
| Keyboard | It is `/dev/input/by-path/platform-3f804000.i2c-event` (`tca8418c`). The group `input` may open it. Writing input events into it, as root or in that group, reaches every program that reads it, as key presses do. `/dev/uinput` is for root only (checked Dec 22, 2026). |
| Key Codes | Esc is 1, Tab 15, Shift 42, Ctrl 29, Sym 383 and Fn 389. The driver applies the Fn layer: Fn+F is 103 (up), Fn+L 104 and Fn+M 109 (Page Up and Down), Fn+Q, W and E 164, 165 and 163, Fn+A, S and D 113, 114 and 115 (mute, quieter, louder), Fn+U and I 224 and 225 (darker, brighter). Fn+Tab, Fn+Space and Fn+Esc arrive as 389 with 15, 57 and 1; Fn+Esc in the order Fn down, Esc down, Esc up, Fn up. Sym+1 is 383 with 26, the code of `[`. |
| Held Esc and Tab | Held over an app, Esc goes Home and keeps the app paused, and Tab locks. The app never sees a held one. A tap reaches the app once: Esc goes back one level, and Tab completes once in Terminal. This was checked with written key events and with real presses, on Dec 21, 2026. |
| Modifier Flags | With real presses, the catalogue's Modifiers demo shows Sym and Fn for a held or a tapped Sym and for Fn with F, and Shift for Shift+A (Dec 21, 2026). |
| Disabled Colour | On the real display, the selected tab of disabled tabs reads clearly, marked with corners (Dec 21, 2026). |
| Other Input | The infrared receiver (`gpio_ir_recv`), HDMI and the headphone jack are input devices of their own. |
| Backlight | It is `/sys/class/backlight/backlight`, from 0 to 100. The group `video` may write `brightness`, and `max_brightness` is 100. |
| Volume | This works as the user, with `XDG_RUNTIME_DIR` set. `wpctl get-volume @DEFAULT_AUDIO_SINK@` prints `Volume: 0.60` or `Volume: 0.60 [MUTED]`, and `wpctl set-volume @DEFAULT_AUDIO_SINK@ 60%` and `wpctl set-mute @DEFAULT_AUDIO_SINK@ 0` change it (Dec 21, 2026). |
| Battery | It is in `/sys/class/power_supply/bq27220-0`. |
| 5 V Outputs | They are `/sys/class/leds/ext_5v_out` and `grove_5v_out`, with one `brightness` each. 0 is off, and 255 was read where it was on. Once EXT was on and Grove off. Both are off after a restart, without a cap. The group `gpio` may write them. Whether writing switches the 5 V is to check. |
| User | The first user is in the groups `video`, `input`, `audio`, `spi`, `i2c`, `gpio`, `dialout`, `plugdev` and `sudo`, so Qubix needs no root for the display, keys, sound, SPI or GPIO. |
| Stock Launcher | It is a systemd user service of that user, and holds `/dev/fb0`. Stopping the service frees the display, and starting it brings the launcher back. It is `APPLaunch.service` of the package `applaunch` (0.6.111), with `Restart=always`. An update of the package turns it on and starts it. Its tiles are the files in `/usr/share/APPLaunch/applications`, with pictures of 80 to 100 pixels (Dec 22, 2026). |
| Service Manager | It is systemd 257. The first user has a user session from the start, also without a login (`linger`). |
| ADB and SSH | `adbd` runs as root and an SSH server runs. |
| USB Gadget | There is one USB device controller, `/sys/class/udc/3f980000.usb`, and ADB's gadget holds it: `g1` in `/sys/kernel/config/usb_gadget`, with the function `ffs.adb` in `configs/c.1`. A second gadget can't be bound (`EBUSY`), so other functions have to join this one. `usb_f_hid` is a module that isn't loaded, so there is no `/dev/hidg*` at first. A service, `cardputer-adb-hotplug`, watches the controller's `state` and starts ADB's daemon over 1 to 2 s after it becomes `configured`, which unbinds the gadget and ends every program started from an ADB shell. |
| USB Gadget Bound Again | After an unbind and a bind without a gap the computer didn't see the change: `state` stayed `not attached` for ten minutes, with `UDC` set, until the cable was plugged in again. After that the computer took ADB, a boot keyboard and a pointer in one gadget, and `/dev/hidg0` took a report. `soft_connect` beside `state` takes `disconnect` and `connect`, for root only. Whether it does the same as the cable is to check. |
| Sudo | `sudo` asks the first user for a password, so `sudo -n` is refused. In a container with the same Debian, trixie with `sudo` 1.9.16p2, `sudo -S -v` with the password lets `sudo -n` of the same app work after it. This was checked on the device, also that a wrong password is refused. `/etc/sudoers.d/010_global-tty` sets `timestamp_type=global`, so after the right password every program of the user can use `sudo` for a while. |
| Official Apps | Their desktop entries are in `/usr/share/APPLaunch/applications`: 15 on the stock image. They read the keyboard and draw to `/dev/fb0` by themselves, run without root and survive SIGSTOP, but keys typed meanwhile wait in their queue. The packages for the CC1101 and GPS caps bring a `sudo` rule for their own program, so these three run as root without a password. |
| Chinese Input | `librime1t64` 1.13.1 and `rime-data-luna-pinyin` come from Debian. The first start takes 0.5 s, a key 11 to 60 ms, and `qubix-pinyin` has 13 MB resident when it starts and 24 MB after 30 sentences. With Rime-ice the first start takes 1.7 s, the slowest key of a sentence 15 to 100 ms, and it has 44 MB and then 76 MB resident, of which 30 MB can't be read from the card again. Downloading and trying Rime-ice took 76 s over Wi-Fi. |
| Programs | `python3`, `iw`, `nmcli`, `ssh`, `aplay`, `arecord`, `wpctl`, `rpicam-still`, `xdg-open`, `rsync` and `curl` are there. `ocaml`, `utop`, `rustc`, `cargo`, `go`, `yaegi`, `tailscale`, `whisper-cli`, `evtest` and `libcamera-still` are not. |
| Sound | PipeWire runs for the user and owns the ES8389, card 1, while it is in use. ALSA's default card is card 0, HDMI, which has no input, and there is no PipeWire plugin for ALSA: so `arecord` and `aplay` fail without a device name. `parec` and `pacat` work: with a delay of 50 ms, samples come every 50 ms, the first after about 300 ms. The microphone starts with a click. |
| Loudness of the Sound | The codec's gains for playing and for recording are at 0 dB, and its amplifier for the microphone at 24 dB. PipeWire's only output is `alsa_output.platform-sound.stereo-fallback`. So nothing made quiet speech louder on its way. Read, not listened to (Dec 23, 2026). |
| LoRa Cap | The SX1262 answers on `/dev/spidev0.1` with status 0x2A and no errors. The registers 0x0740 and 0x0741 (sync word), 0x08AC (gain of the receiver, 0x96 for the high one) and 0x08D8 (clamp of the amplifier) give back what was written. In a room it hears about -105 to -95 dBm at 912.5 and 915.0 MHz. It says TxDone 63 ms after the order to send 56 ms of LoRa. After the program the power is off as before (Dec 26, 2026). |
| Reset Pin of the LoRa Cap | Linux leaves GPIO26 as the last program had it. With the power off it was an input (`ip`), and after `qubix-messages --check` and after a relay of Tank Battle it stayed an output that is high (`op -- -- \| hi`). An output that was high before hides that. Now the helper of the power [puts the direction back](3-system/09-sound-light-and-radios.md#the-power-of-a-cap). That was tested with simulated files, and is to check on a device. |
| GPS of the LoRa Cap | It sends `$GNRMC`, `$GNVTG`, `$GNGGA`, `$GNGSA`, `$GNGLL`, `$GNZDA`, `$GPTXT` and a `GSV` for each of five systems, about 73 sentences in 5 seconds. None was damaged. Right after its power is on, only `$GPTXT` comes. There was no fix in the room (Dec 26, 2026). |
| Speech to Text | `whisper-cli` b5907 with `ggml-tiny.en.bin` took 65 seconds for one minute of clear speech, on all four cores with the lowest priority, and 150 MB of memory at most. Each word was right. The speech was made by a computer (Dec 26, 2026). |
| USB Receivers | Linux is `6.18.39+rpt-rpi-v8`, and `rtl-sdr` and `librtlsdr0` are `2.0.2-2+b1`. The udev rule of the package gives the USB devices `0bda:2832` and `0bda:2838` to the group `plugdev`, so they need no root. Linux has a driver of its own for the same two, `dvb_usb_rtl28xxu`, and librtlsdr takes the receiver from it. No receiver was connected, so **reception wasn't tested** (Dec 27, 2026). |
| Headphone Jack | It is an input device of its own, whose name ends with `Headphones`. The switch `SW_HEADPHONE_INSERT` says whether a plug is in, and a user in the group `input` can read it. Read without a plug. With one it is to check, with the [Hardware Tests](6-hardware-tests.md#5-messages) (Dec 23, 2026). |
| The Driver of the Sound | The device runs M5Stack's `cardputerzero-audio`. Its [source](https://github.com/m5stack/m5stack-linux-dtoverlays/blob/main/modules/CardputerZero/cardputerzero-audio.c) and the device tree say what happens at a plug. In: the speaker goes off, and the input changes to line 2 with `PGAL Select=Line 2P` and `PGAR Select=Line 2N`. Out: it changes back to line 1 with `Line 1P` and `Line 1N`. **It does so for each plug,** as it has only the one contact that says that a plug is in, and nothing that looks for a microphone. Read on the device and in the source, without a plug (Jan 1, 2027). |
| The Two Microphones | Line 1 is the built-in microphone: a quiet room gave about -75 to -84 dBFS. Line 2 is that of the jack by the driver's source, and without a plug it gave only silence, -91 dBFS. Measured without keeping any sound (Jan 1, 2027). A headset's microphone is to check. |
| Choosing the Microphone | A user in the group `audio` can set both controls with `amixer -c ES8389Audio`. It takes 26 ms, also during a recording. The sound then has one click. The speaker and the headphones are one output of PipeWire, and both microphones one input (Jan 1, 2027). |
| The Microphone after a Start | At the start the driver can't set the two controls, as they aren't there yet, and writes `failed to set PGAL Select=Line 1P: -2` into the log. Then `alsa-restore` brings back what was there when the device was turned off. So after that with a plug in, the built-in microphone may stay off. That is taken from the source, and to check. |
| Default Output and Input | PipeWire 1.4 takes the device with the highest priority: Bluetooth has 1010 for an output, a USB device mostly 1009, and the sound chip 1000. For inputs it is 1000 more. By its script a screen at the HDMI port has 1000 too, so which one wins is to check. With a name that isn't there, `parec` and `pacat` use the default without an error (Jan 1, 2027). |
| Camera | It is an IMX219, mounted upside down, and `--rotation 180` puts it right. `rpicam-vid --mode 1640:1232:10:P` at 640 x 480 shows the same view as a photo. Its first frame comes after 2 seconds, then 12.7 a second at `--framerate 15` and 25 a second at 30, for the same processor time for each frame. At 704 x 528 and 30 it gives a whole picture every 40 ms. Without `--flush` the end of a frame waits for the next one, so frames come in pairs. One program at a time can use the sensor. The sensor sends five pictures for six that are asked for: `--framerate 36` gives 30.0 and 40 gives 33.3. |
| Start of `rpicam-vid` | Version 1.15.0 loads all its plugins before it opens the camera, also when it uses none. The encoders, with the libraries of ffmpeg, take 0.96 s, and the preview and the effects 0.23 s. Without them the first picture of 704 x 528 comes after 0.6 s, and with them after 1.7 to 2.0 s. When nothing is in memory it is 1.6 and 5.4 to 5.9 s. `--encoder-libs`, `--preview-libs` and `--post-process-libs` with a folder that doesn't exist leave them out. `rpicam-still` has no `--encoder-libs`, and takes a photo in 0.8 s in place of 1.1 to 1.3 (Jan 1, 2027). |
| Stock Camera App | `/usr/bin/camera_app` uses libcamera directly, with 1640 x 1232 pixels in RGB565 and one buffer, at 25 pictures a second. Its first picture comes after 0.6 to 0.8 s, and after 1.5 to 1.6 s when nothing is in memory. It takes about a third of one core (Jan 1, 2027). |
| Pictures with ffmpeg | A JPEG of 1640 x 1232, scaled to the screen, takes 1.1 s and 58 MB, one of 4000 x 3000 takes 1.6 s and 73 MB, and one of 6000 x 4000 takes 3.2 s and 97 MB. The first time after a start takes about 3 s more (Jan 1, 2027). |
| Battery Gauge | `/sys/class/power_supply/bq27220-0/uevent` has the charge, voltage, current, temperature, full and designed charge, and the cycles. |
| ADB | It runs as `adbd.service`, and `cardputer-adb-hotplug.service` starts it again when the cable comes back. |
| Radio Switches | `nmcli radio wifi` says whether Wi-Fi is on, and `/sys/class/rfkill` lists Bluetooth and Wi-Fi. Turning them off is to check. |
| Wi-Fi Permissions | `nmcli general permissions` says, as the user without a login session, that scanning and turning Wi-Fi on or off are allowed. `network-control` and `settings.modify.system`, which joining and forgetting a network need, ask for an administrator (Dec 22, 2026). |
| Picture at the Start | `fb_load.service`, a system service, shows the maker's logo through `/dev/dri/card1` and stays its DRM master, the one program that decides what the display shows. It ends when `/proc` has the stock launcher's program, by its full path. Until then `/dev/fb0` can be drawn on and read back, but the display keeps the logo. `/sys/kernel/debug/dri/1/state` tells who has it: `allocated by = fb_load` or `[fbcon]` (Dec 22, 2026). |
| Power Switch | The maker's driver `powerfail_suo` watches GPIO6. By its own description and messages it does an emergency stop with Linux's SysRq: it writes what waits (S), makes the file systems read-only (U) and turns off (O). It waits 500 ms first, and also darkens the screen. Programs hear nothing of it. Three stops before were restarts by command, and their logs end with all file systems unmounted (Dec 22, 2026). |
| Turning Off by Command | `systemctl poweroff` is Linux's full sequence. One source says that it cuts the power, and another that the processor halts with the power still on. To check, with the [Hardware Tests](6-hardware-tests.md#17-turn-off-and-restart). |
| Backlight While Turning Off | Linux's drivers only turn it off at the very end, after the last message in the log. On one of two devices it stayed on, also after the package wrote 0 to `/sys/class/backlight/*/brightness` as the last step. Since the package also sets the pin below, that device is dark after Turn Off (Dec 24, 2026). |
| Pin of the Backlight | It is IO10 of the M5IOE1, the chip for more pins, and its PWM 4 dims the light. A PWM switches a pin quickly. A brightness of 0 stops the PWM, and then the pin has the level that it was given as a plain output. **After power-on that level is high,** so the light was on at 0. The driver of Linux never sets it. The stock launcher sets it low at each start, and its log says `set m5ioe1 line 9 low`. Since `gpioset` did the same, 10 reads of 10 gave low at 0. The chip works on without the processor, so it should keep the level after Turn Off, but nobody has read it then (Dec 24, 2026). |
| Brightness at the Start | It is 75 from the hardware. The stock launcher sets its saved one, or 100. `systemd-backlight` is masked, so nothing else keeps it (Dec 22, 2026). |
| Start | It takes about 30 s until the user's services start, and ADB is back after 50 s (Dec 22, 2026). |
| Sleeping Display | With the backlight at 0, the panel switched off through `/sys/class/graphics/fb0/blank` and the governor `powersave`, as a sleeping stock launcher can leave them, Qubix OS started with a dark screen. Now it switches the panel and the backlight on. Only root may write the governor here; newer packages of the stock launcher open it to the group `gpio` (Dec 22, 2026). |
| Wi-Fi and Bluetooth | Both use one antenna. The settings of Wi-Fi's firmware, `/usr/lib/firmware/brcm/brcmfmac43439-sdio.raspberrypi,0-compute-module.txt` of the package `firmware-brcm80211`, have `btc_mode=0`: Wi-Fi leaves Bluetooth no time. With it, music from an iPhone ended the connection, and the kernel logged about 200 `Unexpected continuation frame`. Linux prefers a file of the same name in `/usr/lib/firmware/updates/brcm` and reads it when it loads the driver, 13 s after the start, from the root file system. The stock image has none there. The maker's developers measured no broken frames with `btc_mode=1`, `btc_params1=0x7530` and `btc_params8=0x4e20`, and the package of Qubix OS [writes a file with these](../../packaging/postinst) (Dec 22, 2026). |
| Music and Keyboard over Bluetooth | Music from an iPhone works. Keyboard works with a Mac, also at the same time as Music. An iPhone that had paired for Music didn't list the keyboard: it was connected over Bluetooth Classic only, and keys need Bluetooth LE. After both had forgotten each other and Keyboard was paired first, it connected over Bluetooth LE. |
| Infrared and SPI | There are `/dev/lirc0` and `/dev/lirc1`, for the group `video`, and `/dev/spidev0.1`. `/dev/spidev0.2`, for the NFC cap, isn't there without its overlay. |
| Wi-Fi Name | Any user can read the connected network's name with the SIOCGIWESSID call, without a scan. |
| Wi-Fi Scan | A normal user can't start a scan with `iw`. `iw ... scan dump` then lists only the connected network. |
| Time Zone | `/etc/localtime` can point to a fixed offset (`Etc/GMT±N`) while `/etc/timezone` names a city, so the two may disagree. |

## Found in Other CardputerZero Software

These facts are not official and not yet checked on a device. Each comes from another project's
source or notes. Check it before relying on it.

| Part | What the Other Software Uses |
| --- | --- |
| LoRa Cap | The SX1262 is on `/dev/spidev0.1` (SPI0, chip select 1), with mode 0 and 1 to 2 MHz. On `/dev/gpiochip0`, reset is GPIO26, BUSY is GPIO22 and DIO1 is GPIO23. The TCXO gets 3.0 V from DIO3, and DIO2 is the RF switch. |
| LoRa Cap Power | EXT and Grove 5 V are on. It uses an I2C expander at 0x43 on `/dev/i2c-1`, and a line named `G5_HAT_5VOUT_EN`. Another source says that GPIO5 is the panel's TE line, so the two disagree. |
| CC1101 Cap | The CC1101 is on `/dev/spidev0.1`, with mode 0 and about 4 MHz. Its version register is 0x14 or 0x04, and its crystal has 26 MHz. GDO0 is on GPIO15, which the official pin map lists as serial in. |
| CC1101 Cap, Official Chat | It sends 2-FSK with 2,400 bit/s, 25.4 kHz to each side, sync word 0x12AD and a CRC, at 315, 433.92, 868 or 915 MHz and with up to 10 dBm. Its receiver is deaf for about 0.2 s after it has sent. |
| LoRa Cap, Official Chat | It sends with SF12, 125 kHz, coding rate 4/5, 20 symbols of preamble and sync word 0x34, at 912.5 MHz for `US`, 869.525 MHz for `EU_868` and 919.0 MHz for `ANZ`. Version 1.0.1 only has 868.0 MHz. |
| CC1101 Cap NFC | The ST25R3916 is on `/dev/spidev0.2` with SPI mode 1. Its chip select is on GPIO22 through the overlay `spi0-spidev2-gpio22-overlay`, loaded with `dtoverlay`. While it is loaded, GPIO22 is taken, and the LoRa cap needs that pin for BUSY. |
| CC1101 Cap Power | When GPIO26, POWER_EN, is low while the cap has 5 V, the display can freeze, as it shares the SPI bus. So an app that ends leaves the pin on while something else keeps the 5 V on. |
| Cap 5 V | It is switched with `/sys/class/leds/ext_5v_out/brightness`. Pins 1 and 3 are GPIO lines when `ext_usb_gpio_fun` is 0. |
| Wi-Fi | The chip is a BCM43439, which is 2.4 GHz only. `nmcli` can scan as the normal user, and `iw ... scan` needs root while `scan dump` doesn't. |
| USB Device Mode | It uses `dwc2` with `dtoverlay=dwc2`, and a GL852G hub is behind it. In Slave mode the hub and Ethernet drop. Back in Host mode they return in about 2 s. |
| Infrared | The receiver is on GPIO 13 (`dtoverlay=gpio-ir,gpio_pin=13`) and the transmitter on GPIO 12 (`dtoverlay=gpio-ir-tx,gpio_pin=12`). Each is a LIRC device. |
| Audio | The ES8389 codec is at I2C 0x10 over I2S. The AW8737A amplifier is enabled on GPIO 24, and headphones are detected on GPIO 17. PipeWire runs for the user, and `aplay` and `arecord` are used. The amplifier needs about 170 to 250 ms after a stream starts, and an open stream draws about 35 to 40 mA. |
| Camera | It is a Sony IMX219 with 8 MP, on CSI-2 with `dtoverlay=imx219` through libcamera. Its modes are 640×480, 1640×1232, 1920×1080 and 3280×2464. It is mounted upside down. The Lite doesn't have it. |
| Memory | About 352 MB are usable, which limits speech-to-text and compiling on the device. |
| Keyboard | Fn is code 389 and Sym 383. The driver applies the Fn layer itself, except on R, T, Y, G, V, Space, Enter, Tab, Esc and the modifiers. Fn+Esc arrives as Fn down, Esc down, Esc up, Fn up. Fn+Q, W and E send 164, 165 and 163. |

## To Check

The [Hardware Tests](6-hardware-tests.md) have the steps for the apps. This list has what nobody has checked yet.

**Start, Screen and Keys**

- Find out for an SD card image whether the firmware reads `autoboot.txt`, what `tryboot` does, and whether the watchdog restarts the board. [Updates and Images](3-system/21-updates-and-images.md#hardware-verification-required) has the questions.
- Try the [First Start](3-system/11-first-start.md) from a fresh image and on an existing installation. Check the times of the keyboard light, Pinyin, Wi-Fi and Ethernet, the clock after a restart, SSH, and an interruption. Find out how an existing configuration can be seen
  without changing it.
- Check the [Shortcuts](3-system/05-system-keys.md#shortcuts) with each order of letting go. The [decoder](../../kit/keyboard.zig) ignores Fn itself (code 389). Ctrl+Tab should change files, without a tab in the text and without locking.
- Look in a dark room whether the light is off once the [screen timeout](3-system/07-screen-lock-and-battery.md) makes the screen dark. Only the level of its [pin](#checked-on-a-device) was read.
- Compare the colours and the text on the real display with the emulator.
- Try the emulator on Linux and Windows. On macOS its window and its link to an app work.
- Find out which time zone the stock image sets in `/etc/localtime`, and whether its zone files list the changes up to 2037 or end early with a rule. [time.zig](../../kit/time.zig) reads both.
- Compare the battery's files in `/sys/class/power_supply/bq27220-0` and the Wi-Fi signal in `/proc/net/wireless` with what the status bar shows.

**Caps and Power**

- Check whether switching EXT Power and Grove Power works from [Quick Controls](3-system/03-quick-controls.md#quick-access-to-settings), and what a cap does then. With the CC1101 cap, a low GPIO26 while its 5 V is on may stop the display. Check that the display still changes after
  Listener or NFC has closed.
- Compare the pins of each cap with the connector and the drivers of Linux, starting with the [facts found in other software](#found-in-other-cardputerzero-software).
- Check SPI through [spi.zig](../../kit/spi.zig), and that the user may open `/dev/spidev0.1` without root with a cap on.
- Try [NFC](4-apps/09-nfc.md) with real tags. Use a second reader for a written tag and for a card that the device imitates. Record which phones and apps read each type of message.
- Try [Infrared](4-apps/10-infrared.md) with a real remote, also with held buttons that send repeat codes.
- Try [push-to-talk](4-apps/07-messages.md) between two devices. Note the delay, how well speech is understood, and lost packets. [Its README](../../apps/messages/README.md#regions) has the settings and the airtime of each region.

**Keyboard for a Computer**

- Check that the USB keyboard and mouse can join ADB's gadget, that ADB comes back after the start and after the end of a session, and whether writes to `/dev/hidg0` block when the computer doesn't read.
- Try [Keyboard](4-apps/05-keyboard.md) over USB and Bluetooth LE: pairing, connecting again, typing and moving the pointer, also with Space or Enter held. Check that the adapter can advertise while a phone plays music.
- Try both [ways to drag](4-apps/05-keyboard.md#mouse-controls) when the cable is pulled or the connection drops. No key or button may stay down, and the next click must work.
- Check that Fn+Esc sends one Escape, Esc returns to Devices and Fn+Space opens Modes. Alt+Tab and Ctrl+Esc should reach the computer.
- Check that Host brings back Ethernet and the USB ports.
- Try all six keys of the [Media Remote](4-apps/05-keyboard.md#media-remote) without Fn, on both connections. The volume of the CardputerZero must stay as it is.

**Sound and Camera**

- Measure the level of the microphone with speech. A quiet room gives about -57 dBFS. Find out how sound from another device over Bluetooth is routed. Pull out headphones while it plays, and change back to a song on the device.
- Try earphones, a headset, Bluetooth and USB with the [Hardware Tests](6-hardware-tests.md#23-outputs-and-microphones). Somebody else who made software for the device got no sound from the microphone of a headset. `PYG6_MIC_SW` may be the reason.
- Press Mute while headphones are in the jack. By the driver's source the mute of PipeWire is the switch of the speaker, so headphones may go on playing, and turning the sound on again may turn the speaker on too.
- Measure the delay of `pacat` through [audio.zig](../../kit/audio.zig), which the kit puts at 60 ms.
- Check in [Recorder](4-apps/13-recorder.md) how right the text is with speech from the microphone, and how long a clip of ten minutes takes. Try playback after cancelling it.
- Try [Scope](4-apps/14-scope.md) with silence, tones of 440 and 446 Hz, and an input that clips. Changing the view while it is frozen must keep the same samples.
- Compare the preview of [Camera](4-apps/12-camera.md) with the saved photo after zooming and panning. Try it on a Lite, which has no camera.

**Receivers**

- Try a USB receiver with an RTL2832U on the USB-A port, with the switch on Host, and one with USB-C on the left USB-C port, directly and with an adapter to USB-A. Check whether the port gives enough power while Wi-Fi and the speaker work too, whether librtlsdr really takes the receiver from the kernel's driver
  `dvb_usb_rtl28xxu`, and how much of the processor `rtl_adsb` needs.
- Check for [Radio](4-apps/20-radio.md) whether 1.44 million samples a second arrive without loss, and what `rtl_tcp` and `qubix-radio` need.

**Programs and Memory**

- Check whether `tailscale ping` and `tailscale switch` need operator rights. The stock image has no Tailscale.
- Find out whether `rustc` and `cargo` fit in the memory. A Rust REPL, a prompt that runs each line, doesn't: in an arm64 container evcxr used about 526 MB at the start and 600 MB soon after, and the device has 512 MB. So Rust has none.
- Measure the memory of Go's prompt, `yaegi -i` from the release downloads. On x86-64 it used about 69 MB after `import "fmt"`. The arm64 binary is 43 MB, static and stripped.
- Try to build OCaml apps for the device. It probably needs a Linux container.
- Linking Rust apps with Zig's linker drops `--fix-cortex-a53-843419`, which works around a bug in this family of chips. Put it back before a release, and check whether C++ and Zig programs need it too.

**Next:** [Hardware Tests](6-hardware-tests.md) · **Back:** [Changing Qubix OS](README.md)

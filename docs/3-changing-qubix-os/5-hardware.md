# The Hardware

![The front of the CardputerZero as the emulator draws it, with all key labels](../pictures/emulator-gray.png)

*The gray skin of the emulator. The Qubix cube stands in for the maker's logo.*

> [!IMPORTANT]
> **Every fact here has a mark.** *Official* is from M5Stack's documents or product photos. *Checked* was seen on a device. *To check* is neither yet. A fact from other software for this device has a section of its own.

| Section | What It Has |
| --- | --- |
| [Official](#official) | Chips, ports, and the [caps](#caps) with their pins. |
| [Keyboard](#keyboard) | The layers of the keys, and what the driver sends. |
| [Checked on a device](#checked-on-a-device) | Linux files, services, sound, radios, power. |
| [Found in other CardputerZero software](#found-in-other-cardputerzero-software) | Not official, not checked. |
| [To check](#to-check) | What somebody has to try. |

Qubix OS first ran on a CardputerZero on Dec 21, 2026. No cap has been tried yet.

## Official

Source · [M5Stack CardputerZero specifications and pin map](https://docs.m5stack.com/en/CardputerZero)

|  |  |
| --- | --- |
| Chip | RP3A0, four Cortex-A53 cores at 1 GHz, 512 MB of memory. |
| Screen | 1.9 inch, 320x170, ST7789v3. |
| Keyboard | 46 Keys, TCA8418 |
| Size | 84 x 54 x 23.1 mm. |
| Battery | 1750 mAh, with a BQ27220 gauge. |
| Ports | USB-A, two USB-C, microSD, Grove, audio jack, Ethernet through USB, 14-pin cap connector. |
| Audio | ES8389 codec, MEMS microphone, speaker and 3.5 mm TRRS input/output jack. |
| Wireless | 2.4 GHz Wi-Fi, Bluetooth 4.2 and BLE. |
| Infrared | Transmitter and receiver. |
| Also Inside | Camera (not in the Lite), motion sensor (not in the Lite), clock. |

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

### Caps

Cap connector: SPI clock 11, data out 10, data in 9, select 7; serial out 14, in 15;
I2C data 2, clock 3 (GPIO numbers).

| Cap | What It Does | Chips |
| --- | --- | --- |
| [LoRa-1262](https://docs.m5stack.com/en/cap/Cap_LoRa-1262) | LoRa at 868 to 923 MHz, and GPS. | SX1262, ATGM336H-6N |
| [CC1101](https://docs.m5stack.com/en/cap/Cap_CC1101) | Radio at 315, 433, 868 and 915 MHz, plus NFC at 13.56 MHz. | CC1101, ST25R3916 |

The 14 pins of the cap connector, as printed in the official pin map:

| Pin | Signal | Pin | Signal |
| --- | --- | --- | --- |
| 1 | GPIO26 | 2 | 5 V In |
| 3 | GPIO23 | 4 | Ground |
| 5 | GPIO22 | 6 | 5 V Out |
| 7 | GPIO11, SPI Clock | 8 | GPIO2, I2C Data |
| 9 | GPIO10, SPI Data Out | 10 | GPIO3, I2C Clock |
| 11 | GPIO9, SPI Data In | 12 | GPIO14, Serial Out |
| 13 | GPIO7, SPI Select 1 | 14 | GPIO15, Serial In |

Pins 1 and 3 are either these GPIO lines or a port of the USB hub. The 5 V of the connector
and of the Grove port is off until software turns it on. The Grove port shares its two lines with
the serial port or with I2C, so a Grove GPS and the LoRa cap's GPS can't be used at once.

| Cap | How Its Chips Are Reached |
| --- | --- |
| LoRa-1262 | SX1262, up to +22 dBm. An antenna switch, which is on when P0 of an I2C expander, a PI4IOE5V6408, is high. The GPS sends on the serial port at 115200 baud, 8N1. |
| CC1101 | Pin 1 is POWER_EN. The CC1101 is on SPI select 1, its GDO0 on pin 14; the antenna's path is chosen with RF_SW0, pin 12, and RF_SW1, the CC1101's GDO2: 0 and 1 for 315 MHz, 1 and 0 for 433 MHz, 1 and 1 for 868 and 915 MHz. The ST25R3916's select is pin 5, its interrupt pin 3. |

**Turn the device off before you plug in or remove a cap. Never power the LoRa cap
without its antenna: it can break.**

The [CC1101 cap specifications](https://docs.m5stack.com/en/cap/Cap_CC1101)
list NFC-A, NFC-B, NFC-F and NFC-V for reading and writing tags.
The [ST25R3916](https://www.st.com/en/nfc/st25r3916.html) also supports
card emulation for NFC-A and NFC-F. In that mode a reader sees the device
as a card.

See [which apps need a cap](4-apps/README.md#all-apps) and the
[CC1101 cap ideas](7-plan.md#ideas).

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
  [Media remote](4-apps/05-keyboard.md#media-remote).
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
- **Sym** (checked on the device). [keyboard.zig](../../kit/keyboard.zig) takes code 383 for Sym,
  and also reports Sym for a code that only the Sym layer sends, such as that of `!`.
- **Tapped modifiers** (checked on the device). The driver latches Shift, Sym and Fn itself: a
  tapped one is sent as down at the tap and up right after the next key, so it is still down
  when that key arrives. A double tap locks it, sent as down until the next tap. Ctrl is
  not latched: a tap sends down and up at once, so Ctrl has to be held.

## Checked on a Device

Checked on one CardputerZero with the stock image, over ADB, on Dec 21, 2026 unless a row has its own date.

| Part | What the Device Has |
| --- | --- |
| System | Debian 13 (trixie), Linux 6.18 for the Raspberry Pi, arm64. 352 MB of memory for Linux and 351 MB of swap. A 29 GB root on `/dev/mmcblk0p2`. |
| Display | `/dev/fb_lcd`, a link to `/dev/fb0` (`panel-mipi-dbid`): 320 x 170, 16 bits per pixel, 640 bytes per row. Its device file is 110,592 bytes, the frame rounded up to whole 4 KB pages. The group `video` may open it. The panel is on SPI and the driver doesn't wait for it, so fast motion can show a seam. |
| Keyboard | `/dev/input/by-path/platform-3f804000.i2c-event` (`tca8418c`). The group `input` may open it. Writing input events into it, as root or in that group, reaches every program that reads it, as key presses do. `/dev/uinput` is for root only (checked Dec 22, 2026). |
| Key Codes | Esc 1, Tab 15, Shift 42, Ctrl 29, Sym 383, Fn 389. The driver applies the Fn layer: Fn+F is 103 (up), Fn+L 104 and Fn+M 109 (Page Up and Down), Fn+Q, W and E 164, 165 and 163, Fn+A, S and D 113, 114 and 115 (mute, quieter, louder), Fn+U and I 224 and 225 (darker, brighter). Fn+Tab, Fn+Space and Fn+Esc arrive as 389 with 15, 57 and 1; Fn+Esc in the order Fn down, Esc down, Esc up, Fn up. Sym+1 is 383 with 26, the code of `[`. |
| Held Esc and Tab. | Held over an app, Esc goes Home and keeps the app paused, and Tab locks; the app never sees a held one. A tap reaches the app once (Esc goes back one level; Tab completes once in Terminal). Checked with written key events and with real presses, Dec 21, 2026. |
| Modifier Flags | With real presses, the catalogue's Modifiers demo shows Sym and Fn for a held or a tapped Sym and for Fn with F, and Shift for Shift+A (Dec 21, 2026). |
| Disabled Colour | On the real display, the selected tab of disabled tabs reads clearly, marked with corners (Dec 21, 2026). |
| Other Input | The infrared receiver (`gpio_ir_recv`), HDMI and the headphone jack are input devices of their own. |
| Backlight | `/sys/class/backlight/backlight`, from 0 to 100. The group `video` may write `brightness`, and `max_brightness` is 100. |
| Volume | As the user, with `XDG_RUNTIME_DIR` set: `wpctl get-volume @DEFAULT_AUDIO_SINK@` prints `Volume: 0.60` or `Volume: 0.60 [MUTED]`, and `wpctl set-volume @DEFAULT_AUDIO_SINK@ 60%` and `wpctl set-mute @DEFAULT_AUDIO_SINK@ 0` change it (Dec 21, 2026). |
| Battery | `/sys/class/power_supply/bq27220-0` |
| 5 V Outputs | `/sys/class/leds/ext_5v_out` and `grove_5v_out`, with one `brightness` each. 0 is off, and 255 was read where it was on. Once EXT was on and Grove off. Both are off after a restart, without a cap. The group `gpio` may write them. Whether writing switches the 5 V is to check. |
| User | The first user is in the groups `video`, `input`, `audio`, `spi`, `i2c`, `gpio`, `dialout` and `sudo`, so Qubix needs no root for the display, keys, sound, SPI or GPIO. |
| Stock Launcher | A systemd user service of that user, holding `/dev/fb0`. Stopping the service frees the display; starting it brings the launcher back. It is `APPLaunch.service` of the package `applaunch` (0.6.111), with `Restart=always`. An update of the package turns it on and starts it. Its tiles are the files in `/usr/share/APPLaunch/applications`, with pictures of 80 to 100 pixels (Dec 22, 2026). |
| Service Manager | Systemd 257. The first user has a user session from the start, also without a login (`linger`). |
| ADB and SSH. | `adbd` runs as root and an SSH server runs. |
| USB Gadget | One USB device controller, `/sys/class/udc/3f980000.usb`, and ADB's gadget holds it: `g1` in `/sys/kernel/config/usb_gadget`, with the function `ffs.adb` in `configs/c.1`. A second gadget can't be bound (`EBUSY`), so other functions have to join this one. `usb_f_hid` is a module that isn't loaded, so there is no `/dev/hidg*` at first. A service, `cardputer-adb-hotplug`, watches the controller's `state` and starts ADB's daemon over 1 to 2 s after it becomes `configured`, which unbinds the gadget and ends every program started from an ADB shell. |
| USB gadget bound again. | After an unbind and a bind without a gap the computer didn't see the change: `state` stayed `not attached` for ten minutes, with `UDC` set, until the cable was plugged in again. After that the computer took ADB, a boot keyboard and a pointer in one gadget, and `/dev/hidg0` took a report. `soft_connect` beside `state` takes `disconnect` and `connect`, for root only; whether it does the same as the cable is to check. |
| Sudo | `sudo` asks the first user for a password, so `sudo -n` is refused. In a container with the same Debian, trixie with `sudo` 1.9.16p2, `sudo -S -v` with the password lets `sudo -n` of the same app work after it. Checked on the device, also that a wrong password is refused. `/etc/sudoers.d/010_global-tty` sets `timestamp_type=global`, so after the right password every program of the user can use `sudo` for a while. |
| Official Apps | Their desktop entries are in `/usr/share/APPLaunch/applications`: 15 on the stock image. They read the keyboard and draw to `/dev/fb0` by themselves, run without root and survive SIGSTOP, but keys typed meanwhile wait in their queue. The packages for the CC1101 and GPS caps bring a `sudo` rule for their own program, so these three run as root without a password. |
| Chinese Input | `librime1t64` 1.13.1 and `rime-data-luna-pinyin` come from Debian. The first start takes 0.5 s, a key 11 to 60 ms, and `qubix-pinyin` has 13 MB resident when it starts and 24 MB after 30 sentences. |
| Programs | `python3`, `iw`, `nmcli`, `ssh`, `aplay`, `arecord`, `wpctl`, `rpicam-still`, `xdg-open`, `rsync` and `curl` are there. `ocaml`, `utop`, `rustc`, `cargo`, `go`, `yaegi`, `tailscale`, `whisper-cli`, `evtest` and `libcamera-still` are not. |
| Sound | PipeWire runs for the user and owns the ES8389, card 1, while it is in use. ALSA's default card is card 0, HDMI, which has no input, and there is no PipeWire plugin for ALSA: so `arecord` and `aplay` fail without a device name. `parec` and `pacat` work: with a delay of 50 ms, samples come every 50 ms, the first after about 300 ms. The microphone starts with a click. |
| Camera | An IMX219, mounted upside down: `--rotation 180` puts it right. `rpicam-vid --mode 1640:1232:10:P` at 640 x 480 shows the same view as a photo. Its first frame comes after 2 seconds, then 12.7 a second. One program at a time can use the sensor. |
| Battery Gauge | `/sys/class/power_supply/bq27220-0/uevent` has the charge, voltage, current, temperature, full and designed charge, and the cycles. |
| ADB | `adbd.service`, and `cardputer-adb-hotplug.service`, which starts it again when the cable comes back. |
| Radio Switches | `nmcli radio wifi` says whether Wi-Fi is on, and `/sys/class/rfkill` lists Bluetooth and Wi-Fi. Turning them off is to check. |
| Wi-Fi Permissions | `nmcli general permissions`, as the user without a login session: scanning and turning Wi-Fi on or off are allowed. `network-control` and `settings.modify.system`, which joining and forgetting a network need, ask for an administrator (Dec 22, 2026). |
| Picture at the start. | `fb_load.service`, a system service, shows the maker's logo through `/dev/dri/card1` and stays its DRM master, the one program that decides what the display shows. It ends when `/proc` has the stock launcher's program, by its full path. Until then `/dev/fb0` can be drawn on and read back, but the display keeps the logo. `/sys/kernel/debug/dri/1/state` tells who has it: `allocated by = fb_load` or `[fbcon]` (Dec 22, 2026). |
| Brightness at the start. | 75 from the hardware. The stock launcher sets its saved one, or 100. `systemd-backlight` is masked, so nothing else keeps it (Dec 22, 2026). |
| Start | About 30 s until the user's services start, and ADB is back after 50 s (Dec 22, 2026). |
| Sleeping Display | With the backlight at 0, the panel switched off through `/sys/class/graphics/fb0/blank` and the governor `powersave`, as a sleeping stock launcher can leave them, Qubix OS started with a dark screen. Now it switches the panel and the backlight on. Only root may write the governor here; newer packages of the stock launcher open it to the group `gpio` (Dec 22, 2026). |
| Wi-Fi and Bluetooth. | Both use one antenna. The settings of Wi-Fi's firmware, `/usr/lib/firmware/brcm/brcmfmac43439-sdio.raspberrypi,0-compute-module.txt` of the package `firmware-brcm80211`, have `btc_mode=0`: Wi-Fi leaves Bluetooth no time. With it, music from an iPhone ended the connection, and the kernel logged about 200 `Unexpected continuation frame`. Linux prefers a file of the same name in `/usr/lib/firmware/updates/brcm` and reads it when it loads the driver, 13 s after the start, from the root file system. The stock image has none there. The maker's developers measured no broken frames with `btc_mode=1`, `btc_params1=0x7530` and `btc_params8=0x4e20`, and the package of Qubix OS [writes a file with these](../../packaging/postinst) (Dec 22, 2026). |
| Music and Keyboard over Bluetooth. | Music from an iPhone works. Keyboard works with a Mac, also at the same time as Music. An iPhone doesn't show the keyboard in its list of Bluetooth devices, and the cause is being looked for (tried by the owner, Dec 22, 2026). |
| Infrared, SPI | `/dev/lirc0` and `/dev/lirc1`, for the group `video`, and `/dev/spidev0.1`. `/dev/spidev0.2`, for the NFC cap, isn't there without its overlay. |
| Wi-Fi Name | Any user can read the connected network's name with the SIOCGIWESSID call, without a scan. |
| Wi-Fi Scan | A normal user can't start a scan with `iw`; `iw ... scan dump` then lists only the connected network. |
| Time Zone | `/etc/localtime` can point to a fixed offset (`Etc/GMT±N`) while `/etc/timezone` names a city, so the two may disagree. |

## Found in Other CardputerZero Software

Not official and not yet checked on a device: each fact comes from another project's
source or notes. Check it before relying on it.

| Part | What the Other Software Uses |
| --- | --- |
| LoRa Cap | SX1262 on `/dev/spidev0.1` (SPI0, chip select 1), mode 0, 1 to 2 MHz. Reset GPIO26, BUSY GPIO22, DIO1 GPIO23 on `/dev/gpiochip0`. TCXO at 3.0 V on DIO3, DIO2 as the RF switch. |
| LoRa Cap Power | EXT and Grove 5 V on, an I2C expander at 0x43 on `/dev/i2c-1`, and a line named `G5_HAT_5VOUT_EN`. Another source says GPIO5 is the panel's TE line, so the two disagree. |
| CC1101 Cap | CC1101 on `/dev/spidev0.1`, mode 0, about 4 MHz, version register 0x14 or 0x04, GDO0 on GPIO15 (the official pin map lists 15 as serial in). 26 MHz crystal. |
| CC1101 Cap NFC | ST25R3916 on `/dev/spidev0.2`, SPI mode 1, with chip select on GPIO22 through the overlay `spi0-spidev2-gpio22-overlay`, loaded with `dtoverlay`. While it is loaded, GPIO22 is taken, and the LoRa cap needs that pin for BUSY. |
| CC1101 Cap Power | With GPIO26, POWER_EN, low while the cap has 5 V, the display can freeze, as it shares the SPI bus. |
| Cap 5 V | `/sys/class/leds/ext_5v_out/brightness`. Pins 1 and 3 are GPIO lines when `ext_usb_gpio_fun` is 0. |
| Wi-Fi | A BCM43439, which is 2.4 GHz only. `nmcli` can scan as the normal user, and `iw ... scan` needs root while `scan dump` doesn't. |
| USB Device Mode | `dwc2` with `dtoverlay=dwc2`, a GL852G hub behind it. In Slave mode the hub and Ethernet drop; back in Host mode they return in about 2 s. |
| Infrared | Receiver on GPIO 13 (`dtoverlay=gpio-ir,gpio_pin=13`) and transmitter on GPIO 12 (`dtoverlay=gpio-ir-tx,gpio_pin=12`), each a LIRC device. |
| Audio | ES8389 codec at I2C 0x10 over I2S, AW8737A amplifier enabled on GPIO 24, headphone detection on GPIO 17. PipeWire runs for the user; `aplay` and `arecord` are used. The amplifier needs about 170 to 250 ms after a stream starts, and an open stream draws about 35 to 40 mA. |
| Camera | Sony IMX219, 8 MP, on CSI-2 with `dtoverlay=imx219` through libcamera; modes 640×480, 1640×1232, 1920×1080 and 3280×2464; mounted upside down. Not on the Lite. |
| Memory | About 352 MB usable, which limits speech-to-text and compiling on the device. |
| Keyboard | Fn is code 389 and Sym 383. The driver applies the Fn layer itself, except on R, T, Y, G, V, Space, Enter, Tab, Esc and the modifiers. Fn+Esc arrives as Fn down, Esc down, Esc up, Fn up. Fn+Q, W and E send 164, 165 and 163. |

## To Check

The [Hardware Tests](6-hardware-tests.md) have the steps for the apps. This list has what nobody has checked yet.

**Start, screen and keys**

- Try the [First Start](3-system/11-first-start.md) from a fresh image and on an existing installation: the times of the keyboard light, Pinyin, Wi-Fi and Ethernet, the clock after a restart, SSH, and an interruption. Find out how an existing configuration can be seen
  without changing it.
- Check the [shortcuts](3-system/05-system-keys.md#shortcuts) with each order of letting go. The [decoder](../../kit/keyboard.zig) ignores Fn itself (code 389). Ctrl+Tab should change files, without a tab in the text and without locking.
- Compare the colours and the text on the real display with the emulator.
- The emulator on Linux and Windows. On macOS its window and its link to an app work.
- Which time zone the stock image sets in `/etc/localtime`, and whether its zone files list the changes up to 2037 or end early with a rule. [time.zig](../../kit/time.zig) reads both.
- The battery's files in `/sys/class/power_supply/bq27220-0` and the Wi-Fi signal in `/proc/net/wireless`, next to what the status bar shows.

**Caps and power**

- Whether switching EXT and Grove power works from [Quick Controls](3-system/03-quick-controls.md#quick-access-to-settings), and what a cap does then. With the CC1101 cap, a low GPIO26 while its 5 V is on may stop the display. Check that the display still changes after
  Listener or NFC has closed.
- The pins of each cap against the connector and the drivers of Linux, starting with the [facts found in other software](#found-in-other-cardputerzero-software).
- SPI through [spi.zig](../../kit/spi.zig): that the user may open `/dev/spidev0.1` without root with a cap on.
- [NFC](4-apps/09-nfc.md) with real tags. Use a second reader for a written tag and for a card that the device imitates. Record which phones and apps read each type of message.
- [Infrared](4-apps/10-infrared.md) with a real remote, also with held buttons that send repeat codes.
- [Push-to-talk](4-apps/07-messages.md) between two devices: delay, how well speech is understood, lost packets. Check which radio settings and how much airtime are allowed in the region.

**Keyboard for a computer**

- That the USB keyboard and mouse can join ADB's gadget, that ADB comes back after the start and after the end of a session, and whether writes to `/dev/hidg0` block when the computer doesn't read.
- [Keyboard](4-apps/05-keyboard.md) over USB and Bluetooth LE: pairing, connecting again, typing and moving the pointer, also with Space or Enter held. That the adapter can advertise while a phone plays music.
- Both [ways to drag](4-apps/05-keyboard.md#mouse-controls), when the cable is pulled or the connection drops: no key or button may stay down, and the next click works.
- That Fn+Esc sends one Escape, Esc returns to Devices and Fn+Space opens Modes. Alt+Tab and Ctrl+Esc should reach the computer.
- That Host brings back Ethernet and the USB ports.
- All six keys of the [Media remote](4-apps/05-keyboard.md#media-remote) without Fn, on both connections. The volume of the CardputerZero must stay as it is.

**Sound and camera**

- The level of the microphone with speech: a quiet room gives about -57 dBFS. How headphones are detected, and how sound from another device over Bluetooth is routed. Pull out headphones while it plays, and change back to a song on the device.
- The delay of `pacat` through [audio.zig](../../kit/audio.zig), which the kit puts at 60 ms.
- [Recorder](4-apps/13-recorder.md): how long writing down speech takes, its highest memory, and how right the times are, for short and long clips. Playback after cancelling it.
- [Scope](4-apps/14-scope.md) with silence, tones of 440 and 446 Hz, and an input that clips. Changing the view while it is frozen must keep the same samples.
- [Camera](4-apps/12-camera.md): the preview against the saved photo after zooming and panning, and a Lite, which has no camera.

**Receivers**

- A USB receiver with an RTL2832U on the USB-A port, with the switch on Host: whether the port gives enough power (such receivers take about 300 mA), whether the user is in the group `plugdev` that Debian's udev rule for `rtl-sdr` names, whether the kernel's driver
  `dvb_usb_rtl28xxu` holds it, and how much of the processor `rtl_adsb` needs.
- For [Radio](4-apps/20-radio.md): whether 1.44 million samples a second arrive without loss, and what `rtl_tcp` and `qubix-radio` need.

**Programs and memory**

- Whether `tailscale ping` and `tailscale switch` need operator rights. The stock image has no Tailscale.
- How long `whisper-cli` takes, and whether `rustc` and `cargo` fit in the memory. A Rust REPL, a prompt that runs each line, doesn't: in an arm64 container evcxr used about 526 MB at the start and 600 MB soon after, and the device has 512 MB. So Rust has none.
- The memory of Go's prompt, `yaegi -i` from the release downloads. On x86-64 it used about 69 MB after `import "fmt"`. The arm64 binary is 43 MB, static and stripped.
- Building OCaml apps for the device. It probably needs a Linux container.
- Linking Rust apps with Zig's linker drops `--fix-cortex-a53-843419`, which works around a bug in this family of chips. Put it back before a release, and check whether C++ and Zig programs need it too.

**Next:** [Hardware Tests](6-hardware-tests.md) · **Back:** [Changing Qubix OS](README.md)

# The device

![The front of the CardputerZero as the emulator draws it, with all key labels](pictures/emulator-gray.png)

*The gray skin of the emulator. The Qubix cube stands in for the maker's logo.*

> [!IMPORTANT]
> **Qubix OS first ran on a CardputerZero on Dec 21, 2026.** It starts, draws, takes key
> events and gives the display back to the stock launcher. The apps and most of the hardware
> are still tested only with the emulator and simulated Linux files.

[Official](#official) covers the device and [caps](#caps) as described in M5Stack's
documents or product photos. See [Keyboard](#keyboard) for the key layers and
[To check](#to-check) for what still needs verification.

## Official

Source · [M5Stack CardputerZero specifications and pin map](https://docs.m5stack.com/en/CardputerZero)

| | |
| --- | --- |
| Chip | RP3A0, four Cortex-A53 cores at 1 GHz, 512 MB of memory |
| Screen | 1.9 inch, 320x170, ST7789v3 |
| Keyboard | 46 keys, TCA8418 |
| Size | 84 x 54 x 23.1 mm |
| Battery | 1750 mAh, with a BQ27220 gauge |
| Ports | USB-A, two USB-C, microSD, Grove, audio jack, Ethernet through USB, 14-pin cap connector |
| Audio | ES8389 codec, MEMS microphone, speaker and 3.5 mm TRRS input/output jack |
| Wireless | 2.4 GHz Wi-Fi, Bluetooth 4.2 and BLE |
| Infrared | transmitter and receiver |
| Also inside | camera (not in the Lite), motion sensor (not in the Lite), clock |

For [keyboard and mouse mode](design.md#keyboard-and-mouse), the right USB-C port
supports USB device mode. M5Stack calls this switch position *Slave*.
It disconnects the internal hub, so Ethernet, the left USB-A and USB-C
ports and the expansion bus USB connection are unavailable. Host mode
reconnects the hub. See [M5Stack's USB 2.0 description](https://docs.m5stack.com/en/CardputerZero).

The [official first-use guide](https://docs.m5stack.com/en/compute/cardputerzero/usage)
says to charge through USB-C2. The Lite ships without a microSD card.
Prepare one with the [official flashing guide](https://docs.m5stack.com/en/compute/cardputerzero/image)
and insert it with power off. Slide the switch right to start. First boot
can take longer than usual. The Qubix image is [planned](plan.md#9-sd-card-image).

### Caps

Cap connector: SPI clock 11, data out 10, data in 9, select 7; serial out 14, in 15;
I2C data 2, clock 3 (GPIO numbers).

| Cap | What it does | Chips |
| --- | --- | --- |
| [LoRa-1262](https://docs.m5stack.com/en/cap/Cap_LoRa-1262) | LoRa at 868 to 923 MHz, and GPS | SX1262, ATGM336H-6N |
| [CC1101](https://docs.m5stack.com/en/cap/Cap_CC1101) | radio at 315, 433, 868 and 915 MHz, plus NFC at 13.56 MHz | CC1101, ST25R3916 |

The 14 pins of the cap connector, as printed in the official pin map:

| Pin | Signal | Pin | Signal |
| --- | --- | --- | --- |
| 1 | GPIO26 | 2 | 5 V in |
| 3 | GPIO23 | 4 | ground |
| 5 | GPIO22 | 6 | 5 V out |
| 7 | GPIO11, SPI clock | 8 | GPIO2, I2C data |
| 9 | GPIO10, SPI data out | 10 | GPIO3, I2C clock |
| 11 | GPIO9, SPI data in | 12 | GPIO14, serial out |
| 13 | GPIO7, SPI select 1 | 14 | GPIO15, serial in |

Pins 1 and 3 are either these GPIO lines or a port of the USB hub. The 5 V of the connector
and of the Grove port is off until software turns it on. The Grove port shares its two lines with
the serial port or with I2C, so a Grove GPS and the LoRa cap's GPS can't be used at once.

| Cap | How its chips are reached |
| --- | --- |
| LoRa-1262 | SX1262, up to +22 dBm. An antenna switch, which is on when P0 of an I2C expander, a PI4IOE5V6408, is high. The GPS sends on the serial port at 115200 baud, 8N1 |
| CC1101 | Pin 1 is POWER_EN. The CC1101 is on SPI select 1, its GDO0 on pin 14; the antenna's path is chosen with RF_SW0, pin 12, and RF_SW1, the CC1101's GDO2: 0 and 1 for 315 MHz, 1 and 0 for 433 MHz, 1 and 1 for 868 and 915 MHz. The ST25R3916's select is pin 5, its interrupt pin 3 |

**Turn the device off before you plug in or remove a cap. Never power the LoRa cap
without its antenna: it can break.**

The [CC1101 cap specifications](https://docs.m5stack.com/en/cap/Cap_CC1101)
list NFC-A, NFC-B, NFC-F and NFC-V for reading and writing tags.
The [ST25R3916](https://www.st.com/en/nfc/st25r3916.html) also supports
card emulation for NFC-A and NFC-F. In that mode a reader sees the device
as a card.

See [which tools need each cap](design.md#tools-in-the-first-version) and the
[CC1101 cap ideas](design.md#cc1101-cap-ideas).

## Keyboard

**Official.** The [keyboard guide](https://docs.m5stack.com/en/compute/cardputerzero/usage)
describes three ways to use Shift, Sym or Fn. Hold for as long as needed
(steady indicator), tap for one key (slow flash), or tap twice to lock
(fast flash). Tap the locked key once to release it.

Each key has up to three legends:

| Colour | Layer | Example on F, H and U |
| --- | --- | --- |
| black or white | the key itself | `f`, `h`, `u` |
| orange | with Fn | up, help, darker |
| blue | with Sym | nothing, `<`, `[` |

- **There are no separate arrow keys.** Fn with `F X Z C` is up, down, left, right.
- **Media symbols** (checked against a device photo). The orange symbols
  on `Q W E` are play/pause, previous and next.
  On `A S D` they are mute, quieter and louder. See the
  [emulator keyboard layout](../emulator/src/keyboard.rs) and the planned
  [Media remote](design.md#media-remote).
- **The Sym characters have codes of their own.** `!` arrives with the code that means `[` on a PC keyboard.
  [keyboard.zig](../kit/keyboard.zig) maps those codes to their printed symbols.
- **The two keys beside the screen do two things.** A dot means tap, a bar means hold: Esc and
  Home on the left, Tab and Lock on the right.
- **Shift and held keys** (official for Linux, see its
  [input event codes](https://www.kernel.org/doc/html/latest/input/event-codes.html)).
  Shift is code 42 on the left and 54 on the right. A key event's value is 1 for a press,
  0 for a release and 2 for a repeat while the key is held.
  [keyboard.zig](../kit/keyboard.zig) passes Shift and repeats on to apps. Checked on the
  device: Shift is 42, and the driver sends **no repeats** (value 2) at all, so a held key
  arrives as one press and one release.
- **Sym** (checked on the device). [keyboard.zig](../kit/keyboard.zig) takes code 383 for Sym,
  and also reports Sym for a code that only the Sym layer sends, such as that of `!`.
- **Tapped modifiers** (checked on the device). The driver latches Shift, Sym and Fn itself: a
  tapped one is sent as down at the tap and up right after the next key, so it is still down
  when that key arrives. A double tap locks it, sent as down until the next tap. Ctrl is
  not latched: a tap sends down and up at once, so Ctrl has to be held.

## Checked on a device

Checked on Dec 21, 2026, on one CardputerZero with the stock image, over ADB.

| Part | What the device has |
| --- | --- |
| System | Debian 13 (trixie), Linux 6.18 for the Raspberry Pi, arm64. 352 MB of memory for Linux and 351 MB of swap. A 29 GB root on `/dev/mmcblk0p2` |
| Display | `/dev/fb_lcd`, a link to `/dev/fb0` (`panel-mipi-dbid`): 320 x 170, 16 bits per pixel, 640 bytes per row. Its device file is 110,592 bytes, the frame rounded up to whole 4 KB pages. The group `video` may open it. The panel is on SPI and the driver doesn't wait for it, so fast motion can show a seam |
| Keyboard | `/dev/input/by-path/platform-3f804000.i2c-event` (`tca8418c`). The group `input` may open it. Writing input events into it, as root or in that group, reaches every program that reads it, as key presses do. `/dev/uinput` is for root only (checked Dec 22, 2026) |
| Key codes | Esc 1, Tab 15, Shift 42, Ctrl 29, Sym 383, Fn 389. The driver applies the Fn layer: Fn+F is 103 (up), Fn+L 104 and Fn+M 109 (Page Up and Down), Fn+Q, W and E 164, 165 and 163, Fn+A, S and D 113, 114 and 115 (mute, quieter, louder), Fn+U and I 224 and 225 (darker, brighter). Fn+Tab, Fn+Space and Fn+Esc arrive as 389 with 15, 57 and 1; Fn+Esc in the order Fn down, Esc down, Esc up, Fn up. Sym+1 is 383 with 26, the code of `[` |
| Held Esc and Tab | Held over an app, Esc goes Home and keeps the app paused, and Tab locks; the app never sees a held one. A tap reaches the app once (Esc goes back one level; Tab completes once in Terminal). Checked with written key events and with real presses, Dec 21, 2026 |
| Modifier flags | With real presses, the catalogue's Modifiers demo shows Sym and Fn for a held or a tapped Sym and for Fn with F, and Shift for Shift+A (Dec 21, 2026) |
| Disabled colour | On the real display, the selected tab of disabled tabs reads clearly, marked with corners (Dec 21, 2026) |
| Other input | the infrared receiver (`gpio_ir_recv`), HDMI and the headphone jack are input devices of their own |
| Backlight | `/sys/class/backlight/backlight`, from 0 to 100. The group `video` may write `brightness`, and `max_brightness` is 100 |
| Volume | As the user, with `XDG_RUNTIME_DIR` set: `wpctl get-volume @DEFAULT_AUDIO_SINK@` prints `Volume: 0.60` or `Volume: 0.60 [MUTED]`, and `wpctl set-volume @DEFAULT_AUDIO_SINK@ 60%` and `wpctl set-mute @DEFAULT_AUDIO_SINK@ 0` change it (Dec 21, 2026) |
| Battery | `/sys/class/power_supply/bq27220-0` |
| Cap power | `/sys/class/leds/ext_5v_out` and `grove_5v_out`, with one `brightness` each: 0 on a device without a cap. The group `gpio` may write them. That they switch the 5 V below is to check |
| User | the first user is in the groups `video`, `input`, `audio`, `spi`, `i2c`, `gpio`, `dialout` and `sudo`, so Qubix needs no root for the display, keys, sound, SPI or GPIO |
| Stock launcher | a systemd user service of that user, holding `/dev/fb0`. Stopping the service frees the display; starting it brings the launcher back. It is `APPLaunch.service` of the package `applaunch` (0.6.111), with `Restart=always`. An update of the package turns it on and starts it. Its tiles are the files in `/usr/share/APPLaunch/applications`, with pictures of 80 to 100 pixels (Dec 22, 2026) |
| Service manager | systemd 257. The first user has a user session from the start, also without a login (`linger`) |
| ADB and SSH | `adbd` runs as root and an SSH server runs |
| USB gadget | One USB device controller, `/sys/class/udc/3f980000.usb`, and ADB's gadget holds it: `g1` in `/sys/kernel/config/usb_gadget`, with the function `ffs.adb` in `configs/c.1`. A second gadget can't be bound (`EBUSY`), so other functions have to join this one. `usb_f_hid` is a module that isn't loaded, so there is no `/dev/hidg*` at first. A service, `cardputer-adb-hotplug`, watches the controller's `state` and starts ADB's daemon over 1 to 2 s after it becomes `configured`, which unbinds the gadget and ends every program started from an ADB shell |
| USB gadget bound again | After an unbind and a bind without a gap the computer didn't see the change: `state` stayed `not attached` for ten minutes, with `UDC` set, until the cable was plugged in again. After that the computer took ADB, a boot keyboard and a pointer in one gadget, and `/dev/hidg0` took a report. `soft_connect` beside `state` takes `disconnect` and `connect`, for root only; whether it does the same as the cable is to check |
| sudo | `sudo` asks the first user for a password, so `sudo -n` is refused. In a container with the same Debian, trixie with `sudo` 1.9.16p2, `sudo -S -v` with the password lets `sudo -n` of the same app work after it. Checked on the device, also that a wrong password is refused. `/etc/sudoers.d/010_global-tty` sets `timestamp_type=global`, so after the right password every program of the user can use `sudo` for a while |
| Official apps | Their desktop entries are in `/usr/share/APPLaunch/applications`: 15 on the stock image. They read the keyboard and draw to `/dev/fb0` by themselves, run without root and survive SIGSTOP, but keys typed meanwhile wait in their queue. The packages for the CC1101 and GPS caps bring a `sudo` rule for their own program, so these three run as root without a password |
| Chinese input | `librime1t64` 1.13.1 and `rime-data-luna-pinyin` come from Debian. The first start takes 0.5 s, a key 11 to 60 ms, and `qubix-pinyin` has 13 MB resident when it starts and 24 MB after 30 sentences |
| Programs | `python3`, `iw`, `nmcli`, `ssh`, `aplay`, `arecord`, `wpctl`, `rpicam-still`, `xdg-open`, `rsync` and `curl` are there. `ocaml`, `utop`, `rustc`, `cargo`, `go`, `yaegi`, `tailscale`, `whisper-cli`, `evtest` and `libcamera-still` are not |
| Sound | PipeWire runs for the user and owns the ES8389, card 1, while it is in use. ALSA's default card is card 0, HDMI, which has no input, and there is no PipeWire plugin for ALSA: so `arecord` and `aplay` fail without a device name. `parec` and `pacat` work: with a delay of 50 ms, samples come every 50 ms, the first after about 300 ms. The microphone starts with a click |
| Camera | An IMX219, mounted upside down: `--rotation 180` puts it right. `rpicam-vid --mode 1640:1232:10:P` at 640 x 480 shows the same view as a photo. Its first frame comes after 2 seconds, then 12.7 a second. One program at a time can use the sensor |
| 5 V outputs | `/sys/class/leds/ext_5v_out` and `grove_5v_out`: a `brightness` of 255 is on and 0 is off. EXT was on and Grove off, and both are off after a restart. Switching them is to check |
| Battery gauge | `/sys/class/power_supply/bq27220-0/uevent` has the charge, voltage, current, temperature, full and designed charge, and the cycles |
| ADB | `adbd.service`, and `cardputer-adb-hotplug.service`, which starts it again when the cable comes back |
| Radio switches | `nmcli radio wifi` says whether Wi-Fi is on, and `/sys/class/rfkill` lists Bluetooth and Wi-Fi. Turning them off is to check |
| Wi-Fi permissions | `nmcli general permissions`, as the user without a login session: scanning and turning Wi-Fi on or off are allowed. `network-control` and `settings.modify.system`, which joining and forgetting a network need, ask for an administrator (Dec 22, 2026) |
| Picture at the start | `fb_load.service`, a system service, shows the maker's logo through `/dev/dri/card1` and stays its DRM master, the one program that decides what the display shows. It ends when `/proc` has the stock launcher's program, by its full path. Until then `/dev/fb0` can be drawn on and read back, but the display keeps the logo. `/sys/kernel/debug/dri/1/state` tells who has it: `allocated by = fb_load` or `[fbcon]` (Dec 22, 2026) |
| Brightness at the start | 75 from the hardware. The stock launcher sets its saved one, or 100. `systemd-backlight` is masked, so nothing else keeps it (Dec 22, 2026) |
| Start | About 30 s until the user's services start, and ADB is back after 50 s (Dec 22, 2026) |
| Sleeping display | With the backlight at 0, the panel switched off through `/sys/class/graphics/fb0/blank` and the governor `powersave`, as a sleeping stock launcher can leave them, Qubix OS started with a dark screen. Now it switches the panel and the backlight on. Only root may write the governor here; newer packages of the stock launcher open it to the group `gpio` (Dec 22, 2026) |
| Wi-Fi and Bluetooth | Both use one antenna. The settings of Wi-Fi's firmware, `/usr/lib/firmware/brcm/brcmfmac43439-sdio.raspberrypi,0-compute-module.txt` of the package `firmware-brcm80211`, have `btc_mode=0`: Wi-Fi leaves Bluetooth no time. When an iPhone played music, the kernel logged about 200 `Unexpected continuation frame`, and the connection ended. Linux prefers a file of the same name in `/usr/lib/firmware/updates/brcm`, which isn't there, and reads it when it loads the driver, 13 s after the start, from the root file system. The maker's developers found the same and measured no broken frames with `btc_mode=1`, `btc_params1=0x7530` and `btc_params8=0x4e20`; that is to check here (Dec 22, 2026) |
| Infrared, SPI | `/dev/lirc0` and `/dev/lirc1`, for the group `video`, and `/dev/spidev0.1`. `/dev/spidev0.2`, for the NFC cap, isn't there without its overlay |
| Wi-Fi name | Any user can read the connected network's name with the SIOCGIWESSID call, without a scan |
| Wi-Fi scan | A normal user can't start a scan with `iw`; `iw ... scan dump` then lists only the connected network |
| Time zone | `/etc/localtime` can point to a fixed offset (`Etc/GMT±N`) while `/etc/timezone` names a city, so the two may disagree |

## Found in other CardputerZero software

Not official and not yet checked on a device: each fact comes from another project's
source or notes. Check it before relying on it.

| Part | What the other software uses |
| --- | --- |
| LoRa cap | SX1262 on `/dev/spidev0.1` (SPI0, chip select 1), mode 0, 1 to 2 MHz. Reset GPIO26, BUSY GPIO22, DIO1 GPIO23 on `/dev/gpiochip0`. TCXO at 3.0 V on DIO3, DIO2 as the RF switch. |
| LoRa cap power | EXT and Grove 5 V on, an I2C expander at 0x43 on `/dev/i2c-1`, and a line named `G5_HAT_5VOUT_EN`. Another source says GPIO5 is the panel's TE line, so the two disagree. |
| CC1101 cap | CC1101 on `/dev/spidev0.1`, mode 0, about 4 MHz, version register 0x14 or 0x04, GDO0 on GPIO15 (the official pin map lists 15 as serial in). 26 MHz crystal. |
| CC1101 cap NFC | ST25R3916 on `/dev/spidev0.2`, SPI mode 1, with chip select on GPIO22 through the overlay `spi0-spidev2-gpio22-overlay`, loaded with `dtoverlay`. While it is loaded, GPIO22 is taken, and the LoRa cap needs that pin for BUSY. |
| CC1101 cap power | With GPIO26, POWER_EN, low while the cap has 5 V, the display can freeze, as it shares the SPI bus. |
| Cap 5 V | `/sys/class/leds/ext_5v_out/brightness`. Pins 1 and 3 are GPIO lines when `ext_usb_gpio_fun` is 0. |
| Wi-Fi | A BCM43439, which is 2.4 GHz only. `nmcli` can scan as the normal user, and `iw ... scan` needs root while `scan dump` doesn't. |
| USB device mode | `dwc2` with `dtoverlay=dwc2`, a GL852G hub behind it. In Slave mode the hub and Ethernet drop; back in Host mode they return in about 2 s. |
| Infrared | Receiver on GPIO 13 (`dtoverlay=gpio-ir,gpio_pin=13`) and transmitter on GPIO 12 (`dtoverlay=gpio-ir-tx,gpio_pin=12`), each a LIRC device. |
| Audio | ES8389 codec at I2C 0x10 over I2S, AW8737A amplifier enabled on GPIO 24, headphone detection on GPIO 17. PipeWire runs for the user; `aplay` and `arecord` are used. The amplifier needs about 170 to 250 ms after a stream starts, and an open stream draws about 35 to 40 mA. |
| Camera | Sony IMX219, 8 MP, on CSI-2 with `dtoverlay=imx219` through libcamera; modes 640×480, 1640×1232, 1920×1080 and 3280×2464; mounted upside down. Not on the Lite. |
| Memory | About 352 MB usable, which limits speech-to-text and compiling on the device. |
| Keyboard | Fn is code 389 and Sym 383. The driver applies the Fn layer itself, except on R, T, Y, G, V, Space, Enter, Tab, Esc and the modifiers. Fn+Esc arrives as Fn down, Esc down, Esc up, Fn up. Fn+Q, W and E send 164, 165 and 163. |

## To check

- Try [first boot](design.md#first-boot-and-keyboard-guide) from a fresh
  image and an existing installation. Verify keyboard indicator timing,
  Pinyin selection, Wi-Fi and Ethernet, clock retention, incoming SSH
  status, restart and recovery after interruption. Check how an existing
  configuration can be detected without changing it.

- For [Camera](design.md#camera), compare the preview with the saved photo after zooming
  and panning. Check the missing-camera case on the Lite.
- Whether switching EXT and Grove power works from [Quick Controls](design.md#quick-access-to-settings) and
  what a cap does then. With the CC1101 cap, a low GPIO26 while its 5 V is on may stop the display.
- Do the [hardware tests](hardware-tests.md) for Infrared, GPS, Listener, NFC, Messages and
  Keyboard. Check that the display still changes after Listener or NFC has closed.
- Check the cap pin assignments against the Zero connector and Linux driver configuration,
  starting with the [facts found in other software](#found-in-other-cardputerzero-software).
- Check whether `tailscale ping` and `tailscale switch` need operator rights once
  Tailscale is installed; the stock image doesn't have it.
- Check that pausing an app with SIGSTOP and grabbing the keyboard (EVIOCGRAB) works for the
  [app switcher](design.md#app-switcher) and the lock screen, and that the saved frame comes
  back on the framebuffer.
- Check how long `whisper-cli` takes on the device and whether `rustc` and `cargo` fit in its
  memory, for Timed Notes and Rust. A Rust REPL doesn't fit: in an arm64 container, evcxr used
  about 526 MB at start and 600 MB soon after, and the device has 512 MB, so Rust has no REPL.
- Check the memory of Go's prompt, `yaegi -i` from the release downloads, on the device. On
  x86-64 it used about 69 MB after `import "fmt"`; the arm64 binary is 43 MB, static and
  stripped.
- Check that the USB keyboard and mouse can join ADB's gadget, that ADB comes back after both
  the start and the end of a session, and whether writes to `/dev/hidg0` block when the
  computer doesn't read.
- Check the [shortcuts](design.md#shortcuts) with each release order.
  The [decoder](../kit/keyboard.zig) ignores Fn itself (code 389).
  Check that Ctrl+Tab changes files without inserting a tab or locking.
  In Type, confirm that Fn+Esc sends one Escape, Esc returns to Devices,
  and Fn+Space opens Modes locally. Alt+Tab and Ctrl+Esc should reach
  the computer. Hold plain Esc and Tab to test Home and Lock.
- Test [keyboard and mouse](design.md#keyboard-and-mouse) over USB and
  Bluetooth LE. Check pairing, reconnection, typing and pointer movement, and that the adapter can advertise
  while another device is connected, such as a phone that plays music.
  Check movement while holding Space or Enter. Try both [drag methods](design.md#mouse-controls)
  when unplugging the cable or dropping the wireless link. Check that no
  key or mouse button stays down and the next click works. Verify that switching back to Host
  restores Ethernet and the USB ports.
- Verify all six [Media remote](design.md#media-remote) keys without Fn
  on both connections. Check the computer's player and volume and confirm
  that the CardputerZero's volume stays unchanged.
- Check a USB receiver with an RTL2832U on the USB-A port, with the switch on Host: whether the port
  gives it enough power (such receivers take about 300 mA), whether the user is in the group
  `plugdev` that Debian's udev rule for `rtl-sdr` gives it to, whether the kernel's driver
  `dvb_usb_rtl28xxu` holds it, and how much of the processor `rtl_adsb` needs. For [Radio](design.md#radio): whether 1.44 million
  samples a second arrive without loss, and what `rtl_tcp` and `qubix-radio` need.
- Check how long [Satellites](design.md#satellites) searches 24 hours, estimated at 3 to 4 seconds.
- Check [NFC](design.md#nfc) on Linux with physical tags. Use a second
  reader to verify both a written tag and a temporary emulated card.
  Record which phones and apps can read each message type.
- Check [infrared learning and sending](design.md#infrared-remote) with a real remote,
  including held buttons that send repeat codes.
- Check microphone levels, headphone detection and the Bluetooth audio receiver route.
  Test unplugging headphones while streaming and changing back to local playback.
- Measure [voice recorder](design.md#voice-recorder) transcription time, peak memory use
  and timestamp accuracy on short and long clips. Check playback after cancelling transcription.
- Check [Audio Scope](design.md#audio-scope) with silence, 440 Hz and 446 Hz tones and
  a clipped input. Check that switching views while frozen keeps the same samples.
- Measure [push-to-talk](design.md#lora-text-and-voice) delay, intelligibility and packet
  loss on two devices. Check the permitted radio settings and airtime for the intended region.
- The Wi-Fi signal in `/proc/net/wireless`, and the battery's files in
  `/sys/class/power_supply/bq27220-0`.
- The time zone: which one the stock image sets in `/etc/localtime`, and whether its zone
  files list the changes up to 2037 or end early with a rule. [time.zig](../kit/time.zig)
  reads both.
- The delay of `pacat` through [audio.zig](../kit/audio.zig), which the kit puts at 60 ms,
  and the level of the microphone with speech: a quiet room gives about -57 dBFS.
- SPI through [spi.zig](../kit/spi.zig): that `/dev/spidev0.1` exists with a cap on, and
  that the user may open it without root.
- Building OCaml apps for the device. It probably needs a Linux container.
- Linking Rust apps with Zig's linker drops `--fix-cortex-a53-843419`, which works
  around a bug in this family of chips. Put it back before we ship, and check
  whether C++ and Zig programs need it too.
- The emulator on Linux and Windows. On macOS its window and its link to an app work.
- The colours and the text on the real display, next to the emulator.

---

[README](../README.md#documentation) · [Installing](install.md) · [Building](building.md) · [Making apps](make-apps.md) · [Design](design.md) · [Plan](plan.md) · [How it works](how-it-works.md) · **Device**

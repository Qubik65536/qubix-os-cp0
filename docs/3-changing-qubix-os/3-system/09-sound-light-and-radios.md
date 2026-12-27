# Sound, Light, Radios and Power

This page says how Qubix OS changes the volume, the brightness, the radios and the 5 V outputs.
Source: [device_controls.zig](../../../kit/device_controls.zig), [switches.zig](../../../kit/switches.zig) and
[caps.zig](../../../kit/caps.zig).

## What It Does Now

### Orange Keys for Sound and Light

| Orange Key | Fn With | What It Does |
| --- | --- | --- |
| Mute | A | Turn the sound off, and on again. |
| Quieter, Louder | S, D | Change the volume in steps of 10%. Louder also turns a muted sound on. |
| Darker, Brighter | U, I | Change the brightness in steps of 10%, never below 10%. |

![A notice over the bottom of Home says Volume 60%, with a bar.](../../pictures/volume.png)

They work everywhere: on Home, on the Lock Screen, over every app and in Terminal. A notice shows the new level for 1.5 seconds.
A held key repeats about 10 times a second, unless Key Repeat is off in [Settings](../4-apps/01-settings.md). Mute doesn't repeat.

**One Exception:** While [Keyboard](../4-apps/05-keyboard.md) is in front, Fn+A, S and D go to it, for the computer that it controls. The
brightness keys still change the device. No installed app can ask for this.

### Volume and Brightness

[Quick Controls](03-quick-controls.md) and Settings change the same two values. Both show what the device really has, not what
`settings.conf` says. Your app hears of a change through `pub fn levelChanged(self: *App, level: kit.Level) void`.

### Radios and Power

| Switch | How It Is Switched | How Its State Is Read |
| --- | --- | --- |
| Wi-Fi | It runs `nmcli radio wifi on` or `off`. | It is read from `/sys/class/rfkill`. |
| Bluetooth | It runs `rfkill unblock bluetooth` and then `bluetoothctl power on`, or `rfkill block bluetooth`. | It is read from `/sys/class/rfkill`. |
| EXT Power, Grove Power | It writes a number into `/sys/class/leds/ext_5v_out/brightness` or `grove_5v_out/brightness`. | It is read from the same file. |

Reading starts no program, so it is quick. A program that doesn't end within 8 seconds is stopped, and the screen says
`Wi-Fi couldn't be switched.` or `Bluetooth couldn't be switched.` Linux keeps the radios as they are over a restart. The 5 V outputs are off
after one.

### Power for a Cap

A [cap](../../glossary.md) has no power until a program turns on the 5 V of its connector. `kit.caps` does that for GPS, Messages, Listener and
NFC, while the app runs.

## Decisions

| Choice | Why |
| --- | --- |
| The orange keys are the system's, and no app gets them. | They work the same everywhere. |
| Keyboard gets the volume keys. | There they are for the computer that it controls. |
| The screen never waits for `wpctl`, the program that sets the volume. | It takes a moment, and a held key would stop the picture. |
| Only what changed is written. | A volume of 34% stays 34% while you change the brightness. In the same way Home, Settings and Music write only the values that they changed into `settings.conf`, and take over the others. While the file can't be read, none of them writes it. |
| A change that fails leaves the last value that is known, on the screen and in `settings.conf`. | A row that says On while the output is off would be wrong. |
| In the emulator the values are only stored. | It must not change your computer. |
| A helper keeps the power of a cap. | It puts the old values back, also after the app crashed. |

## How It Works

### The Levels

- **Brightness** is a number in the backlight's folder in `/sys`.
- **Volume** goes through `wpctl` of PipeWire, the sound service. The kit starts it and looks 20 times a second whether it has ended. When
  changes come faster than that, only the last one is still sent.
- **`settings.conf`** gets only what the user changes. A level that was read from the device isn't written.
- **At the start**, and each time an app leaves the front, the system reads both. PipeWire may start after Qubix OS, so a volume that
  can't be read is asked for again every 2 seconds, for half a minute.
- **The orange keys** are handled by the system, also while an app is in front. The app gets the event `level` instead, and its kit draws the
  notice, so apps in every language show it. On Linux an app reads the keyboard itself, so its kit drops these keys.
- **Keyboard** has `takes_volume` in [apps.zig](../../../system/apps.zig). The system then opens it with `QUBIX_VOLUME_KEYS=app`.

**Waking the Display:** To sleep, the stock launcher turns the backlight off. Newer versions also switch the panel off and keep the
processor at its lowest speed. Stopped at that moment, it leaves the device like that. So Qubix OS wakes the display when it starts: it
switches the panel on, gives a backlight at 0 the brightness of `settings.conf`, and sets the processor's `powersave` back to `ondemand` where
it may.

### Stand-ins

| Variable | What It Gives |
| --- | --- |
| `QUBIX_WPCTL` | It names a program in place of `wpctl`, which gets the same arguments. |
| `QUBIX_BACKLIGHT` | It names a folder in place of the backlight, with `brightness` and `max_brightness`. |

Both also work in the emulator, and the tests use them.

### The Power of a Cap

An app lists what its cap needs: the 5 V, pins that must be high, and for NFC an overlay, a piece of the device tree that makes an SPI
device.

```zig
var power: kit.caps.Power = .{};
power.on(io, need); // waits until the cap's chips have started
defer power.off(); // also after a crash: a helper does it
if (power.problem()) |why| ...
```

- A [helper](08-password-prompt.md#a-step-that-needs-root) holds the values while the app runs, and puts back what it found. It runs as the user, who may
  write these values, and as root only when an overlay is missing. It switches nothing else.
- Two apps can need the same 5 V. Each holds a lock, and the last one to end puts the old value back.
- The old value is in a file beside the lock. So it survives a helper that was killed, and the next app that uses the cap puts it back at its
  end.
- GPIO26 turns on the chips of some caps. When it goes low while the cap still has 5 V, [the display can
  freeze](../5-hardware.md). So it and the switch that puts it on the connector stay as they are while the 5 V stay on, such as for another app or because
  they were on before. Whoever turns the 5 V off puts them back.
- On the LoRa cap GPIO26 is the reset of the radio. The driver sets it, and Linux leaves it as an output when the driver ends. So the helper only
  remembers how it was (`Item.reset_pin`), and puts that back once the 5 V are off, also when the radio didn't open.
- In the emulator and on other systems it does nothing.

### One App at a Time

Linux lets several programs open the same SPI device. A second one would set up the chip again while the first one uses it, or reset it in the
middle of a transmission. So `kit.spi` locks the device when it opens it, and an app opens it before it turns on the power or changes a pin. A second app gets
`error.InUse`, changes nothing and says `Another app uses the cap. Quit it in the App Switcher, then open this one again.` The system frees the lock when a
program ends, also after a crash.

The two radio caps have the same SPI device, so Messages and Listener wait for each other. NFC has one of its own, and GPS uses the serial port. So GPS and
LoRa work at the same time on the cap that has both.

### The Self-Check

Six apps take `--check`: `qubix-gps`, `qubix-messages`, `qubix-listener`, `qubix-nfc`, `qubix-infrared` and `qubix-keyboard`. It prints one line for each
thing it finds, such as the device file, the power, the chip's ID and the first data, and ends. It never transmits. The
[Hardware Tests](../6-hardware-tests.md) use it. `qubix-aircraft` and `qubix-radio` have one for their USB receiver.

### The USB Port of Keyboard

[gadget.zig](../../../apps/keyboard/src/gadget.zig) makes the device a USB keyboard and mouse, for [Keyboard](../4-apps/05-keyboard.md). A **gadget** is
what Linux calls the device that a computer sees. There is only one controller for it, and ADB has it.

1. The step makes its two functions in ADB's gadget, unbinds the gadget from the controller, links them and binds it again. The way back does the
   same without them.
2. The gadget stays unbound for half a second, because a computer may miss one that goes and comes back at once.
3. When a computer had it before and hasn't taken it back after ten seconds, the step unplugs it once more through the
   controller's `soft_connect`. After that it only writes to the log.
4. The device's own service starts ADB's daemon over soon after a computer has taken the gadget, which unbinds it for a moment. The step
   leaves that alone for three seconds before it binds the gadget itself.

When Linux hasn't loaded its driver for gadgets yet, the step starts `modprobe` before it changes anything. It gives up after ten seconds, or when Keyboard has gone meanwhile.

It works from what is there, not from what was done. So it also ends a change that failed half way, and the next helper puts right what a killed
one left.

## Tested

- **The orange keys** were tested headless, not yet on the device. The key codes and the commands of `wpctl` are [checked there](../5-hardware.md#checked-on-a-device).
- **The radios and 5 V outputs** were tested headless with stand-ins. Turning them off is still to try on the device, in
  [test 9](../6-hardware-tests.md#9-settings).
- **Power for a cap** and the lock of its device were tested with simulated files only, also on Linux in a container. A real LoRa cap got its power, answered, and
  had no power afterwards (Dec 26, 2026). Its reset pin [stayed driven](../5-hardware.md#checked-on-a-device), and the repair is still to try with a real one. Two apps that want one cap, and every failure, are still to try with a real one.
- **The USB port of Keyboard** was tested with a stand-in for the kernel's files that fails at every step in turn, and with the real helper as root on plain
  files in a Linux container, ended by its pipe, by a signal and by a kill. In a first try on the device the computer took the
  gadget only after the cable was plugged in again. Steps 2 to 4 are from after that and still to try.

**Next:** [Chinese Input](10-chinese-input.md) · **Back:** [Changing Qubix OS](../README.md)

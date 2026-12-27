# Infrared

Infrared is a remote control: it learns the commands of other remotes and sends them again.
[How to Use It](../../docs/1-using-qubix-os/6-apps/10-infrared.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/10-infrared.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It loads the remotes, opens the devices and runs `--check`. |
| [screen.zig](src/screen.zig) | It has the buttons, learning, naming and the menu. |
| [remotes.zig](src/remotes.zig) | It has the remotes and their file. Its first lines describe the format. |
| [timings.zig](src/timings.zig) | It puts received times together into frames. |
| [nec.zig](src/nec.zig) | It reads and writes NEC codes. |
| [command.zig](src/command.zig) | It decides what is sent for a press, and while a button is held. |
| [lirc.zig](src/lirc.zig) | It uses the receiver and transmitter of Linux. |
| [port.zig](src/port.zig) | It chooses these devices or a simulation. |
| [packet.zig](src/packet.zig), [relay.zig](src/relay.zig) | They send and hear short packets for a [game for two](../../docs/3-changing-qubix-os/4-apps/24-tank-battle-for-two.md), with `--relay`. |
| [remote.ir](src/remote.ir) | It is a sample remote to learn from. |

## How It Works

Infrared remotes blink a light. They switch a **carrier**, a fast blinking of about 38,000 times a second, on and off. The lengths of these pulses and of the
spaces between them are the command.

```text
learn: /dev/lirc0 -> pulses and spaces in µs -> frame -> NEC code or raw times -> infrared.conf
send:  infrared.conf -> pulses and spaces -> /dev/lirc1 -> light
```

### The LIRC Devices

**LIRC** is the part of Linux for infrared. The app looks at `/dev/lirc0` to `/dev/lirc3` and asks each one what it can do. The first that receives in the mode
`mode2` is the receiver, and the first that sends pulses is the transmitter. In `mode2` each sample has 32 bits: the kind in the highest byte, such as pulse or
space, and the length in microseconds in the others. The devices need their drivers, which the app names when they are missing:

```sh
sudo dtoverlay gpio-ir gpio_pin=13      # The receiver.
sudo dtoverlay gpio-ir-tx gpio_pin=12   # The transmitter.
```

### Learning

The app reads the receiver every 20 ms. A frame goes from its first pulse to a space of 20 ms or more, and one with fewer than three times is noise. Then it tries to read
the frame as NEC. If that fails, it keeps the raw times. The receiver removes the carrier, so a raw command gets 38 kHz.

### NEC Codes

**NEC** is the protocol of many remotes. A frame has a pulse of 9 ms, a space of 4.5 ms, and 32 bits, the lowest first. Each bit is a pulse of 560 µs and a
space of 560 µs for 0 or 1,690 µs for 1. A received time may differ by a quarter and 100 µs more.

| Form | What It Has |
| --- | --- |
| `nec` | An Address and a Command of 8 Bits, Each Followed by Its Inverse |
| `necx` | An Address of 16 Bits, and a Command with Its Inverse |
| `nec32` | Any Other 32 Bits |

While a button is held, NEC sends a short **repeat code** every 108 ms. The app does the same while Enter is held. A raw command is sent again as a whole,
with 40 ms between. Learning ignores repeat codes, as they do not say which button it was.

## Files and Settings

`~/.config/qubix/infrared.conf` is a text file, which you may edit:

```text
remote TV
button Mute
button Power nec 10 01
button Fan nec32 A1B2C3D4
button Play raw 38000 +2400 -600 +1200
```

The app starts with made-up remotes. A button that has one of their codes is an example, also in the file, and is sent only after a question.

A button without a command is empty, and `button -` is an empty place. Every change is saved at once: a new file is written and takes the place of the old one.

You may edit the file while the app runs. The app compares it with what it read or wrote last:

- **When it comes to the front,** and before L, R and M, it reads a changed file again. It then says so, and shows the new buttons before you change one.
- **When you save** and the file was changed in the meantime, the app leaves it alone. Your change goes with all your remotes into `infrared-2.conf` beside it, or the next free number up to 99, and the app reads
  the other file. The screen says so until you press a key.
- **A file with a mistake,** one that can't be read and one over 1 MiB are never written. The app reads the file again once it is right.

| Variable | What It Does |
| --- | --- |
| `QUBIX_IR_SIM` | It names a text file to learn from, in the format of `ir-ctl` or `mode2`. Of one over 1 MiB the app plays the beginning, and says so. With `--relay` it names a folder that stands in for the light between copies on one computer. Each copy has a file there with a lock, and those of copies that have ended aren't heard. |
| `QUBIX_IR_SENT` | It names a file that gets what is sent. |
| `QUBIX_HARDWARE` | `real` lets the app use the LIRC devices in the emulator, and `none` forbids it on the device. Without it only the device uses them. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Remotes, Pages and Buttons | 6 Remotes, 4 Pages Each, 6 Buttons a Page | A page has room for six. |
| Names | 11 Bytes for a Button, 12 for a Remote | That is what fits on the screen. |
| A Raw Command | 7 to 511 Times, Together up to 500 ms | Fewer are noise, and Linux sends no frame that is longer than 500 ms. |
| Holding a Button | 30 s | A release that got lost must not send for ever. |

## When Something Fails

- Without a receiver or transmitter the line under the buttons says so, and Enter or L shows the command for the driver. `No Permission for /dev/lirc0` means that the
  user is not in the group `video`.
- If `infrared.conf` has a mistake, the screen says `Check line 3 of infrared.conf.` At a start it then shows the examples, and it never writes over the file.
- Behind other apps Infrared is paused, and a held button ends when the app leaves the front.

## Run and Test

```sh
./qubix test infrared       # The tests, and a run without a screen that learns, saves and sends.
QUBIX_IR_SIM=../apps/infrared/src/remote.ir ./qubix run infrared    # The emulator. The path counts from emulator/.
qubix-infrared --check      # On the device: it listens for 5 s and sends nothing.
```

The tests use the simulation in place of the devices. `lirc.zig` has not been used with real ones yet.

# GPS

![GPS records a walk, with the trail on the left, and speed, altitude and course on the right.](../../pictures/gps.png)

GPS shows where you are and how fast you move. It can record your way, such as a walk, for a map program.

> [!WARNING]
> Turn the device off before you plug in or remove a cap. Never power the LoRa cap without its antenna: it can break.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Start recording, or stop and save. |
| **Z C** | Turn the page: motion, position or trip. |
| **Esc** | Stop and save a recording. Otherwise, leave GPS. |

## How To

### See Where You Are

1. Turn the device off. Plug in the LoRa cap with its antenna, or connect a GPS unit to the Grove port. Use only one of them.
2. Turn the device on and open GPS. It turns the power of the receiver on by itself.
3. Go outside, or to a window. Wait until `Fix` stands at the top: the position is known now.
4. Press **C** for the position.

`Sat 8/12` means that 12 satellites are in view and 8 of them are used.

### Record a Way

1. Press **Enter**. `Rec` appears and the time counts.
2. Go. You can use other apps meanwhile: hold Esc to go Home.
3. Press **Enter** again. The track is saved.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Waiting for a Fix` | The receiver works, but doesn't know the position yet. Go outside. |
| `The GPS says nothing.` or `No data. Is it on?` | Turn the device off, and see whether the cap or the unit sits firmly. |
| `The receiver has no power.` | Turn EXT Power on for a cap, or Grove Power for a unit, in [Settings](../5-settings.md#all-settings), Power. |
| `There is no GPS.` | The port of the receiver can't be used. If the screen names `enable_uart=1`, add that line to `/boot/firmware/config.txt` and restart. |
| `There are no points to save.` | There was no fix while you recorded. |

`/usr/lib/qubix/qubix-gps --check` in Terminal listens for five seconds and says what it finds, without your position.

## Good to Know

- **Files:** Each track is a GPX file in `~/tracks`. Many map programs open GPX.
- **Your last position** stays in `~/.local/state/qubix/last-fix`, for [Satellites](12-satellites.md) and
  [Aircraft](13-aircraft.md). Only your user can read it.
- **Hardware:** GPS needs a [cap](../../glossary.md#on-the-device), the LoRa cap, or a GPS unit in the Grove port. They share one connection.

## Not Yet

It hasn't been tried with a real receiver. The [hardware test](../../3-changing-qubix-os/6-hardware-tests.md#2-gps) says how to try it.

**Next:** [Satellites](12-satellites.md) · **Back:** [The Apps](README.md)

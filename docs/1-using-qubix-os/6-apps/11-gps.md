# GPS

![GPS records a walk, with the trail on the left, and speed, altitude and course on the right.](../../pictures/gps.png)

GPS shows where you are and how fast you move. It can record your way, such as a walk, for a map program.

> [!WARNING]
> Turn the device off before you plug in or remove a cap. Never power the LoRa Cap without its antenna: it can break.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Start recording, or stop and save. After a failed save, or without a receiver, try again. |
| **D** | Discard a track that couldn't be saved. GPS asks first. |
| **Z C** | Turn the page: motion, position, trip or receiver. |
| **Esc** | Stop and save a recording. Otherwise, leave GPS. |

## How To

### See Where You Are

1. Turn the device off. Put on the LoRa Cap (`Cap-LoRa-1262`) with its antenna, or connect a GPS unit to the Grove port. Use only one of them.
2. Turn the device on and open GPS. It turns the power of the receiver on by itself.
3. Go outside, or to a window. Wait until `3D Fix` or `Fix` stands at the top: the position is known now. With `2D Fix` it is known too, but
   the altitude can be far off.
4. Press **C** for the position.

`Sat 8/12` means that 12 satellites are in view and 8 of them are used.

### See How Good the Fix Is

Press **Z** on the first page for the receiver. PDOP, HDOP and VDOP say how well the satellites are spread over the sky, and lower is better. HDOP is
for the position, VDOP for the altitude, and PDOP for both. Below 2 is good, and above 5 is poor. Wait, or go where you see more of the sky.

`Damaged` counts the lines of the receiver that couldn't be read. When it keeps rising, the cap or the cable doesn't sit firmly.

### Record a Way

1. Press **Enter**. `Rec` appears and the time counts.
2. Go. You can use other apps meanwhile: hold Esc to go Home.
3. Press **Enter** again. The track is saved.

### Share a Track

A track shows where you were and when, so only your user can read the file. Look at where it starts and ends before you give
it away: that is often your home.

- **On a USB drive or another computer:** Copy the file from `tracks` in [Files](01-files.md), or fetch it over SSH as your user.
- **With other users of the device:** Type `chmod 644 ~/tracks/` and the name of the file in Terminal.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Waiting for a Fix` | The receiver works, but doesn't know the position yet. Go outside. |
| The speed and the position are gone after they were there. | No new position came for five seconds. The way has a gap there, and goes on with the next position. |
| The trip has a gap although you never lost the position. | The clock of the receiver was put right. The track has the right times, and the jump doesn't count as moving time. |
| `There is no GPS.` or `No data. Is it on?` | Nothing comes from a receiver. Turn the device off, and see whether the cap or the unit is there and sits firmly. |
| `The GPS can't be read.` | A GPS unit has to send at 115200 baud. Use only the cap or only the unit. |
| `The port isn't free.` | Run `sudo raspi-config` in Terminal. In Interface Options, Serial Port, say no to the login shell and yes to the hardware. Then restart. |
| `The GPS is in use.` | Quit the other app in the App Switcher, such as the official GPS app. Then press **Enter** in GPS. |
| `The receiver has no power.` | Turn EXT Power on for a cap, or Grove Power for a unit, in [Settings](../5-settings.md#all-settings), Power. Then press **Enter** in GPS. |
| `The port of the GPS can't be used.` | The line below says why. If it names `enable_uart=1`, add that line to `/boot/firmware/config.txt` and restart. |
| `QUBIX_GPS names`, and that it isn't there or can't be read | You have set `QUBIX_GPS` to a file or port. Correct its path, or press **Enter** once it is there. |
| `Only the first 1 MiB is played.` | The file that you chose with `QUBIX_GPS` is longer than GPS can play. |
| `There are no points to save.` | There was no fix while you recorded. |
| `Not saved.` and a reason | The track is still there, and `Unsaved` stands at the top. Make room or repair the folder `~/tracks`, and press **Enter**. |
| `A track waits.` and a reason | A track of an earlier run still can't be saved. Remove the reason and open GPS again. |
| `This track can't be kept.` | There is no room for it anywhere. Choose **Keep**, make room, and press **Enter**. |

`/usr/lib/qubix/qubix-gps --check` in Terminal listens for five seconds and says what it finds, without your position. Quit GPS
first, as only one program can read the receiver.

## Good to Know

- **Files:** Each track is a GPX file in `~/tracks`. Many map programs open GPX. Delete tracks in Files.
- **Closing GPS** while it records saves the track. After a crash or a power cut, the next start saves the track up to its last
  five minutes. You can also leave GPS with an unsaved track: the next start tries again.
- **Your last position** stays in `~/.local/state/qubix/last-fix`, for [Satellites](12-satellites.md) and
  [Aircraft](13-aircraft.md). Only your user can read it.
- **Hardware:** GPS needs a [cap](../../glossary.md#on-the-device), the LoRa Cap (`Cap-LoRa-1262`), or a GPS unit in the Grove port. They share one connection.

## Not Yet

The GPS of the LoRa Cap answers, but was only tried indoors, where it finds no place. Nobody has recorded a real walk yet. The [hardware test](../../3-changing-qubix-os/6-hardware-tests.md#2-gps) says how to try it.

**Next:** [Satellites](12-satellites.md) · **Back:** [The Apps](README.md)

# GPS

![GPS recording a walk: the trail on the left, motion readings on the right](../../pictures/gps.png)

Shows your position, speed and satellites, and records a track. Enter starts and stops the
recording, and Z and C turn the pages: motion, position and trip. It goes on recording while you use other
apps. Esc stops and saves a recording first; press it again to leave.

- **Files:** each track is a GPX file in `~/tracks`, which map programs read. GPS also keeps your
  last position in `~/.local/state/qubix/last-fix`, for [Satellites](satellites.md) and
  [Aircraft](aircraft.md). Only your user can read it.
- **Needs** the LoRa cap, which has the receiver, or a GPS unit in the Grove port. They share one serial port, so
  use only one of them. GPS turns their power on by itself.
- `Waiting for a fix` means that the receiver works but doesn't know its position yet. Go to a window or outside.
  `The GPS says nothing.` means that nothing arrives from a receiver, and `No GPS.` that the port can't be used.
- `/usr/lib/qubix/qubix-gps --check` in Terminal says what it finds, without your position.
- **It hasn't been tried with a real receiver.** The [hardware test](../../develop/hardware-tests.md#2-gps) says how to try it.

> [!WARNING]
> Turn the device off before you plug in or remove a cap. Never power the LoRa cap without its
> antenna: it can break.

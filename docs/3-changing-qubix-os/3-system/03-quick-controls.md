# Quick Controls

Quick Controls is a panel on Home for the six settings that change most often. `D` on Home and in All Apps opens it.
Source: [quick.zig](../../../system/quick.zig).

![The panel shows six controls, with Brightness selected at 70%.](../../pictures/quick.png)

## What It Does Now

### Quick Access to Settings

| Key | What It Does |
| --- | --- |
| F, X | Move to the control above or below. |
| Z | Turn it off, or lower it by a step. |
| C | Turn it on, or raise it by a step. |
| Esc | Go back to where `D` was pressed. |

The first order is Wi-Fi, Bluetooth, Airplane Mode, Mute, Brightness and Volume. Two more controls are spare: **EXT Power** and
**Grove Power**, the 5 V outputs for a cap and for the Grove port. A change is saved and acts on the device at once, as in
[Settings](../4-apps/01-settings.md). The [orange keys](09-sound-light-and-radios.md#orange-keys-for-sound-and-light) change sound and light
without the panel.

### Customising Quick Controls

![Settings lists the eight controls, with Airplane picked for a swap.](../../pictures/settings-order.png)

**Quick Controls** in Settings lists all eight, with a line between the six of the panel and the two spares.

1. Press the number of a row, or move to it with F and X and press Enter. It says **Picked**.
2. Press the number of a second row, or Enter on it. The two change places.

For example, `3` and then `7` puts EXT Power into the panel, and Airplane Mode to the spares. Esc before the second row cancels.
Changing places leaves every value as it is.

### When a Change Fails

A message over the bottom of Home says it, and the row goes back to what the device really has.

| Message | What Happened |
| --- | --- |
| `Wi-Fi couldn't be switched.` | The radio kept its old state. It is the same for Bluetooth, and Airplane Mode names the radio that didn't follow. |
| `Volume couldn't be changed.` | The sound service refused, or didn't answer. It is the same for Mute, Brightness, EXT Power and Grove Power. |
| `The change isn't saved.` | The change works until Qubix OS starts again. `settings.conf` couldn't be read or written, for example on a full disk. |

## Decisions

| Choice | Why |
| --- | --- |
| A row shows what the device has, not what was asked. | A switch that says off while the radio sends would be wrong at the worst moment. |
| The message is short and goes by itself. | The panel stays usable, and trying again is one key. |

## How It Works

[system.zig](../../../system/system.zig) remembers what a key asked for, and compares it with what the device has once the change has ended. A value that can't be read
after that counts as unchanged. Settings on the disk count as saved only after they were written.

**Its Limits:** Without a folder for the backlight, or without `wpctl`, a level is only stored and nothing says so. A computer that runs Qubix OS in the emulator looks the same.

## Tested

The panel was tested headless. The controls themselves, such as Wi-Fi, volume and 5 V, were tried on the device or not as
[Sound, Light, Radios and Power](09-sound-light-and-radios.md#tested) says.

**Next:** [App Switcher](04-app-switcher.md) · **Back:** [Changing Qubix OS](../README.md)

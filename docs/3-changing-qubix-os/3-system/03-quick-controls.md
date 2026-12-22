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

## Tested

The panel was tested headless. The controls themselves, such as Wi-Fi, volume and 5 V, were tried on the device or not as
[Sound, Light, Radios and Power](09-sound-light-and-radios.md#tested) says.

**Next:** [App Switcher](04-app-switcher.md) · **Back:** [Changing Qubix OS](../README.md)

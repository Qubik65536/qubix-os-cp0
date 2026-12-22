# Quick Controls

A panel on Home for the six settings that change most often. `D` on Home and in All apps opens it.
Source: [quick.zig](../../../system/quick.zig).

![Six controls with brightness selected at 70%](../../pictures/quick.png)

## What It Does Now

### Quick Access to Settings

| Key | What It Does |
| --- | --- |
| F, X | The control above or below. |
| Z | Turns it off, or lowers it by a step. |
| C | Turns it on, or raises it by a step. |
| Esc | Back to where `D` was pressed. |

The first order is Wi-Fi, Bluetooth, airplane mode, mute, brightness and volume. Two more controls are spare: **EXT power** and
**Grove power**, the 5 V outputs for a cap and for the Grove port. A change is saved and acts on the device at once, as in
[Settings](../4-apps/01-settings.md). The [orange keys](09-sound-light-and-radios.md#orange-keys-for-sound-and-light) change sound and light
without the panel.

### Customising Quick Controls

![The eight controls in Settings, with Airplane picked for a swap](../../pictures/settings-order.png)

**Quick Controls** in Settings lists all eight, with a line between the six of the panel and the two spares.

1. Press the number of a row, or move to it with F and X and press Enter. It says **Picked**.
2. Press the number of a second row, or Enter on it. The two change places.

For example, `3` and then `7` puts EXT power into the panel, and airplane mode to the spares. Esc before the second row cancels.
Changing places leaves every value as it is.

## Tested

Headless. The controls themselves, such as Wi-Fi, volume and 5 V, were tried on the device or not as
[Sound, light, radios and power](09-sound-light-and-radios.md#tested) says.

**Next:** [App Switcher](04-app-switcher.md) · **Back:** [Changing Qubix OS](../README.md)

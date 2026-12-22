# Quick Controls

A panel on Home for the six settings that change most often. `D` on Home and in All apps opens it.
Source: [quick.zig](../../../system/quick.zig).

![Six controls with brightness selected at 70%](../../pictures/quick.png)

## What it does now

### Quick access to settings

| Key | What it does |
| --- | --- |
| F, X | the control above or below |
| Z | turns it off, or lowers it by a step |
| C | turns it on, or raises it by a step |
| Esc | back to where `D` was pressed |

The first order is Wi-Fi, Bluetooth, airplane mode, mute, brightness and volume. Two more controls are spare: **EXT power** and
**Grove power**, the 5 V outputs for a cap and for the Grove port. A change is saved and acts on the device at once, as in
[Settings](../apps/settings.md). The [orange keys](sound-light-radios.md#orange-keys-for-sound-and-light) change sound and light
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
[Sound, light, radios and power](sound-light-radios.md#tested) says.

Next: [the app switcher](app-switcher.md). Back to [Develop Qubix OS](../README.md).

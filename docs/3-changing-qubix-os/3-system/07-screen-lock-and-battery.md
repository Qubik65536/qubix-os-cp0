# Screen, Lock and Battery

When the screen goes dark, how it locks, and what Qubix OS says about a low battery.
Source: [lock.zig](../../../system/lock.zig), [cube.zig](../../../system/cube.zig),
[device_controls.zig](../../../kit/device_controls.zig) and [app.zig](../../../kit/app.zig).

## What It Does Now

### The Screen Timeout

After the screen timeout of [Settings](../4-apps/01-settings.md) without a key, the backlight goes off, over every screen and every app,
official ones too. The first key only turns it on again. **Never** keeps it lit. Camera keeps the screen on while it is in front, and
so does your app with `keep-screen-on = yes` in `app.conf`.

### Lock Screen

| Default Theme | Orange Theme |
| --- | --- |
| ![Time and date, four lines about the device, and a cube beside them](../../pictures/lock.png) | ![The lock screen in the orange theme, while a layer of the cube turns](../../pictures/lock-orange.png) |

Hold Tab for 3 seconds to lock. Tab and then Enter unlock.

| On It | What It Says |
| --- | --- |
| Time and Date | Such as `Dec 18, 2026`. Dates look like this everywhere. |
| **Bat** | The charge of the battery. |
| **Net** | The name of the Wi-Fi network, cut with `~` when it is long. `wi-fi` without a name that is text, and `off`. |
| **Cap** | `none`, `lora + gps` or `radio + nfc` |
| **Up** | The time since the start. |

The cube scrambles and solves itself, in the colours of the theme. After the screen timeout the screen shows only its background, the
cube stops, and the system asks for no more frames.

### Low Battery

![Home with an orange 10% at the top right, and a notice: Battery at 10%. Connect the charger](../../pictures/battery-low.png)

At 10%, and again at 5%, a notice shows for four seconds over whatever is in front. From 10% down the number at the top is in the
highlight colour. On the charger there is neither. An official app can't show the notice, but the number is there when you are Home
again.

## Decisions

| Choice | Why |
| --- | --- |
| The first key only turns the screen on. | You can't see what it would do. |
| The app in front goes on while the screen is dark. | Music, a recording or a long command must not stop because nobody types. |
| The timeout doesn't lock. | Locking stays on held Tab. The timeout saves power. |
| Camera keeps the screen on. | Its picture is looked at without keys. |
| Only the backlight goes off, not the panel. | It uses the most, and it comes back at once. |
| Two keys unlock. | A pocket can't press them by accident. There is no password: the lock stops presses, not people. |
| Opposite sides of the cube have the same colour. | You never see both, so three colours of the theme are enough. |
| The battery notice comes at 10% and takes no key. | There is time to finish and to find the charger, and it never gets in the way of typing. |
| The number stays in the highlight colour. | It tells also those who missed the notice. |
| No Sound | The device may be in a meeting or beside a bed. |
| Qubix OS doesn't turn the device off by itself. | The gauge can be wrong, and work would be lost while there was charge left. Linux keeps its files whole through a loss of power. |

## How It Works

**The timeout.** The system notes when a key was last used, also while an app is in front, and looks once a second whether the time in
`settings.conf` has passed. Then it writes 0 to the backlight and takes the keyboard for itself, so that the first key reaches no app.
It gives the keyboard back when that key comes up. While an app with `keep-screen-on` is in front, the time starts over. When Qubix OS
ends it leaves the backlight on. When `./qubix stop` ends the test copy, the script does that.

**The network name** comes from Linux. A sample scan goes first (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under `QUBIX_LINUX_ROOT`):
it gives the network that it marks as associated.

## Tested

- **The timeout:** on the device on Home, in Files, in Camera and in an official app. When Qubix OS is stopped while it is dark, the
  stock launcher comes back lit. In the emulator only the lock screen goes dark, as there is no backlight.
- **The dark lock screen:** headless, with a clock that the test moves.
- **Low battery:** headless. To try on the device with a battery that runs down.

**Next:** [Password Prompt](08-password-prompt.md) · **Back:** [Changing Qubix OS](../README.md)

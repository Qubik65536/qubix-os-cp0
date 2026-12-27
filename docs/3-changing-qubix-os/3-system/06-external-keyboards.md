# External Keyboards

A keyboard over USB or Bluetooth types in every app, beside the built-in one, also in official apps.
Source: [external_keyboards.zig](../../../system/external_keyboards.zig).

## What It Does Now

A keyboard works as soon as it is plugged in or connected. Up to eight work at once. **Settings, Keys** has a switch for it.
[Typing](../../1-using-qubix-os/4-typing.md#a-keyboard-over-usb-or-bluetooth) lists its keys. The layout is US.

## Decisions

| Choice | Why |
| --- | --- |
| It works as soon as it is there, and Settings has a switch. | Someone who plugs in a keyboard expects it to type. The switch is for those who use it with a desktop on an HDMI screen. |
| Its keys become those of the built-in keyboard. | Apps need to know one keyboard only. Holding Esc, the lock and the App Switcher work in official apps too. |
| The logo key is Fn. | No app uses it, and it sits where Fn does. All of Fn's keys work with it. |
| Letters stay letters. F, X, Z and C move, and the arrows do too. | A screen's hints stay true, whichever keyboard you use. |
| The number pad always types digits. | The arrows are beside it, so Num Lock would only be one more thing to get wrong. |
| Qubix OS takes the keyboard for itself while the switch is on. | Otherwise each key would also reach the console behind Qubix OS, where a login may wait. |
| The US layout comes first. | It is the layout of the built-in keyboard. Others need a table each and a choice in Settings. |

## How It Works

Each app reads the built-in keyboard by itself, from an event file of Linux, and official apps know no other keyboard. So the system
translates:

1. A task beside the screen reads the keyboards over USB and Bluetooth. It takes each for itself (`EVIOCGRAB`).
2. It turns each key into the code that the built-in keyboard sends for it. That keyboard has a code for each symbol, so Shift+1
   becomes the code of `!`, with Shift lifted while it goes down.
3. It writes the code into the built-in keyboard's event file. Linux passes it on to whoever reads that file.

- Repeats are left out, since the kit makes them.
- The task sleeps until a key comes, a device is added in `/dev/input` or the settings file changes.
- A device counts as a keyboard when it is on the USB or Bluetooth bus and has every letter, Enter and Space. Media keys that are a
  device of their own belong to the keyboard of the same maker and product.
- When a keyboard goes away, its keys that are down are let go.
- If the system has no thread free for the task at its start, it tries again every 5 seconds while no app is in front.
- In the emulator the task doesn't run.

## Tested

- **Headless:** The tests run without a display.
- **On the Device:** A keyboard that Linux simulates was tried on Dec 22, 2026. It covered every symbol in Terminal, Caps Lock and its light, the logo
  key, a key held while the keyboard goes away, the switch in Settings, and an official app.
- **Not Tried Yet:** A real keyboard over USB or Bluetooth is still to try. [Test 13](../6-hardware-tests.md#13-external-keyboards) has the steps.

**Next:** [Screen, Lock and Battery](07-screen-lock-and-battery.md) · **Back:** [Changing Qubix OS](../README.md)

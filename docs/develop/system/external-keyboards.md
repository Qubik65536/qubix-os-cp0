# External keyboards

**Built.** A keyboard that is plugged in over USB or connected over Bluetooth types in every app, official ones
included, beside the built-in one. The [user guide](../../use/typing.md#a-keyboard-over-usb-or-bluetooth) has its keys.

| Decision (Dec 22, 2026) | Why |
| --- | --- |
| It works as soon as it is there, and Settings, Keys has a switch | Someone who plugs in a keyboard expects it to type. The switch is for those who use it with a desktop on an HDMI screen |
| Its keys become those of the built-in keyboard | Apps need to know one keyboard only. Holding Esc, the lock and the switcher work in official apps too |
| The logo key is Fn | It is the key that no app uses, and it sits where Fn does. All of Fn's keys work with it |
| Letters stay letters: F, X, Z and C move, as on the device, and the arrows do too | A screen's hints stay true, whichever keyboard you use |
| The number pad always types digits | The arrows are beside it, so Num Lock would only be one more thing to get wrong |
| Qubix takes the keyboard for itself while it is on | Otherwise each key would also reach the console behind Qubix, where a login may wait |
| The US layout first | It is the layout of the built-in keyboard. Others need a table each and a choice in Settings |

Tested headless, and on the device (Dec 22, 2026) with a keyboard that Linux simulates: every symbol in Terminal,
Caps Lock and its light, the logo key, a key held while the keyboard goes away, the switch in Settings, and an official app.
**Not tried yet:** a real keyboard over USB or Bluetooth. The [hardware tests](../hardware-tests.md#13-external-keyboards) have steps.

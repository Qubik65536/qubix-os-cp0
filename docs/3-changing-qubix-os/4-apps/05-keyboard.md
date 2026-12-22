# Keyboard

Keyboard makes the device the keyboard, mouse and media remote of another computer. [Source](../../../apps/keyboard) · [How to Use It](../../1-using-qubix-os/6-apps/09-keyboard.md)

| Devices | Type |
| --- | --- |
| ![The list has the USB cable, Bluetooth LE and a saved laptop.](../../pictures/keyboard.png) | ![Type is open for the laptop over Bluetooth LE, and shows Fn+Space and Fn+Esc.](../../pictures/keyboard-type.png) |

**On This Page:** [What It Does Now](#what-it-does-now) · [Decisions](#decisions) · [How It Works](#how-it-works) · [How Bluetooth LE Works](#how-bluetooth-le-works) · [Tested](#tested)

| Way | How It Stands |
| --- | --- |
| Bluetooth LE | It works with a Mac, also with Music at the same time. An iPhone doesn't show the keyboard in its list of devices; the cause is being looked for. |
| USB | It is built, but failed in a first try on the device. |

## What It Does Now

- One computer at a time gets the keys. End the session before you choose another one.
- The computer sees a keyboard, a mouse and media keys in one. Over Bluetooth LE it also sees the battery level. It needs no driver.
- A key that was down when the screen or the mode changed sends nothing. A fresh press always goes out.
- **S** changes the system of a computer: Linux, Windows or Mac. That changes only the name of the system key.
- When USB can't work, the list says why, such as `Password needed`, `No USB device port` or `USB port in use`.
- For Bluetooth it says one of these:

| Notice | What It Means |
| --- | --- |
| `Bluetooth is off` | Bluetooth is off. Turn it on, as the app doesn't do that. |
| `Bluetooth is blocked` | Airplane Mode or a switch blocks the radio. |
| `No Bluetooth here`, `No Bluetooth LE here` | There is no adapter, or it can't be a keyboard. |
| `No Bluetooth service` | BlueZ, the Bluetooth service of Linux, isn't running. |
| `Bluetooth isn't allowed` | This user may not use BlueZ. On Debian every user may. |
| `Pair it again` | This device no longer has the pairing. |
| `No computer connected` | Three minutes have passed. |

## Decisions

### Keys and Safety

| Choice | Why |
| --- | --- |
| All keys and mouse buttons are released when a session ends, the mode changes, or the app leaves the front. | No key may stay down on the computer. |
| After a lost connection nothing is sent that was waiting. | It must not go to another computer, or arrive later. |
| Keys that the keyboard repeats are not sent again. | The computer repeats a held key by itself. |
| Shift goes to the computer with every key. Shift+1 arrives as Shift+1, which is `!` on a US keyboard. | The computer decides what a key means. |

### USB

![Keyboard waits for a data cable, and warns that the hub and Ethernet turn off.](../../pictures/keyboard-usb.png)

| Choice | Why |
| --- | --- |
| The screen says that the USB hub and Ethernet turn off, before you set the side switch to Slave. | They are gone until you set it back to Host. |
| The keyboard and the mouse join the USB connection of ADB and leave ADB as it was. | The device has room for only one, and ADB has it. USB drops for a moment at the start and at the end. |
| Only setting this up runs as root. The [password prompt](../3-system/08-password-prompt.md) asks when `sudo` wants a password. | Everything else stays the user's. |
| A session starts once the computer has kept the connection for three seconds. | ADB starts again shortly after a computer takes it. |

All of it is taken away when the session or the app ends, also after a crash.

### Bluetooth LE

| Pair | A Computer Asks |
| --- | --- |
| ![The screen says to add a Bluetooth device on the computer or the phone, with the name Qubix.](../../pictures/keyboard-pairing.png) | ![Keyboard asks whether Laptop may use this as its keyboard. Laptop must show 482 913 too. No is selected.](../../pictures/keyboard-question.png) |

This was built on Dec 22, 2026. It needs no root and no password.

| Choice | Why |
| --- | --- |
| A new computer needs **Allow** here. **No** is selected first, and the question takes no key for the first 0.6 seconds. | A key that was meant for the screen before must not let a stranger in. |
| The question shows a code when the computer can show one. | Two equal codes mean that nobody is in between. |
| A refused computer is forgotten in BlueZ, and can't ask again in this wait. | It leaves no trace, and it can't ask until you give in. |
| A computer that has paired before, such as for Music, is asked about too. If you choose No, it keeps its pairing. | It was let in to play sound, not to be typed on. |
| For pairing, this device's name has `Keyboard` after it. Music keeps the name alone. | A phone may list both. After pairing it may read the name from BlueZ, which has only one for both, and changing that would rename Music too. |
| Music goes on beside Keyboard, from the same phone or another. Esc in Keyboard doesn't disconnect a device that sends sound. | Typing on a laptop with music from a phone is an ordinary evening. BlueZ can only end both connections of a phone at once. |
| The pairing screen says that Music and Keyboard pair separately. | A phone sends music over Bluetooth Classic and takes keys over Bluetooth LE, and it may keep a pairing for each. An iPhone asked twice, and nothing said why. |
| A saved computer that comes while you pair another is turned away without a question. | It has a line of its own in the list. |
| Only the chosen computer can read the keys or get them. The service exists only during a wait or a session. | Nothing can listen, and nothing is typed on the wrong computer. |
| Nothing of the service can be read or changed without encryption. | The standard asks for it, and the keys may be a password. |
| Reconnecting is quiet: the device is in no list, gives no name, and nobody can pair. | Only the saved computer has to find it. |
| Leaving the front ends a wait: `Stopped when you left`. A session stays, with every key released. | Nobody would see who asks. A look at another app shouldn't cost the connection. |
| Keyboard goes on running behind other apps. | A paused program can't release a key. |
| Ending a session sends the releases first, then disconnects a computer that came for the keyboard. One that was connected before stays. | No key stays down, and music from that computer goes on. |
| **D** forgets a computer after a question. | Without it a computer whose own pairing is gone could never pair again. The question says that Music needs a new pairing too, as BlueZ keeps one for both. |
| The app never turns Bluetooth on or off, and doesn't change whether others can see the device outside of a wait. | The radio is the user's. |

### Session Modes

![The list of modes has Slides selected.](../../pictures/keyboard-modes.png)

**Fn+Space** opens the list in every mode, over USB and Bluetooth LE.

| Choice | Why |
| --- | --- |
| Fn+Tab and Fn+Space stay on the device. Alt+Tab and Ctrl+Esc go to the computer. | The first two change the app and the mode here. The computer needs the others. |
| In Type, Fn+Esc sends Esc, and Esc alone leaves. Esc and Tab act when you release them. | Holding them goes Home or locks, and must not send a tap. |

### Mouse Controls

![Mouse shows the guide and the drag strip while C is held.](../../pictures/keyboard-mouse.png)

| Choice | Why |
| --- | --- |
| There are two ways to drag. Hold Space or Enter while you move, or press D at the start and at the end. | D needs only one hand. |
| After a lost connection the drag is over. | The next click must work. |

The pointer gets faster the longer you hold a key. Only the key that started a drag ends it, and the screen shows which one.

### Media Remote

![Media is shown after E, D and Q, with Play/Pause highlighted.](../../pictures/keyboard-media.png)

| Choice | Why |
| --- | --- |
| The keys are Q W E and A S D, without Fn, in the same places as the orange symbols on the keys. | You can read them on the keyboard. |
| The last command is marked, not the state of the player. | Only the computer knows whether it plays, and how loud. |

Only the volume keys repeat while you hold them.

### Slides

![The countdown of a ten-minute talk has two minutes left.](../../pictures/keyboard-slides.png)

**V** changes between three views. They show only the keys, the elapsed time, or a countdown of 1 to 180 minutes. After the end it says `Time up` and counts on.

| Choice | Why |
| --- | --- |
| The timer runs only here. Neither the timer nor V sends a key. | The presentation goes on until you change the slide. |
| Elapsed time and countdown are one timer, and changing the view keeps it. | After 8 of 10 minutes one shows `08:00` and the other `02:00`. |

### Macros

![The Text tab has Welcome selected.](../../pictures/keyboard-macros.png)

| Choice | Why |
| --- | --- |
| Choosing a macro sends nothing. Enter sends it once. | You see what it is before the computer gets it. |
| Esc, the list of modes, the end of the session, or a lost connection stops a text. It never goes on later. | The rest could land in another place. |
| A text is typed as on a US keyboard, 40 characters a second. A character without a key there, such as 你, is skipped. | A keyboard can only send keys. |

#### Editing Macros

| Text | Shortcut |
| --- | --- |
| ![The form shows the macro Break, while Back at 4 is being typed in Text.](../../pictures/keyboard-form.png) | ![The form shows the macro Cut, with Ctrl and Shift on and Ctrl+Shift+K below.](../../pictures/keyboard-shortcut.png) |

A new macro and an old one have the same form. Nothing that you type there reaches the computer. `1` to `4` turn Ctrl, Shift, Alt and the system key on and off, and `5` goes through keys such as F5, Tab and
Esc. A shortcut is the exact keys, on every computer: a saved Ctrl+S sends Ctrl+S on a Mac too.

## How It Works

| File | What It Does |
| --- | --- |
| [keyboard.zig](../../../apps/keyboard/src/keyboard.zig) | It has the list of computers, the waiting, and the questions. |
| [session.zig](../../../apps/keyboard/src/session.zig) | It decides what the computer gets for each key, in the five modes. |
| [mouse.zig](../../../apps/keyboard/src/mouse.zig), [slides.zig](../../../apps/keyboard/src/slides.zig), [macros.zig](../../../apps/keyboard/src/macros.zig), [editor.zig](../../../apps/keyboard/src/editor.zig) | They have the pointer, the timer, the macros and their form. |
| [output.zig](../../../apps/keyboard/src/output.zig) | It knows what the computer holds down, so that everything can be released. |
| [hid.zig](../../../apps/keyboard/src/hid.zig), [profile.zig](../../../apps/keyboard/src/profile.zig) | They have the reports, which are the bytes that a computer gets from a keyboard, and know which key types a character. |
| [transport.zig](../../../apps/keyboard/src/transport.zig) | It is the way to the computer: USB, Bluetooth LE, or a simulated computer. |
| [gadget.zig](../../../apps/keyboard/src/gadget.zig) | It handles USB. A small helper runs as root, joins ADB's **gadget**, which is what the computer sees on the cable, and goes back at the end. |
| [computers.zig](../../../apps/keyboard/src/computers.zig) | It has the saved computers. |

### How Bluetooth LE Works

[bluetooth.zig](../../../apps/keyboard/src/bluetooth.zig) makes the device a keyboard with BlueZ, as the user, over **D-Bus**, the way in which programs on Linux call each other. **GATT** is how Bluetooth LE offers values that another device
can read or subscribe to, in groups called services. A keyboard is the HID service, `0x1812`.

| Step | What Happens on D-Bus |
| --- | --- |
| Enter on Bluetooth LE | The app asks who owns `org.bluez`, and reads everything that BlueZ knows. |
| Only for a New Computer | The app keeps Pairable and its time limit in `~/.local/state/qubix/keyboard/bluetooth`, registers an agent at `/qubix/keyboard_agent`, which BlueZ asks about pairing, and sets Pairable for 180 seconds. |
| The Service | The app calls `RegisterApplication`. BlueZ asks for the objects under `/qubix/keyboard`, with the HID service, the battery if there is one, and the device information if BlueZ has none. |
| Being Found | The app calls `RegisterAdvertisement`. For a new computer the device is discoverable and has the name with `Keyboard` after it, cut to the 29 bytes that fit. For a saved one it is not discoverable and gives no name. |
| Music at the Same Time | The agent lets a device that had paired before use the services for sound. At the end a device with a `MediaTransport1` stays connected. |
| A Computer Reads or Subscribes | BlueZ passes each call on with the computer's path. Only the chosen one gets an answer; one that nobody has decided about yet waits up to 24 seconds for the user. |
| A Computer Subscribes to a Report | BlueZ calls `AcquireNotify`. The app makes a pair of sockets and gives BlueZ one end. Each kind of report has its own. |
| The Session | It starts once the computer wants the keyboard, the mouse and the media keys, or 1.5 seconds after it wants the keyboard. The advertisement and the agent go, and Pairable is put back. |
| The End | The app sends the releases, waits up to 0.3 seconds until BlueZ has read them, and then takes everything back. |

**One socket for one computer.** BlueZ can also send a value to every computer that has subscribed. The app refuses that way, with the error after which BlueZ doesn't try it. So
another computer that is connected can't hear the keys.

**No key stays down.** Each socket starts with an empty report, so nothing stays from an earlier session. If the app crashes, BlueZ takes the service away. What the
computer then does with a key that was down is still to check with real ones.

**What real BlueZ showed.** It changes Pairable by itself when an agent comes and goes, and answers `Busy` to the app's own change meanwhile, so the app tries again after 0.1
seconds. A connection ends the advertisement: when a computer comes that isn't the right one, the app registers it again. When a saved computer encrypts just as BlueZ takes the
connection, BlueZ can drop it after four seconds; the computer then comes again, and the wait goes on.

**After a crash** BlueZ ends pairing itself after the 180 seconds. The next start finds the state file and puts both values back.

## Tested

- **On the device, on Dec 22, 2026,** Keyboard ran over Bluetooth LE, and Keyboard and Music ran at the same time, both with a Mac. An iPhone paired once and was typed on, but
  it doesn't show the keyboard in its list of devices. It may count the device as known since it paired for Music: the
  [hardware tests](../6-hardware-tests.md#an-iphone-that-doesnt-list-the-keyboard) check this.
- **USB on the device:** In a first try, started by hand as root, a computer took the keyboard and the mouse, but only after the cable was plugged in again, and the way back failed. Both
  were changed since then and are still to try.
- It was tested **headless**, without a screen, with a simulated computer that records every report. This covers each mode over USB and over Bluetooth LE.
- **With the real BlueZ 5.82** in a virtual machine with Debian's kernel 6.12, simulated radios and a scripted laptop and phone, these were tested once by hand: pairing with a code and without, a refusal,
  reconnecting, two computers at once, forgetting, a crash of the app, and a BlueZ that was killed in a session. That test isn't part of the repository.
- Other computers and phones **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

In the emulator an invented laptop asks after a second.

**Next:** [GPS](06-gps.md) · **Back:** [The Design of the Apps](README.md)

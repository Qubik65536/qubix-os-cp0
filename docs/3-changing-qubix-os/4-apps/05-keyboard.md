# Keyboard

Keyboard makes the device the keyboard, mouse and media remote of another computer. [Source](../../../apps/keyboard) · [How to Use It](../../1-using-qubix-os/6-apps/09-keyboard.md)

| Devices | Type |
| --- | --- |
| ![The list has the USB cable, Bluetooth LE and a saved laptop.](../../pictures/keyboard.png) | ![Type is open for the laptop over Bluetooth LE, and shows Fn+Space and Fn+Esc.](../../pictures/keyboard-type.png) |

**On This Page:** [What It Does Now](#what-it-does-now) · [Decisions](#decisions) · [How It Works](#how-it-works) · [How Bluetooth LE Works](#how-bluetooth-le-works) · [Tested](#tested)

| Way | How It Stands |
| --- | --- |
| Bluetooth LE | It works with a Mac, also with Music at the same time. An iPhone that has paired for Music doesn't list the keyboard. It does after both have forgotten each other, if Keyboard is paired first. Music after that is still to try. |
| USB | It is built, but failed in a first try on the device. |

## What It Does Now

- One computer at a time gets the keys. End the session before you choose another one.
- The computer sees a keyboard, a mouse and media keys in one. Over Bluetooth LE it also sees the battery level. When the battery stops answering, the computer keeps the last level, as Bluetooth has no word for an unknown one. It needs no driver.
- A key that was down when the screen or the mode changed sends nothing. A fresh press always goes out.
- **S** changes the system of a computer: Linux, Windows or Mac. That changes only the name of the system key.
- When USB can't work, the list says why, such as `Password Needed`, `No USB Device Port` or `The USB port is in use.`
- For Bluetooth it says one of these:

| Notice | What It Means |
| --- | --- |
| `Bluetooth is off.` | Bluetooth is off. Turn it on, as the app doesn't do that. |
| `Bluetooth is blocked.` | Airplane Mode or a switch blocks the radio. |
| `No Bluetooth Here`, `No Bluetooth LE Here` | There is no adapter, or it can't be a keyboard. |
| `No Bluetooth Service` | BlueZ, the Bluetooth service of Linux, isn't running. |
| `Bluetooth isn't allowed.` | This user may not use BlueZ. On Debian every user may. |
| `Pair it again.` | This device no longer has the pairing. |
| `No computer connected.` | Three minutes have passed. |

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
| The pairing screen says that the name may show without `Keyboard`, and that there are 3 minutes. | A Mac and an iPhone that had met this device before listed it by its name alone. The owner looked for it after the wait, when nothing shows it. |
| Music goes on beside Keyboard, from the same phone or another. Esc in Keyboard doesn't disconnect a device that sends sound. | Typing on a laptop with music from a phone is an ordinary evening. BlueZ can only end both connections of a phone at once. |
| The pairing screen says that Music and Keyboard pair separately. | A phone sends music over Bluetooth Classic and takes keys over Bluetooth LE, and it may keep a pairing for each. An iPhone asked twice, and nothing said why. |
| A phone that looks at the keyboard over Bluetooth Classic gets no question. The screen says that it is `connected for Music only`, and what to do. | An iPhone that had paired for Music did this. Keyboard asked, the owner said yes, and no key could arrive, because keys only go over Bluetooth LE. |
| A saved computer that comes while you pair another is turned away without a question. | It has a line of its own in the list. |
| Only the chosen computer can read the keys or get them. The service exists only during a wait or a session. | Nothing can listen, and nothing is typed on the wrong computer. |
| The keys, the report map and the lights can't be read or changed without encryption. | The standard asks for it, and the keys may be a password. |
| Reconnecting is quiet: the device is in no list, gives no name, and nobody can pair. | Only the saved computer has to find it. |
| Leaving the front ends a wait, and the list says `It stopped when you left.` A session stays, with every key released. | Nobody would see who asks. A look at another app shouldn't cost the connection. |
| Keyboard goes on running behind other apps. | A paused program can't release a key. |
| Ending a session sends the releases first, then disconnects a computer that came for the keyboard. One that was connected before stays. | No key stays down, and music from that computer goes on. |
| **D** forgets a computer after a question. | Without it a computer whose own pairing is gone could never pair again. The question says that Music needs a new pairing too, as BlueZ keeps one for both. |
| The app never turns Bluetooth on or off, and doesn't change whether others can see the device outside of a wait. | The radio is the user's. |

### Session Modes

![The list of modes has Slides selected.](../../pictures/keyboard-modes.png)

**Fn+Space** opens the list in every mode, over USB and Bluetooth LE.

| Choice | Why |
| --- | --- |
| Fn+Tab and Fn+Space stay on the device. Alt+Tab, Alt+F4 and Ctrl+Esc go to the computer. | The first two change the app and the mode here. The computer needs the others. |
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

**V** changes between three views. They show only the keys, the elapsed time, or a countdown of 1 to 180 minutes. After the end it says `Time Up`, then `Overtime`, and counts on.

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
| What will be skipped is named while you write the text, and in the list before Enter. Afterwards only the characters that were sent count: `Typed 7 of 9, without 你好.` | The count used to have the skipped ones in it, so the text looked complete. |
| Such a text can still be saved. | It may come from an older file, and the rest of it is of use. |
| Macros and computers that can't be read are left alone, and the screen says so. The samples show only when there is no file. | A save would replace what the user has with what the app knows. |
| The guide says never to save a password. | The file is plain text, and a macro lands wherever the cursor is. |

#### Editing Macros

| Text | Shortcut |
| --- | --- |
| ![The form shows the macro Break, while Back at 4 is being typed in Text.](../../pictures/keyboard-form.png) | ![The form shows the macro Cut, with Ctrl and Shift on and Ctrl+Shift+K below.](../../pictures/keyboard-shortcut.png) |

A new macro and an old one have the same form. Nothing that you type there reaches the computer. `1` to `4` turn Ctrl, Shift, Alt and the system key on and off, and `5` goes through keys such as F5, Tab and
Esc. A shortcut is the exact keys, on every computer: a saved Ctrl+S sends Ctrl+S on a Mac too.

## How It Works

[The README of the program](../../../apps/keyboard/README.md) explains the source files, the reports, USB, the saved files and the limits.

### How Bluetooth LE Works

[Its Section in the README](../../../apps/keyboard/README.md#bluetooth-le) has the steps between the app, BlueZ and the computer.

## Tested

- **On the device, on Dec 22, 2026,** Keyboard ran over Bluetooth LE, and Keyboard and Music ran at the same time, both with a Mac. An iPhone paired once and was typed on, but
  it didn't list the keyboard after it had paired for Music. It was connected over Bluetooth Classic only, and had keys for Bluetooth LE from that pairing. After both had
  forgotten each other it paired with Keyboard first, connected over Bluetooth LE, and was sent keys. Music after that is a step in the
  [hardware tests](../6-hardware-tests.md#an-iphone-that-doesnt-list-the-keyboard).
- **USB on the device:** In a first try, started by hand as root, a computer took the keyboard and the mouse, but only after the cable was plugged in again, and the way back failed. Both
  were changed since then and are still to try.
- It was tested **headless**, without a screen, with a simulated computer that records every report. This covers each mode over USB and over Bluetooth LE.
- **With the real BlueZ 5.82** in a virtual machine with Debian's kernel 6.12, simulated radios and a scripted laptop and phone, these were tested once by hand: pairing with a code and without, a refusal,
  reconnecting, two computers at once, forgetting, a crash of the app, and a BlueZ that was killed in a session. That test isn't part of the repository.
  When a saved computer encrypts just as BlueZ takes the connection, BlueZ can drop it after four seconds. The computer then comes again, and the wait goes on.
- What a computer does with a key that was down when the app crashed is **still to check**. BlueZ takes the service away then.
- Other computers and phones **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

In the emulator an invented laptop asks after a second. The USB port and Bluetooth are only used there with `QUBIX_HARDWARE=real`.

**Next:** [GPS](06-gps.md) · **Back:** [The Design of the Apps](README.md)

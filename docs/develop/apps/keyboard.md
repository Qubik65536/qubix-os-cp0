# Keyboard

## Design

| Devices | Slides |
| --- | --- |
| ![USB cable, Bluetooth LE and a saved laptop](../../pictures/keyboard.png) | ![Countdown with two minutes left of a ten-minute talk](../../pictures/keyboard-slides.png) |

**Built: USB and [Bluetooth LE](#bluetooth-le), on the kit's layout.** Neither has worked on the device
yet: USB failed in a first try, and Bluetooth LE hasn't been tried there. Devices lists the USB cable,
Bluetooth LE pairing and the saved computers, which reconnect from the list; S sets a computer's system,
which changes only the label of the system key, and D forgets a computer. USB shows the warning about the hub and
Ethernet while it waits for the cable. All five modes, the Modes list, macros
and the macro form work against a simulated computer that records every report. The tests
run each mode over USB and over Bluetooth LE, and check that every report reaches the
computer of the session. The macro form uses the kit's text field, so Ctrl+Space spells
Pinyin in Name and Text, and no key typed in the form reaches the computer. The USB gadget,
the kernel's side of a USB device, is written but no session has worked on the device yet. In a
first try, started by hand as root, a computer took the keyboard and the mouse, but only after
the cable was plugged in again, and the way back failed. Both are changed since then and still
to try. It is set up when a
USB session starts and taken away when the session ends, or when the app does, also after a
crash. Only that step runs as root, through `sudo`, and when `sudo` wants a password the
[password prompt](../system/password.md#the-password-prompt) asks for it over the USB screen. A
session starts once the computer has kept the gadget for three seconds, as ADB starts over
shortly after a computer takes it. The device has room for
one gadget, and ADB has it: the keyboard and the mouse join ADB's gadget and leave it as it was,
so USB drops for a moment at the start and at the end, and the screen says so. When USB can't
work, the list says why, such as `Password needed`, `No USB device port` or
`USB port in use`. Macros are saved in
`~/.config/qubix/keyboard-macros.txt`. In Type, Shift goes to the computer with every key,
such as Shift+Enter, Shift+Tab or Ctrl+Shift+K, and a key typed with Shift in the Shortcut
field turns Shift on. Tested headless.

Small details:

- The screens are built from the kit's elements: Devices is a list, Macros has segmented
  tabs and a compact list, and the key diagrams of Mouse, Media and the Shortcut field
  are key boxes. The media symbols are drawn by the app.
- A macro's text is typed as a US keyboard would. A character such as 你 has no key there,
  so it is skipped; the progress and the final "Typed 9 characters" count characters,
  not bytes.
- A name or a text is cut between whole characters when it is too long.
- A key with Fn is never typed into a field of the form.
- The form's title names the active field's input language, such as `macros / text EN`.
- Shift with a key of the device goes as Shift with that key: Shift+1 sends Shift+1, which
  a US layout types as `!`. The status line shows a capital or a symbol alone, such as
  `Sent A`, and other keys with their Shift, such as `Sent Shift+Enter`.
- In the Shortcut field, `1` to `5` do the same with Shift or without.
- A key that the keyboard repeats while held never acts again here: the computer repeats a
  held key by itself. A repeat of a key pressed before the screen opened sends nothing.
- A key held through a change of screen or mode sends nothing, not even its release. A fresh
  press always goes out, even when the release of the last one never came.

Use the CardputerZero as another computer's keyboard and mouse.
Choose a USB cable or Bluetooth Low Energy (LE) from one list.
Only one destination receives input at a time.

| Sketch · Choose a destination | Sketch · Connect by USB |
| --- | --- |
| ![USB cable and Bluetooth LE in one list](../../pictures/sketch-keyboard-devices.png) | ![USB setup with a warning about the hub and Ethernet](../../pictures/sketch-keyboard-usb.png) |

| Connect by USB | Type |
| --- | --- |
| ![Waiting for a data cable, with the warning that the hub and Ethernet turn off](../../pictures/keyboard-usb.png) | ![Type on the laptop over Bluetooth LE, with Fn+Space and Fn+Esc](../../pictures/keyboard-type.png) |

- **USB** uses a data cable in the right USB-C port. Show the
  [effect on the USB hub and Ethernet](../hardware.md#official) before asking
  the user to set the switch to Slave, and that USB, with ADB, reconnects. Unplugging the cable leaves the
  switch in place. Set it back to Host to restore the hub.
- [**Bluetooth LE**](#bluetooth-le) lets you pair a computer or reconnect to a saved one.
  Leave the switch in Host mode to keep the hub available.

End the session before changing destinations. Release held keys and mouse
buttons on exit. On connection loss, clear the input state and return to
the list. Never send pending input to a new destination.

### Bluetooth LE

**Built on Dec 22, 2026.** Tested against BlueZ 5.82, Linux's Bluetooth service, as a normal user, with
simulated radios on both sides. It hasn't been tried on the device or with a real computer or phone.

| Pair | A computer asks |
| --- | --- |
| ![Add a Bluetooth device on the computer or the phone: Qubix](../../pictures/keyboard-pairing.png) | ![Let Laptop use this as its keyboard? It must show 482 913 too. No is selected](../../pictures/keyboard-question.png) |

The computer sees a keyboard, a mouse and media keys in one, with the battery level. It is the standard
service for that, HID over GATT, so the computer needs no driver.

**Pairing.** Open Bluetooth LE. The device is visible for up to three minutes, under the name that it shows. On the
computer or phone, add a Bluetooth device and choose that name. Here the question comes up, and the
session starts after **Allow**.

**Reconnecting.** Enter on a saved computer waits for it, also for three minutes. The computer connects by itself, or when
you choose this device in its Bluetooth settings.

What we chose, and why:

| Choice | Reason |
| --- | --- |
| A new computer needs **Allow** here. **No** is selected first, and the question takes no key for the first 0.6 seconds | A key that was meant for the screen before must not let a stranger in |
| The question shows a code when the computer can show one | Two equal codes mean that nobody is in between |
| A refused computer is forgotten in BlueZ, and can't ask again in this wait | It leaves no trace, and it can't ask until you give in |
| A computer that has paired before, such as for Music, is asked about too. A no keeps its pairing | It was let in to play sound, not to be typed on |
| For pairing, this device's name has `Keyboard` after it. Music keeps the name alone | A phone may list both. After pairing it may read the name from BlueZ, which has only one for both, and changing that would rename Music too |
| Music goes on beside Keyboard, from the same phone or another. Esc in Keyboard doesn't disconnect a device that sends sound | Typing on a laptop with music from a phone is an ordinary evening. BlueZ can only end both connections of a phone at once |
| The pairing screen says that Music and Keyboard pair separately | A phone sends music over Bluetooth Classic and takes keys over Bluetooth LE, and it may keep a pairing for each. An iPhone asked twice, and nothing said why |
| A saved computer that comes while you pair another is turned away without a question | It has a line of its own in the list |
| Only the chosen computer can read the keys or get them. The service exists only during a wait or a session | Nothing can listen, and nothing is typed on the wrong computer |
| Nothing of the service can be read or changed without encryption | The standard asks for it, and the keys may be a password |
| Reconnecting is quiet: the device is in no list, gives no name, and nobody can pair | Only the saved computer has to find it |
| Leaving the front ends a wait: `Stopped when you left`. A session stays, with every key released | Nobody would see who asks. A look at another app shouldn't cost the connection |
| Keyboard goes on running behind other apps | A paused program can't release a key |
| Ending a session sends the releases first, then disconnects a computer that came for the keyboard. One that was connected before stays | No key stays down, and music from that computer goes on |
| **D** forgets a computer, after a question | Without it a computer whose own pairing is gone could never pair again. The question says that Music needs a new pairing too, as BlueZ keeps one for both |
| The app never turns Bluetooth on or off, and doesn't change whether others can see the device outside of a wait | The radio is the user's |

**When it can't work** the list says why:

| Notice | What it means |
| --- | --- |
| `Bluetooth is off` | Turn it on. The app doesn't do that |
| `Bluetooth is blocked` | Airplane mode, or a switch that blocks the radio |
| `No Bluetooth here`, `No Bluetooth LE here` | There is no adapter, or it can't be a keyboard |
| `No Bluetooth service` | BlueZ isn't running |
| `Bluetooth isn't allowed` | This user may not use BlueZ. On Debian every user may |
| `Pair it again` | This device no longer has the pairing |
| `No computer connected` | Three minutes have passed |

It needs no root and no password.

### Session modes

![The Modes list with Slides selected](../../pictures/keyboard-modes.png)

Press **Fn+Space** in any of the five modes to open the list.
The same controls work over USB and Bluetooth LE. Switching modes keeps
the same computer connected.

| Sketch · Type | Sketch · All five modes |
| --- | --- |
| ![Type shows Fn+Space for Modes and Fn+Esc for the computer](../../pictures/sketch-keyboard-type.png) | ![Five modes with 1 to 5 to select and Esc to cancel](../../pictures/sketch-keyboard-modes.png) |

- In Type, press `Fn+Esc` to send Escape to the computer. Tap Esc to
  return to Devices. Tap Tab to send Tab. Wait for release so that
  [holding Esc or Tab](../system/keys.md#esc-and-tab) goes Home or locks without a tap.
- Keep `Fn+Tab` and `Fn+Space` local. Pass `Alt+Tab` and `Ctrl+Esc`
  through to the computer in Type.
- In the list, press `1` to `5` to open a mode in the order shown below,
  or select with `F/X` and press Enter. Esc returns to the previous mode.
  Keep these navigation keys local.

| Mode | What it does |
| --- | --- |
| Type | Send keystrokes and shortcuts to the computer. |
| [Mouse](#mouse-controls) | Move the pointer, click, drag and scroll. |
| [Media](#media-remote) | Control playback and volume on the computer. |
| [Slides](#slides) | Control a presentation with a key guide, elapsed time or a countdown. |
| [Macros](#macros) | Choose saved text or a keyboard shortcut, then explicitly send it. |

For example, send `Welcome` from Macros, advance a slide in Slides and
pause the soundtrack in Media. The receiving computer interprets the
keystrokes it gets in Type.

##### Mouse controls

![Mouse with C held: the guide and the drag strip](../../pictures/keyboard-mouse.png)

Press `Fn+Space` then `2` to open Mouse.

| Sketch · Ready | Sketch · Moving right during a one-handed drag |
| --- | --- |
| ![Mouse controls with both ways to drag](../../pictures/sketch-mouse-ready.png) | ![C highlighted with a reminder to press D to drop](../../pictures/sketch-mouse-drag.png) |

| Key | Action on the connected computer |
| --- | --- |
| `F/X`, `Z/C` | Move up or down, left or right. |
| Space or Enter | Tap to left-click. Hold while moving and release to drop. |
| `D` | Press once to hold the left button down. Move, then press again to drop. |
| Backspace, `P` | Right-click, middle-click. |
| `R/V` | Scroll up or down. |

While dragging, show how to drop. Only the method that started the
drag can finish it. Pressing `D` while holding Space has no effect, and
tapping Space or Enter during a `D` drag leaves the button down. Ignore
repeated `D` events until the key comes up.

Release the button when opening Modes, losing focus or leaving the
session. Clear both drag methods on connection loss. After reconnecting,
the first click must work without resuming the old drag.

##### Media remote

![Media after E, D and Q, with Play/pause highlighted](../../pictures/keyboard-media.png)

Press `Fn+Space` then `3` to control the connected computer's
media player. Use the six keys with orange media symbols **without Fn**.
The screen follows the [printed rows](../hardware.md#keyboard)
from left to right.

| Sketch · Ready | Sketch · After pressing Q |
| --- | --- |
| ![Media controls arranged as Q W E above A S D](../../pictures/sketch-media-ready.png) | ![Q highlighted with confirmation that Play/pause was sent](../../pictures/sketch-media-pause.png) |

| Row | Left | Centre | Right |
| --- | --- | --- | --- |
| Playback | `Q` Play or pause | `W` Previous track | `E` Next track |
| Volume | `A` Mute or unmute | `S` Quieter | `D` Louder |

For example, press `E`, `D`, then `Q` to skip a track, raise the volume
and toggle playback. Only the volume keys `S` and `D` repeat when held.
Highlight the last command sent. The computer determines the playback
state and volume step. Audio stays on the computer. See [local music
and Bluetooth reception](music.md#design) for listening
on the CardputerZero.

##### Slides

The [Slides picture](#design) above shows the countdown.
Press `Fn+Space` then `4` to open Slides. Tap **V** to cycle
from Controls only to Elapsed time, then Countdown and back to Controls
only. The strip above the key hints names the next view. Holding `V`
advances just once. All three views keep the same slide controls.

| Sketch · Controls only | Sketch · Elapsed time |
| --- | --- |
| ![Previous, next and blank controls with V for Elapsed](../../pictures/sketch-slides-keys.png) | ![Eight minutes elapsed with V for Countdown](../../pictures/sketch-slides-elapsed.png) |
| **Sketch · Countdown** | **Sketch · Countdown after the deadline** |
| ![Two minutes left with V for Controls](../../pictures/sketch-slides-left.png) | ![One minute of overtime with V for Controls](../../pictures/sketch-slides-over.png) |

- **Controls only** gives the key guide the most space. Press `Z` or
  Backspace to go back, `C`, Space or Enter to advance, and `B` to blank
  or restore the presentation.
- **Elapsed time** counts up from zero. Use `T` to start, pause or resume
  and `R` to reset the timer.
- **Countdown** uses the same timer. Adjust the talk length in minutes
  with `F/X`. At the deadline show **Time up**, then count overtime.
  The presentation continues until the speaker changes it.

The timer runs locally. Switching views preserves the time, duration and
running or paused state. For example, eight minutes into a ten-minute
talk, Elapsed shows `08:00` and Countdown shows `02:00`. Neither changing
views nor using the timer sends a key to the computer.

##### Macros

![The Text tab with Welcome selected](../../pictures/keyboard-macros.png)

Press `Fn+Space` then `5` to open Macros. Shortcuts and saved text
each have a tab.

| Sketch · Z opens Shortcuts | Sketch · C opens Text |
| --- | --- |
| ![Shortcuts with Start show selected and F5 in the preview](../../pictures/sketch-keyboard-macros.png) | ![Text with Welcome selected and its contents below the list](../../pictures/sketch-macro-text.png) |

Press `F/X` to move within a tab. Each tab remembers its selected item.
Preview the selected shortcut or text below the list. Browsing sends
nothing. Press Enter to send the selection once. For example, with the
selections shown above, press `C` then Enter to type `Welcome`. Once
typing finishes, press `Z` then Enter to send `F5`.

Show progress while typing. Esc stops the remaining text. Opening Modes,
ending the session or losing the connection also stops the send. Never
resume it on reconnect.

###### Editing macros

| Text | Shortcut |
| --- | --- |
| ![Break, with Back at 4 being typed in Text](../../pictures/keyboard-form.png) | ![Cut, with Ctrl and Shift on and Ctrl+Shift+K below](../../pictures/keyboard-shortcut.png) |

Use one form to create or edit a macro. Show **Name** above **Text** or
**Shortcut**, depending on the tab. Tab moves between the two fields.
Highlight the active field and keep the other value visible.

| Sketch · Editing the name | Sketch · Editing the text |
| --- | --- |
| ![Name focused with Break above Back at 3](../../pictures/sketch-macro-name.png) | ![Text focused after changing Back at 3 to Back at 4](../../pictures/sketch-macro-value.png) |

Use [Ctrl+Space](../system/chinese-input.md#simplified-chinese-input) in both the name and saved
text. While composing Pinyin, Esc cancels the spelling first. Otherwise
Esc discards the draft. Require a name and a nonempty text or shortcut.

Press `Ctrl+S` in either field to save locally. For example, change
`Back at 3` to `Back at 4` and save. Only an explicit send from the
[Macros list](#macros) types the new phrase on the connected computer.

**Shortcut** stores the exact key combination. In this field, press
`1` for Ctrl, `2` for Shift, `3` for Alt or `4` for the system key
(Super, Win or Cmd). Press a number again to turn that modifier off.
Type a letter to choose the main key, or use `5` to cycle through
special keys such as F5, Tab and Esc. Preview the combination below
the modifiers before saving.

![Sketch of the Shortcut field with Ctrl and Shift selected and Ctrl+Shift+K in the preview](../../pictures/sketch-macro-keys.png)

For example, with no modifiers selected, press `1`, `2`, then `K` to
build `Ctrl+Shift+K`. Press `Ctrl+S` to save the form. Switching computers
keeps the same keys. A saved `Ctrl+S` still sends `Ctrl+S` on a Mac.
Only the label for the system key changes with the computer profile.

## How Bluetooth LE works

[bluetooth.zig](../../../apps/keyboard/src/bluetooth.zig) makes the device a keyboard with BlueZ, over D-Bus and as the
user. **GATT** is how Bluetooth LE offers values that another device can read or subscribe to, in groups
called services. A keyboard is the HID service, `0x1812`.

| Step | What happens on D-Bus |
| --- | --- |
| Enter on Bluetooth LE | asks who owns `org.bluez`, and reads everything that BlueZ knows |
| Only for a new computer | keeps Pairable and its time limit in `~/.local/state/qubix/keyboard/bluetooth`, registers an agent at `/qubix/keyboard_agent`, which BlueZ asks about pairing, and sets Pairable for 180 seconds |
| The service | `RegisterApplication`: BlueZ asks for the objects under `/qubix/keyboard`, with the HID service, the battery if there is one, and the device information if BlueZ has none |
| Being found | `RegisterAdvertisement`. For a new computer it is discoverable and has the name with `Keyboard` after it, cut to the 29 bytes that fit; for a saved one neither |
| Music at the same time | the agent lets a device that had paired before use the services for sound. At the end a device with a `MediaTransport1` stays connected |
| A computer reads or subscribes | BlueZ passes each call on with the computer's path. Only the chosen one gets an answer; one that nobody has decided about yet waits up to 24 seconds for the user |
| A computer subscribes to a report | `AcquireNotify`: the app makes a pair of sockets and gives BlueZ one end. Each kind of report has its own |
| The session | starts once the computer wants the keyboard, the mouse and the media keys, or 1.5 seconds after it wants the keyboard. The advertisement and the agent go, and Pairable is put back |
| The end | releases, a wait of up to 0.3 seconds until BlueZ has read them, and then everything is taken back |

**One socket for one computer.** BlueZ can also send a value to every computer that has subscribed. The
app refuses that way, with the error after which BlueZ doesn't try it. So another computer that is
connected can't hear the keys.

**No key stays down.** Each socket starts with an empty report, so nothing stays from an earlier session. Losing the
front, a change of the mode and the end release everything first. If the app crashes, BlueZ takes the service away, and what
the computer then does with a key that was down is still to check with real ones.

**What real BlueZ showed.** It changes Pairable by itself when an agent comes and goes, and answers `Busy` to the
app's own change meanwhile, so the app tries again after 0.1 seconds. A connection ends the advertisement on the
air: when a computer comes that isn't the right one, the app registers it again. When a saved
computer encrypts just as BlueZ takes the connection, BlueZ can drop it after four seconds; the computer
then comes again, and the wait goes on.

**After a crash** BlueZ ends pairing itself after the 180 seconds. The next start finds the state file and
puts both values back.

Tested with a stand-in for BlueZ, and once by hand with the real one: Debian's kernel 6.12 and BlueZ 5.82
in a virtual machine, with simulated radios and a scripted laptop and phone. It covered pairing with a code
and without, a refusal, reconnecting, two computers at once, forgetting, a crash of the app, and a BlueZ that was killed in a session. That test
isn't part of the repository. In the emulator an invented laptop asks after a second.

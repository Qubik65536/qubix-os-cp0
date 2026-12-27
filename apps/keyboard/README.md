# Keyboard

Keyboard makes the device a keyboard, a mouse and a media remote for another computer, over a USB cable or Bluetooth LE.
[How to Use It](../../docs/1-using-qubix-os/6-apps/09-keyboard.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/05-keyboard.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It loads the files, chooses the transport and runs `--check`. |
| [keyboard.zig](src/keyboard.zig), [draw.zig](src/draw.zig) | They have the list of computers, the waiting, the questions, and the drawing. |
| [session.zig](src/session.zig) | It decides what the computer gets for each key, in the five modes. |
| [mouse.zig](src/mouse.zig), [slides.zig](src/slides.zig) | They have the pointer, and the timer of Slides. |
| [macros.zig](src/macros.zig), [editor.zig](src/editor.zig) | They have the macros, their file and their form. |
| [keys.zig](src/keys.zig), [profile.zig](src/profile.zig) | They read key presses, and know which key types a character on a US keyboard. |
| [hid.zig](src/hid.zig) | It makes the bytes that a computer receives, and their description. |
| [output.zig](src/output.zig) | It sends reports, and knows what the computer holds down. |
| [transport.zig](src/transport.zig) | It is the way to the computer: USB, Bluetooth LE or a simulated computer. |
| [gadget.zig](src/gadget.zig), [bluetooth.zig](src/bluetooth.zig) | They set up USB, and the Bluetooth LE service. |
| [computers.zig](src/computers.zig), [storage.zig](src/storage.zig) | They have the saved computers, and write files. |

## How It Works

```text
key press -> session (mode) -> output (what is down) -> HID report -> USB or Bluetooth LE
```

A **HID report** is a few bytes that say which keys are down now. HID is the standard for keyboards and mice, so the computer needs no
driver.

| Report | Bytes |
| --- | --- |
| Keyboard | Eight: The Modifiers, an Empty Byte, and Six Keys |
| Mouse | Five: Buttons, X, Y, Wheel and Horizontal Wheel |
| Media | Two: One Usage of the Consumer Page, Such as `0xCD` for Play/Pause |

Each key that goes down or up sends a new report. Repeats are not sent, because the computer makes its own. When the mode changes, the
app leaves the front, or the session ends, `output` sends empty reports for everything that is still down. The app has
`background = yes`, so it keeps running and can do that.

### Mouse and Macros

A held direction moves the pointer every 20 ms, by 1 count at first and by 12 after 1.1 s. A text macro is typed at 40 characters a second,
and a shortcut is one report down and one up.

### USB

The keyboard is one USB function, and the mouse and the media keys share another, with the report IDs 1 and 2.

1. The app starts itself again as a [helper](../../docs/3-changing-qubix-os/3-system/08-password-prompt.md#a-step-that-needs-root) with `sudo -n -- <its path> --helper usb`.
2. The helper adds both functions to the **gadget** of ADB, which is what a computer sees on the cable, or makes its own if there is
   none. [How It Shares the Port with ADB](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#the-usb-port-of-keyboard) has the steps.
3. It gives the two device files, such as `/dev/hidg0`, to the user. The app writes the reports to them.
4. The session starts when the controller's `state` in `/sys/class/udc` has been `configured` for 3 s.
5. At the end the pipe to the helper closes, and the helper removes the functions, also after a crash of the app.

### Bluetooth LE

The app talks over **D-Bus**, the way in which programs on Linux call each other, to BlueZ, the Bluetooth service. It needs no root.
**GATT** is how Bluetooth LE offers values that another device can read or subscribe to, in groups called services. A keyboard is the
HID service, `0x1812`. All three reports are in it, with the IDs 1, 2 and 3.

| Step | What Happens |
| --- | --- |
| Start | The app reads all adapters and devices with `GetManagedObjects`. |
| Only for a New Computer | It saves the adapter's address and its `Pairable` settings, registers an agent, which BlueZ asks about pairing, and allows pairing for 180 s. |
| The Service | It calls `RegisterApplication` for `/qubix/keyboard`: HID, the battery if there is one, and the device information if BlueZ has none. |
| Being Found | It calls `RegisterAdvertisement`. For a new computer the name ends in `Keyboard` and has at most 29 bytes. For a saved one it gives no name. |
| Reading | BlueZ passes on each call with the computer's path. Only the chosen computer gets an answer. While the user is asked, a call waits up to 24 s. |
| Subscribing | BlueZ calls `AcquireNotify`. The app makes a pair of sockets, keeps one end, and sends an empty report first. |
| Session | It starts once the computer wants keyboard, mouse and media, or 1.5 s after it wants the keyboard. Advertisement and agent go, and the `Pairable` settings are put back. |
| End | The app sends the releases, waits up to 0.3 s until BlueZ has read them, and takes everything back. |

- **Only one computer hears the keys.** BlueZ could also send a value to all subscribers, but the app refuses that way.
- **BlueZ gets in the way twice.** It answers `Busy` while it changes `Pairable` itself, so the app tries again after 0.1 s. A connection
  ends the advertisement, so the app advertises again when the wrong computer came.
- **Bluetooth Classic carries no keys.** BlueZ offers the service there too, and says in `link` which way a call came. The app refuses those
  calls, and shows that the phone is connected for Music only.
- **Music goes on.** The agent lets a device that had paired before play sound, and one that plays stays connected at the end.

## Files and Settings

| Path | What Is in It |
| --- | --- |
| `~/.config/qubix/keyboard.conf` | It has a line for each computer, such as `usb linux` or `computer macos 02:00:00:00:00:01 Laptop`. |
| `~/.config/qubix/keyboard-macros.txt` | It has the kind, name and action of each macro, separated by tabs. `\n`, `\t` and `\\` stand for a new line, a tab and a backslash. |
| `~/.local/state/qubix/keyboard/bluetooth` | It has the `Pairable` settings from before, until both are back. |

`QUBIX_HOME` replaces the home folder.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Keys at Once | 6 | The keyboard report has room for six. |
| Saved Computers | 8 | The oldest makes room for a new one. |
| Macros | 32, With 20 Bytes of Name and 120 of Text | Everything has a fixed place in memory. |
| Waiting for a Computer | 180 s | BlueZ gets the same limit, so pairing ends even without the app. |
| Question While Pairing | 55 s | BlueZ gives up after 60 s. |
| One USB Report | 500 ms | A computer that sleeps must not stop the app. |

## When Something Fails

- A report that does not go out ends the session with `The connection is lost.`. Nothing is kept for the next one.
- When a transport cannot start, the list says why, such as `Bluetooth is off.` or `No USB Device Port`.
- A file that is missing is an empty one. When the macros or the computers are there but can't be read, or are longer than the app reads, the screen says so and nothing is saved over
  them. Changes last until the app quits. When Keyboard comes to the front, it tries again and takes what the file has.
- After a crash of the app BlueZ removes the service. The next start finds the state file and puts the settings back.
- When BlueZ refuses to put a setting back, the app tries it four times in all. After that the file stays for the next start.
- The driver for USB gadgets has ten seconds to load. The helper changes nothing before that, and ends at once when the app has gone.
- Settings can forget a computer during a session. The list is read again before Devices shows it, unless it has a change that couldn't be saved. A new name of a computer goes into the newest list, and never brings back a computer.

## Run and Test

```sh
./qubix run keyboard     # The emulator, with a simulated computer.
./qubix test keyboard    # The tests, and a run without a screen.
qubix-keyboard --check   # On the device: what it finds. It changes nothing.
```

In the emulator the app uses neither USB nor Bluetooth nor `sudo`, unless `QUBIX_HARDWARE=real` is set. `none` does the same on the device.

In place of the hardware the tests have a computer that records every report, a stand-in for BlueZ, USB settings in memory that fail at each
step in turn, and a script for `sudo`. One test presses random keys, and checks that the computer never holds a key that is not down here.

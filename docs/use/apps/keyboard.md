# Keyboard

| Devices | Slides |
| --- | --- |
| ![USB cable, Bluetooth LE and a saved laptop](../../pictures/keyboard.png) | ![Countdown with two minutes left of a ten-minute talk](../../pictures/keyboard-slides.png) |

Makes the CardputerZero the keyboard, mouse, media remote or slide remote of another computer.
**Fn+Space** then 1 to 5 chooses Type, Mouse, Media, Slides or Macros. In Type, Fn+Esc sends Esc to
the computer, and Esc alone ends the session. While a macro is being typed, Esc stops the macro.

| Mode | Keys |
| --- | --- |
| Type | every key goes to the computer |
| Mouse | F X Z C move · Space or Enter left button · Backspace right · P middle · D starts and ends a drag · R V scroll |
| Media | Q play or pause · W E song before and next · A mute · S D quieter and louder |
| Slides | Z C slide before and next · B blank screen · V next view. With a timer: T starts and pauses, R resets, and F X set the minutes of the countdown |
| Macros | Z shortcuts · C texts · F X choose · Enter sends · N new · E edit |

**A new macro.** Press N. Tab changes the field, and Ctrl+S saves. For a shortcut, 1 to 4 choose Ctrl, Shift, Alt and the
system key; then type the key, or press 5 for a special one. There is room for 32 macros, and a text has up to 120 bytes.
To delete one, remove its line in the file named below.

**Over Bluetooth**, with a computer, a phone or a tablet. Turn Bluetooth on first, in
Settings, Wireless, or in [Quick Controls](../home.md#quick-controls).

| Pair | A computer asks |
| --- | --- |
| ![Add a Bluetooth device on the computer or the phone: Qubix Keyboard](../../pictures/keyboard-pairing.png) | ![Let Laptop use this as its keyboard? It must show 482 913 too](../../pictures/keyboard-question.png) |

1. Choose Bluetooth LE and press **Enter**. For three minutes others can see this device.
2. On the computer or phone, open the Bluetooth settings, add a device and choose the name that Keyboard shows. It is this
   device's name with `Keyboard` after it, such as `Qubix Keyboard`. Music uses the name alone.
   You can change the name in Settings, Wireless, Bluetooth devices, This device.
3. Keyboard asks whether this computer may use it. Compare the codes if both show one, move to **Allow** with **C** and press
   **Enter**. After a **No** the other side is forgotten.
4. Type. The computer is now in the list, under its name.

Next time choose the computer in the list and press **Enter**. It connects by itself, or when you choose this device in
its Bluetooth settings. Only that one computer gets your keys. When you open another app, every key is
released and the connection stays; Esc in Keyboard ends it.

| Key in the list | What it does |
| --- | --- |
| Enter | pairs or connects |
| S | changes the system: Linux, Windows or Mac. It only names the system key |
| D | forgets the computer, for Music too. Remove this device in the computer's own Bluetooth settings too, or it can't pair again |

**A phone that already plays music here** pairs once more for Keyboard, because music and keyboards use two kinds of
Bluetooth. After pairing, some phones may show the name without `Keyboard`.

**Music and Keyboard at the same time** should work, with one phone for both or with two devices, such as a phone that plays
and a laptop that you type on. This hasn't been tried with real devices yet.

- Pair each one first. Music plays on behind Keyboard.
- In Keyboard the orange sound keys change the other device. Change the volume here in [Quick Controls](../home.md#quick-controls) or
  in Music.
- With one phone for both, disconnecting it in Music ends Keyboard's session too.

If it doesn't work, the top line says why, such as `Bluetooth is off`. After `Pair it again` forget the computer on both
sides and pair anew. An iPhone uses the mouse only with AssistiveTouch turned on.

**Over USB:**

- **Needs** a USB data cable in the right USB-C port, and the side switch on **Slave**. That turns
  off Ethernet and the other USB ports until you switch it back to **Host**.
- **Your password:** setting up the port [asks for it](../first-steps.md#when-qubix-asks-for-your-password).

**For both:**

- **Files:** `~/.config/qubix/keyboard-macros.txt` has your macros, and `keyboard.conf` beside it the saved
  computers and their systems.
- **Tried so far:** an iPhone paired over Bluetooth and was typed on. No computer has been tried over Bluetooth yet, and
  USB failed in a first try.

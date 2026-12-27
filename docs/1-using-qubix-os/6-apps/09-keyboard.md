# Keyboard

| Devices | Slides |
| --- | --- |
| ![The list has USB Cable, Bluetooth LE and a saved laptop.](../../pictures/keyboard.png) | ![The countdown has two minutes left of a ten-minute talk.](../../pictures/keyboard-slides.png) |

Keyboard makes the device the keyboard and mouse of a computer. It can also control music and slides there, and type saved
texts.

## Keys

| Key in the List of Computers | What It Does |
| --- | --- |
| **F X** | Choose a computer. |
| **Enter** | Connect. On **Bluetooth LE** it pairs a new computer. |
| **S** | Choose the system of the computer: Linux, Windows or Mac. It only changes the name of the system key. |
| **D** | Forget the computer. |
| **Esc** | Leave Keyboard. |

Once a computer is connected, **Fn+Space** and then a number choose the mode:

| Mode | Keys |
| --- | --- |
| **1 Type** | Every key goes to the computer. **Fn+Esc** sends Esc. |
| **2 Mouse** | **F X Z C** move the pointer. **Space** or **Enter** is the left button, **Backspace** the right one and **P** the middle one. **D** starts and ends a drag, and **R V** scroll. |
| **3 Media** | **Q** plays or pauses. **W** plays the song before, and **E** the next one. **A** mutes. **S** makes it quieter, and **D** louder. |
| **4 Slides** | **Z** shows the slide before, and **C** the next one. **B** blanks the screen, and **V** changes to the next view. |
| **4 Slides**, with a Timer | **T** starts and pauses the timer, and **R** resets it. **F X** set the minutes of the countdown, 1 to 180. |
| **5 Macros** | **Z** shows the shortcuts, and **C** the texts. **F X** choose one, **Enter** sends it, and **E** edits it. **N** makes a new one. |

**Esc** ends the connection and goes back to the list. The media keys also work in Type, with Fn.

## How To

### Connect over Bluetooth

| Pair | A Computer Asks |
| --- | --- |
| ![The screen says to add a Bluetooth device on the computer or phone within 3 minutes: Qubix Keyboard.](../../pictures/keyboard-pairing.png) | ![The question says Let Laptop use this as its keyboard? It must show 482 913 too.](../../pictures/keyboard-question.png) |

1. Turn Bluetooth on in [Quick Controls](../3-home-screen.md#quick-controls). Leave the side switch on **Host**.
2. In Keyboard choose **Bluetooth LE** and press **Enter**. Others can see this device for three minutes, and only then. Stay in Keyboard.
3. On the computer, open the Bluetooth settings, add a device, and choose the name that Keyboard shows. It ends with
   `Keyboard`, such as `Qubix Keyboard`. A phone or computer that has met this device before may show the name without `Keyboard`.
4. A question comes here. If both show a code, compare the two. **No** is selected: press **C** for **Allow**, then
   **Enter**.
5. The mode Type opens. What you type now appears on the computer.

**Next time** choose the computer in the list and press **Enter**. If it doesn't connect by itself, choose this device in the
Bluetooth settings of the computer.

### Connect with a Cable

1. Connect the right USB-C port to the computer, with a cable that carries data.
2. Set the side switch to **Slave**. The other USB ports and Ethernet turn off until you set it back to **Host**.
3. In Keyboard choose **USB Cable** and press **Enter**.
4. [Type your password](../2-first-steps.md#when-qubix-asks-for-your-password). ADB stops for a moment.

### Show Slides with a Timer

1. Press **Fn+Space**, then **4**.
2. Press **V** until you see `Elapsed`, which counts up, or `Time Left`, which counts down.
3. For the countdown, set the minutes with **F** and **X**.
4. Press **T** to start. **Z** and **C** still change the slides.

### Save a Text or a Shortcut

A **macro** is a text or a shortcut that Keyboard types for you.

![The form for a text has the name Break and the text Back at 4.](../../pictures/keyboard-form.png)

1. Press **Fn+Space**, then **5**. Press **C** for a text or **Z** for a shortcut.
2. Press **N** and type a name.
3. Press **Tab** for the second field.
   - **A text:** Type it.
   - **A shortcut:** **1** to **4** choose Ctrl, Shift, Alt and the system key. Then type the main key, or press **5** until
     the special key you want shows, such as F1.
4. Press **Ctrl+S**. Esc throws it away.

**Enter** sends the selected macro. While a text is being typed, Esc stops it.

**Never save a password as a macro.** The file isn't encrypted, the text shows on the screen, and Enter types it wherever the cursor is.

Keyboard types as a US keyboard. While you write a text, the bottom line names what such a keyboard can't type, such as `é` or Chinese characters.
The list says `Skips` and the characters before you send it. Afterwards you see what arrived, such as `Typed 7 of 9, without 你好.`

### Play Music from the Same Computer

[Music](04-music.md) and Keyboard work at the same time, with one device or with two. Pair each one first: music and keyboards
use two kinds of Bluetooth, so a phone or computer pairs once for each.

In Keyboard, the orange sound keys change the volume of the computer. Change the volume here in Quick Controls. If one device
does both, disconnecting it in Music ends Keyboard's connection too.

### Pair an iPhone That Plays Music Here

![The screen says that Phone is connected for Music only, and to forget the pairing on both sides.](../../pictures/keyboard-classic.png)

An iPhone that has paired for Music knows this device already, and may leave the keyboard out of its list. Its connection for music can't
carry keys.

1. On the iPhone, open Settings, Bluetooth. Tap the **i** beside this device and choose **Forget This Device**.
2. Here, open Settings, Wireless, **Bluetooth Devices**. Press **Tab** on the iPhone and choose **Forget**. If you want to start over with every
   device, use **Forget All Devices** instead.
3. Open Keyboard, choose **Bluetooth LE** and pair the iPhone.
4. Then pair it in Music.

Steps 1 to 3 worked with an iPhone, which showed the name without `Keyboard`. We haven't tried step 4 yet.

### Forget a Computer

1. Select it in the list and press **D**.
2. **Forget** is selected in the question. Press **Enter**. It is forgotten for Music too.
3. Remove this device in the Bluetooth settings of the computer as well. Otherwise it can't pair again.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Bluetooth is off.` | Turn it on in Quick Controls. |
| `Pair it again.` | Forget the computer on both sides, then pair. |
| `It stopped when you left.` | You left Keyboard while it waited. Start again and stay in it. |
| No phone or computer lists this device. | It only shows while Keyboard waits. Choose **Bluetooth LE** and press **Enter** again. |
| `The connection is lost.` | Choose the computer in the list again. |
| `The USB port is in use.`, `The USB driver doesn't answer.` or `USB setup failed.` | Use Bluetooth instead. |
| An iPhone doesn't list the keyboard, or you see `is connected for Music only.` | [Pair Keyboard first](#pair-an-iphone-that-plays-music-here). |
| The mouse does nothing on an iPhone. | Turn AssistiveTouch on there. |
| `The macros can't be read.` | Your file is still there, and Keyboard changes nothing in it. Repair [`keyboard-macros.txt`](#good-to-know), such as its permissions, and come back to Keyboard. Macros that you added meanwhile are lost then. |
| `The list can't be read, so nothing is saved.` | The same is true of your computers in `keyboard.conf`. |

`/usr/lib/qubix/qubix-keyboard --check` in Terminal says what is missing.

## Good to Know

- **When you open another app** the connection stays, and every key is released.
- **Only one computer** gets your keys. The list keeps up to eight.
- **Limits:** Keyboard keeps up to 32 macros. A text has up to 120 letters.
- **Files:** Your macros are in `~/.config/qubix/keyboard-macros.txt`. To delete one, close Keyboard and remove its line. The
  computers are in `keyboard.conf` beside it.
- **The name** that computers see is the name of this device with `Keyboard` after it. You can
  [change it](../5-settings.md#pair-a-bluetooth-device). Some phones and computers show it without `Keyboard`.
- **Tried:** We tried Keyboard over Bluetooth, and Keyboard and Music at the same time, both with a Mac. An iPhone
  connects too, if it pairs with Keyboard before Music. USB failed in a first try.

**Next:** [Infrared](10-infrared.md) · **Back:** [The Apps](README.md)

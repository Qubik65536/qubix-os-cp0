# Infrared

Infrared is a remote control that learns from other remotes. [Source](../../../apps/infrared) · [How to Use It](../../1-using-qubix-os/6-apps/10-infrared.md)

| TV, Page One | Renaming Mute | A Command Was Learned |
| --- | --- | --- |
| ![The page has six buttons. Mute is selected, empty and ready to learn.](../../pictures/infrared.png) | ![The label Mute is in a text field above the remote's name, TV.](../../pictures/infrared-rename.png) | ![An NEC command was captured for Mute, and Enter saves it.](../../pictures/infrared-learn.png) |
| **TV, Page Two** | **The Menu on M** | **Before Deleting a Page** |
| ![Back is selected on the second page. Its code is an example.](../../pictures/infrared-more.png) | ![The menu is open over Mute on page 1 of 2 of the TV, with New Page selected.](../../pictures/infrared-edit.png) | ![Infrared asks before it deletes page 2 of the TV, and Cancel is selected.](../../pictures/infrared-delete.png) |

## What It Does Now

- The first start has two examples, TV and Sound. Their buttons say `Example`, and nothing is sent from them before you allow it.
- A button knows a code of **NEC**, the protocol of many remotes, or for any other protocol the raw times of its pulses.
- F X Z C also turn the page at its edge, as on Home. The line under the buttons shows the page, such as `1 / 2`, and what happened.
- An empty button sends nothing. Its hint is `R Name` in place of `Ent Send`.
- A change in the menu on M is saved at once. What can't be done says why, such as `The limit is 6 remotes.` or `A remote keeps one page.`
- The label of a button is one word of up to 11 bytes. The name of a remote has up to 12 bytes. Both can be typed in Pinyin.
- Without a transmitter or receiver the line says so. Enter or L then shows the command that loads the driver, such as
  `sudo dtoverlay gpio-ir-tx gpio_pin=12`, or says that there is no permission.

## Decisions

| Choice | Why |
| --- | --- |
| A held Enter sends the repeat code of the protocol. Leaving the app ends it. | A remote does the same while its button is held. |
| A code of the examples is known by the code itself, not by a mark in the file. | A file that was saved with examples in it is recognised too, and so is a renamed button. |
| Enter on an example asks, with **Cancel** selected. After **Send** it isn't asked again until the app starts anew. A learned button never asks. | The codes are invented, but a machine nearby may know one. Asking each time would be in the way when you try the app. |
| The Enter that answers **Send** sends the code once. | It isn't held for repeats. |
| A file that somebody else changed is read again, and never written over. A change that was made here at the same time goes into a file beside it. | You may edit the file, also while Infrared waits in the background. Neither change may get lost, and nobody can say which one is right. |
| In the emulator nothing is sent or received without `QUBIX_HARDWARE=real`. | That computer may have a transmitter. |
| A held Tab switches once, and an Enter held after learning doesn't send. | One press does one thing. |
| The page key N has no hint, only a line in the help. | The bar has room for four keys, and Z C turn the page too. |
| Infrared also sends and hears the packets of [Tank Battle](24-tank-battle-for-two.md), when that game starts it with `--relay` (Dec 26, 2026). | One program knows the LIRC devices. The packets start with a pulse that no remote has here, so a television doesn't take one for a command. When a packet can't be sent, the game says that this device has the problem, and ends. |

**The Menu on M** (Dec 20, 2026):

| Choice | Why |
| --- | --- |
| **New Remote** adds an empty remote with one page and opens its name, empty. Esc keeps a name such as `Remote 3`. | You can type the name at once. |
| **Clear Button**, **Delete Page** and **Delete Remote** ask, and **Cancel** is selected. | A quick Enter deletes nothing. Clearing used to be done at once, but the old remote may be gone by then. |
| **Clear Button** keeps the label. | You can learn it again under the same name. |
| An empty page has the line `button -` in the file. | The page is still there after a restart. |

## How It Works

[The README of the program](../../../apps/infrared/README.md) explains the source files, the LIRC devices, NEC codes, learning, the file of the remotes and the simulation.

## Tested

- It was tested **headless**, without a screen, with simulated files. This covers learning, sending, the menu, and naming in English and Pinyin.
- **On the device, on Dec 27, 2026:** `--check` found the LIRC devices of the transmitter and the receiver, and listened for 5 seconds. Nothing arrived, as nobody pressed a remote, and it sent nothing.
- Learning from a real remote and sending to a real appliance **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

**Next:** [Music](11-music.md) · **Back:** [The Design of the Apps](README.md)

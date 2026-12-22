# Infrared

A remote control that learns from other remotes. [Source](../../../apps/infrared) · [how to use it](../../1-using-qubix-os/6-apps/10-infrared.md)

| TV, Page One | Renaming Mute | A Command Was Learned |
| --- | --- | --- |
| ![Six buttons with Mute selected and empty, ready to learn](../../pictures/infrared.png) | ![The label Mute in a text field above the remote's name, TV](../../pictures/infrared-rename.png) | ![An NEC command captured for Mute, which Enter saves](../../pictures/infrared-learn.png) |
| **TV, page two** | **The menu on M** | **Before deleting a page** |
| ![Back selected on the second page, ready to send](../../pictures/infrared-more.png) | ![The menu over Mute on the TV, page 1 of 2, with New page focused](../../pictures/infrared-edit.png) | ![The question before page 2 of the TV is deleted, with Cancel focused](../../pictures/infrared-delete.png) |

## What It Does Now

- The first start has two examples, TV and Sound.
- A button knows a code of **NEC**, the protocol of many remotes, or for any other protocol the raw times of its pulses.
- F X Z C also turn the page at its edge, as on Home. The line under the buttons shows the page, such as `1 / 2`, and what happened.
- An empty button sends nothing. Its hint is `r name` in place of `ent send`.
- A change in the menu on M is saved at once. What can't be done says why, such as `6 remotes at most` or `A remote keeps one page`.
- The label of a button is one word of up to 11 bytes. The name of a remote has up to 12 bytes. Both can be typed in Pinyin.
- Without a transmitter or receiver the line says so. Enter or L then shows the command that loads the driver, such as
  `sudo dtoverlay gpio-ir-tx gpio_pin=12`, or says that there is no permission.

## Decisions

| Choice | Why |
| --- | --- |
| A held Enter sends the repeat code of the protocol. Leaving the app ends it. | A remote does the same while its button is held. |
| A held Tab switches once, and an Enter held after learning doesn't send. | One press does one thing. |
| The page key N has no hint, only a line in the help. | The bar has room for four keys, and Z C turn the page too. |

**The menu on M** (Dec 20, 2026):

| Choice | Why |
| --- | --- |
| **New remote** adds an empty remote with one page and opens its name, empty. Esc keeps a name such as `Remote 3`. | You can type the name at once. |
| **Clear button** doesn't ask, and keeps the label. | You can teach it again. |
| **Delete page** and **Delete remote** ask, and **Cancel** is selected. | A quick Enter deletes nothing. |
| An empty page has the line `button -` in the file. | The page is still there after a restart. |

## How It Works

| File | What It Does |
| --- | --- |
| [screen.zig](../../../apps/infrared/src/screen.zig) | The buttons, learning, naming and the menu. |
| [remotes.zig](../../../apps/infrared/src/remotes.zig) | The remotes and their file. Its first lines describe the format. |
| [nec.zig](../../../apps/infrared/src/nec.zig), [timings.zig](../../../apps/infrared/src/timings.zig), [command.zig](../../../apps/infrared/src/command.zig) | NEC codes, raw times, and what to send for a press and while it is held. |
| [lirc.zig](../../../apps/infrared/src/lirc.zig) | The receiver and transmitter of Linux, through its LIRC devices such as `/dev/lirc0`. |
| [port.zig](../../../apps/infrared/src/port.zig) | Chooses those, or a simulation: `QUBIX_IR_SIM` is a file to learn from, and `QUBIX_IR_SENT` gets what is sent. |

## Tested

- **Headless**, without a screen, with simulated files: learning, sending, the menu, and naming in English and Pinyin.
- **Not tried:** a real remote and the LIRC devices. The [Hardware Tests](../6-hardware-tests.md) have the steps.

**Next:** [Music](11-music.md) · **Back:** [The Design of the Apps](README.md)

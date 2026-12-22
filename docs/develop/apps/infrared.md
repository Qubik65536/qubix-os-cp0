# Infrared

## Design

| TV, page one | Renaming Mute |
| --- | --- |
| ![Six buttons with Mute selected and empty, ready to learn](../../pictures/infrared.png) | ![The label Mute in a text field above the remote's name, TV](../../pictures/infrared-rename.png) |
| **TV, page two** | **Mute learned** |
| ![Back selected on the second page, ready to send](../../pictures/infrared-more.png) | ![An NEC command captured for Mute, which Enter saves](../../pictures/infrared-learn.png) |

**Built: the first version.** Each remote has up to four pages of six buttons. Tab switches
remotes, N turns the page, and F X Z C move, turning the page at its edge as on Home. NEC
codes and raw timings are learned with L and sent with Enter; a held button sends repeat
codes. R renames the selected button and its remote: two
text fields with [Pinyin input](../system/chinese-input.md#simplified-chinese-input), the button's label first.
Fn+F/X move between them, Enter saves both and Esc keeps the old names. A label is one word
of up to 11 bytes, because the file keeps it as one; a space is refused with a reason on the
screen. A remote's name has up to 12 bytes and can't be empty. Remotes are saved in
`~/.config/qubix/infrared.conf`. The device uses the Linux LIRC devices of the receiver and
transmitter; in the emulator `QUBIX_IR_SIM` plays recorded timings and `QUBIX_IR_SENT`
records what is sent. Tested headless, renaming in English and Pinyin too; the LIRC path is
untested. Without a transmitter or receiver the line under the buttons says so at once. On the
device, Enter or L then shows the command that loads the missing driver, such as
`sudo dtoverlay gpio-ir-tx gpio_pin=12`, or that there is no permission.
Leaving the app ends the repeat codes of a button still held. A first start has the TV and
Sound examples. M opens the
[edit menu](#editing-remotes), which adds and deletes remotes and pages and clears a button,
up to six remotes; tested headless, with the file saved and read back.

The buttons are tiles, three to a row as on Home, with the label and below it what the button
holds. They are built from the kit's elements, and the kit marks the selected one as it marks a
tile of Home. The line under them says what happened and shows the page, such as `1 / 2`. An empty
button sends nothing, so its hint bar shows `r name` in place of `ent send`; R works on every
button. The hint bar has room for four keys, so `m edit` and `tab next` stay and `n page` is left
out: the line shows the page, Z/C turn it at the edge, and the [help](../system/keys.md#help-on-fnh) has it. Keys that the keyboard repeats while held do nothing outside the name fields: a held
Enter sends the protocol's own repeat codes, a held Tab switches once, and Enter held after
saving a learned command doesn't send it.

Each remote has its own pages of six buttons in the same grid as [Home](../system/home.md).
Rename buttons to suit the appliance. Keep frequent actions on the first page and
use more pages for the rest.

| Sketch · TV controls | Sketch · More buttons on the same remote |
| --- | --- |
| ![First page with Mute selected and ready to learn](../../pictures/sketch-ir.png) | ![Second page with a saved Back command selected](../../pictures/sketch-ir-more.png) |

Move with `F X Z C`. Tap Tab to switch remotes. Press `N` for the next page
on the same remote. Holding Tab for 3 seconds [locks the device](../system/keys.md#esc-and-tab)
and leaves the remote selected.
Enter sends the selected command. An empty button sends nothing.

To teach Mute, select it, press `L` and press Mute on the original remote.
Enter saves the captured command. Esc cancels and keeps any previous command.
Learning and sending still need [hardware checks](../hardware.md#to-check).

### Editing remotes

**Decided (Dec 20, 2026), built.** `M` opens a menu for the selected button, its remote and
the page: New remote, New page, Clear button, Delete page and Delete remote. Each change is
saved to `infrared.conf` at once. Tested headless with simulated files.

| Edit menu | Before deleting a page |
| --- | --- |
| ![The menu over Mute on the TV, page 1 of 2, with New page focused](../../pictures/infrared-edit.png) | ![The question before page 2 of the TV is deleted, with Cancel focused](../../pictures/infrared-delete.png) |

For example, to add a Fan remote, press `M` and Enter on New remote, type `Fan` and press
Enter. Tap Tab back to the TV, then `M`, `X` and Enter add a third page and show it. To empty
Mute, select it, press `M`, then `X` twice and Enter on Clear button; its label stays.

- The menu opens on its first item. `F/X` move, Enter picks, Esc goes back to the buttons.
- New remote adds an empty remote of one page, named by its place, such as `Remote 3`, and
  opens its name at once, empty, so typing names it. Esc there keeps `Remote 3`.
- New page adds an empty page after the last and shows it.
- Clear button removes the learned command and keeps the label. It asks nothing, since the
  command can be learned again.
- Delete page and Delete remote ask first, with `kit.Confirmation`. Cancel starts selected,
  so a quick Enter deletes nothing; `Z/C` move to Delete. Cancel and Esc go back to the menu.
  After a deletion the next page or remote shows in its place, or the one before it when it
  was the last.
- What can't be done says why on the line under the buttons: `6 remotes at most`,
  `4 pages at most`, `Nothing to clear`, `A remote keeps one page` and
  `One remote always stays`. Without a file, a change says `not saved`, such as
  `Page added, not saved`.
- The file keeps one `button -` line for an empty page, so a page added in the app is still
  there after a restart.

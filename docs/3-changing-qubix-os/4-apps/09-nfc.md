# NFC

Reads tags and shares what they hold. [Source](../../../apps/nfc) · [how to use it](../../1-using-qubix-os/6-apps/17-nfc.md)

| Read | Share | Note |
| --- | --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](../../pictures/nfc.png) | ![Write a tag or share by tap](../../pictures/nfc-share.png) | ![The note Doors open at 6, 15 of 252 bytes](../../pictures/nfc-note.png) |
| **Web link** | **Contact card** | **Map pin** |
| ![Workshop guide at example.org, path /events/open-day](../../pictures/nfc-link.png) | ![Workshop team of the Maker club, as Host](../../pictures/nfc-contact.png) | ![A map pin at the demo coordinates](../../pictures/nfc-pin.png) |

**With the cap it has not been tried yet.** It is built and tested with simulated tags.

## What It Does Now

- **Read** shows the content of a tag: plain text, a web link, a contact ([vCard](https://www.rfc-editor.org/rfc/rfc6350)), a place
  ([geo URI](https://www.rfc-editor.org/rfc/rfc5870)) or a calendar event ([iCalendar](https://www.rfc-editor.org/rfc/rfc5545)). Tab shows the
  type, the ID and the size of the tag. Reading changes nothing.
- **Share** passes on what was read, in the same format. **Write a tag** needs a blank tag with enough room, asks, writes, and reads it back. A used
  or read-only tag stays as it is. A message that is too large for the tag says so, and Enter shares it by tap instead.
- **Sharing by tap** ends after one read, 30 seconds or Esc.
- The ID of a tag is shown, but never written or shared.
- **Note** is text of your own, up to 252 bytes. Esc in Share goes back to it.
- **A music card** is a tag that `cards.txt` in `~/Music` links to an album. The screen shows the album and says how to play it: `Play it in Music`.
  S shares its title as text.

## Decisions

| Choice | Why |
| --- | --- |
| Only a blank tag is written, and only after a fresh press of Enter. | A held key must not write. |
| A note has up to 252 bytes. | It then fits into one short record of a tag. |
| The language of a note is `zh` when it has a Chinese character, else `en`. | A text record names its language. |
| The link between a card and an album stays on the device. | The card can be any tag. |

**Opening a link** (Dec 20, 2026):

| Choice | Why |
| --- | --- |
| A link never opens by itself. Enter asks, with the whole address, and **Cancel** is selected. | You see where it leads, and a stray Enter opens nothing. |
| An address with a space or a control character doesn't open. | No valid address has one. |
| An address longer than 150 bytes doesn't open: `Address too long: not opened`. | The question couldn't show it whole. |

Only `http://` and `https://` open. Others, such as `tel:` and `file:`, only show. A browser that doesn't answer in 10 seconds is stopped.

![The question before a link opens, with its whole address](../../pictures/nfc-open.png)
![The question with an address of 150 bytes over five lines](../../pictures/nfc-open-long.png)

## How It Works

The content of a tag is an **NDEF message**, the standard format for tags, made of records.

| File | What It Does |
| --- | --- |
| [screen.zig](../../../apps/nfc/src/screen.zig) | The Screens |
| [reader.zig](../../../apps/nfc/src/reader.zig) | Where tags come from: the chip, or a folder of tag images named by `QUBIX_NFC_SIM`. There the key `t` taps the next one. |
| [st25r3916.zig](../../../apps/nfc/src/st25r3916.zig) | The driver of the chip on the CC1101 cap. |
| [type2.zig](../../../apps/nfc/src/type2.zig) | The memory of tags of type 2: NTAG213, 215 and 216. |
| [ndef.zig](../../../apps/nfc/src/ndef.zig), [content.zig](../../../apps/nfc/src/content.zig) | The records, and what they mean. |
| [music.zig](../../../apps/nfc/src/music.zig) | Music cards. Its first lines describe `cards.txt`. |

The app turns on the [power of the cap](../3-system/09-sound-light-and-radios.md). The chip also needs an **overlay**, a piece of configuration that tells Linux
about its connection. Root loads it, so the [password prompt](../3-system/08-password-prompt.md) may open with the app. A link opens with `xdg-open`, or
with the program that `QUBIX_OPENER` names.

## Tested

- **Headless**, without a screen, with simulated tags: a note written to a blank tag and read back, and a Chinese one shared by tap. The driver ran against
  a stand-in for the chip and a tag.
- **Not tried:** the cap, a real tag, and a browser on the device. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

Not built:

- Sharing by tap with the cap: `Tap isn't built for this cap yet`. The device would act as a tag, called **card emulation**.
- Starting the album of a music card: `NFC can't start an album yet.`.
- Writing links, contacts, places and events of your own. Now you can only pass on what you read.

**Next:** [Infrared](10-infrared.md) · **Back:** [The Design of the Apps](README.md)

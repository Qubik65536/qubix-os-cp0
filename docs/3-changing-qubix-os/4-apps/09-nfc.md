# NFC

NFC reads tags and shares what they hold. [Source](../../../apps/nfc) · [How to Use It](../../1-using-qubix-os/6-apps/17-nfc.md)

| Read | Share | Note |
| --- | --- | --- |
| ![The tag has a calendar event, Open workshop at 18:00 for 90 minutes.](../../pictures/nfc.png) | ![Share offers to write a tag or to share by tap.](../../pictures/nfc-share.png) | ![The note says Doors open at 6, and takes 15 of 252 bytes.](../../pictures/nfc-note.png) |
| **Web Link** | **Contact Card** | **Map Pin** |
| ![The link Workshop guide leads to example.org, with the path /events/open-day.](../../pictures/nfc-link.png) | ![The contact card is for Workshop team of the Maker club, as Host.](../../pictures/nfc-contact.png) | ![A map pin stands at the demo coordinates.](../../pictures/nfc-pin.png) |

**With the cap it has not been tried yet.** It is built and tested with simulated tags.

## What It Does Now

- **Read** shows the content of a tag: plain text, a web link, a contact ([vCard](https://www.rfc-editor.org/rfc/rfc6350)), a place
  ([geo URI](https://www.rfc-editor.org/rfc/rfc5870)) or a calendar event ([iCalendar](https://www.rfc-editor.org/rfc/rfc5545)). Tab shows the
  type, the ID and the size of the tag. Reading changes nothing. A tag with several **records** says which one shows, and Z and C go through them.
- **Share** passes on the record that shows, in the same format, or the whole tag with all its records. **Write a Tag** needs a blank tag with enough room, asks, writes, and reads it back. A tag with
  a message and a read-only tag stay as they are, and for a tag with other data a question comes first. A message that is too large for the tag says so, and Enter shares it by tap instead, with a reader that can do that.
- **Sharing by tap** ends after one read, 30 seconds or Esc.
- The ID of a tag is shown, but never written or shared.
- **Note** is text of your own, up to 252 bytes. Esc in Share goes back to it.
- **A music card** is a tag that `cards.txt` in `~/Music` links to an album. The screen shows the album and says how to play it: `Play It in Music`.
  S shares its title as text.

## Decisions

| Choice | Why |
| --- | --- |
| A tag is written only after a fresh press of Enter. | A held key must not write. |
| A tag is blank when its data area holds only the blocks of its maker, an empty message and zeros. | An empty message alone doesn't say that nobody uses the tag. Another app may keep its data behind it. |
| Of several records, Share takes the one that shows. C takes the whole tag, and the top line then names every kind of record. | You see what you pass on. A hidden record could say something that you wouldn't share. |
| The whole tag is copied byte for byte. | Some apps read records only together. |
| A tag with other data asks `Overwrite it?`, with **Cancel** selected. | Refusing would make a tag useless that a phone has erased, because its old bytes are still there. |
| What an unfinished write of NFC left on a tag is covered without that question. | It is a part of the same message, and Enter tries again. |
| A note has up to 252 bytes. | It then fits into one short record of a tag. |
| The language of a note is `zh` when it has a Chinese character, else `en`. | A text record names its language. |
| The link between a card and an album stays on the device. | The card can be any tag. |
| The field of the reader is on only while you see NFC. It goes off before another app has the screen, and at the end. | Linux pauses NFC behind other apps, and the chip would keep its field on: it takes power, and phones notice it. |
| A write whose last page or check gets no answer is `The result is unknown.`. The same tag, held again, is read and settles it. | The last page makes the message count. The tag may have taken it although its answer was lost, so neither written nor empty would be true. |
| A write stops when you leave. Its pages aren't put back. | The system waits only a moment. The message of the tag is still empty, so nothing half written can be read. |
| When you come back, the tag that is still there shows as you left it. If another reader is near, NFC says so and tries again by itself. | Leaving for a moment must not lose your place. |

| Each Record | The Whole Tag | Other Data |
| --- | --- | --- |
| ![The second of three records is a link to example.org.](../../pictures/nfc-records.png) | ![Share takes the whole tag with all 3 records, and Z takes only one.](../../pictures/nfc-share-all.png) | ![NFC asks before it overwrites a tag with other data, and Cancel is selected.](../../pictures/nfc-other-data.png) |

**Opening a link** (Dec 20, 2026):

| Choice | Why |
| --- | --- |
| A link never opens by itself. Enter asks, with the whole address, and **Cancel** is selected. | You see where it leads, and a stray Enter opens nothing. |
| An address with a space or a control character doesn't open. | No valid address has one. |
| An address longer than 150 bytes doesn't open: `The address is too long to open.`. | The question couldn't show it whole. |

Only `http://` and `https://` open. Others, such as `tel:` and `file:`, only show. A browser that doesn't answer in 10 seconds is stopped.

![NFC asks before a link opens, and shows its whole address.](../../pictures/nfc-open.png)
![The question shows an address of 150 bytes over five lines.](../../pictures/nfc-open-long.png)

## How It Works

[The README of the program](../../../apps/nfc/README.md) explains the source files, the chip, the memory of a tag, the formats, writing and the simulated tags.

## Tested

- It was tested **headless**, without a screen, with simulated tags. A note was written to a blank tag and read back, and a Chinese one was shared by tap. The driver ran against
  a stand-in for the chip and a tag.
- The cap, a real tag, and a browser on the device **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

## Ideas

These things aren't built:

- The cap can't share by tap yet, and the screen says `Tap isn't built for this cap yet.`. The device would act as a tag, called **card emulation**.
- NFC can't start the album of a music card, and says `NFC can't start an album yet.`.
- You can't write links, contacts, places and events of your own. Now you can only pass on what you read.

**Next:** [Infrared](10-infrared.md) · **Back:** [The Design of the Apps](README.md)

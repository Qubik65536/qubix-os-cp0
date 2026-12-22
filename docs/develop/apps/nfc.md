# NFC

## Design

| Read | Share | Note |
| --- | --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](../../pictures/nfc.png) | ![Write a tag or share by tap](../../pictures/nfc-share.png) | ![The note Doors open at 6, 15 of 252 bytes](../../pictures/nfc-note.png) |
| **Web link** | **Contact card** | **Map pin** |
| ![Workshop guide at example.org, path /events/open-day](../../pictures/nfc-link.png) | ![Workshop team of the Maker club, as Host](../../pictures/nfc-contact.png) | ![A map pin at the demo coordinates](../../pictures/nfc-pin.png) |

**Built: the first version**, with simulated tags (`QUBIX_NFC_SIM`; `t` taps the next one).
It reads notes, links, contact cards, map pins and calendar events. Writing checks the
tag, asks to confirm and reads it back; sharing by tap ends after one read, 30 seconds or
Esc. Music cards map a tag to an album in the library's `cards.txt`; without a library every
tag reads as what it holds, a test checks it. The driver of the cap's chip finds, reads and
writes tags of type 2, such as NTAG213; it is tested with a stand-in for the chip and a tag,
not with a cap. Sharing by tap needs card emulation, which isn't built for the cap: Enter says
`Tap isn't built for this cap yet`. The chip gets [power](../system/sound-light-radios.md#power-for-a-cap) and
an overlay for its SPI device, which root loads: when `sudo` wants a password for it, the
[password prompt](../system/password.md#the-password-prompt) opens with the app.
The screens are built from the kit's elements: the share methods are a list and writing
shows a progress bar. N on Read writes a plain-text note in the kit's text field, with Pinyin
through Ctrl+Space. N's hint shows on Read, except beside a link, whose Enter, S, Tab and Esc
fill the bar; N still works there. Enter takes it to Share and Esc drops it; Esc in Share returns to the note.
Without a reader, Enter in Share says "No NFC reader: needs the CC1101 cap". Only a fresh
press of Enter confirms a write, never a held one.
An empty note isn't shared: Enter says "Type a note first" where the label was. A note holds
252 bytes, so that it fits one short NDEF text record; a key past that changes nothing and
says "A note holds 252 bytes". The note's language is `zh` when it has a Chinese character,
else `en`. A web link shows its whole destination, host and path, and a long value continues on the
lines below. Enter opens it after asking, as below. A message too large for the blank tag says so, and Enter
shares it by tap instead. Links, contacts, map pins and events are still shared only after
reading them.
Tested headless, with "Doors open at 6" written to a blank tag and read back, and 你好 shared
by tap.

Read ordinary tags, share a message or use a music card.
Reading and sharing work independently of the music library.

| Sketch · Read | Sketch · Share | Sketch · Music card |
| --- | --- | --- |
| ![Tag type, sample ID and the note Doors open at 6](../../pictures/sketch-nfc-read.png) | ![Choose to write the note to a tag or share it by tap](../../pictures/sketch-nfc-share.png) | ![Night Shift album preview waiting for Enter to play](../../pictures/sketch-nfc-music.png) |

**Read.** Tap a tag to see its type, ID and readable content. For example,
the tag above holds “Doors open at 6” in NFC Data Exchange Format (NDEF),
a standard format for messages on tags. Reading leaves the tag unchanged.

**Share.** Preview a message or press `S` to share the content just read.
The tag ID stays on the device. Use `F/X` to choose a method and Enter
to continue. Esc cancels.

- **Write a tag.** Check for a blank, writable tag with enough space.
  Confirm before writing, then read back the message to verify it.
  A used or read-only tag stays unchanged.
- **Share by tap.** Start [card emulation](../hardware.md#caps) to present the
  message to a compatible reader. Stop after one complete read, after
  30 seconds or on cancellation, whichever comes first.

**Content.** Read and share plain text, web links, contact cards, map pins
and calendar events. Both sharing methods keep the record's format. For
example, a workshop invitation reaches the reader as a calendar event
with its date, time zone and duration.

| Sketch · Web link | Sketch · Contact card |
| --- | --- |
| ![Workshop guide with a sample link path](../../pictures/sketch-nfc-link.png) | ![Contact card with a name, group and role](../../pictures/sketch-nfc-contact.png) |
| **Sketch · Map pin** | **Sketch · Calendar event** |
| ![Map pin with simulated coordinates](../../pictures/sketch-nfc-pin.png) | ![Open workshop invitation with start time and duration](../../pictures/sketch-nfc-event.png) |

- Display the full destination of a web link before opening it. The sketch
  shows a fictional path. Reading a tag never opens a link automatically.
- **Opening a link (decided Dec 20, 2026).** Only an `http://` or `https://` address
  opens, with the scheme in any case. Any other URI, such as `tel:` or `file:`, is shown
  but never handed on, and Enter does nothing. So is an address with a space or a control
  character, which no valid address has. Enter on a web link asks with `kit.Confirmation`
  and the whole address: `Open https://example.org/events/open-day in the browser?`. Cancel
  starts selected, so a stray Enter opens nothing, and a held Enter answers nothing. Open runs `xdg-open` with the address, which hands
  it to the browser; `QUBIX_OPENER` names another program, as the tests do. A notification
  says `Opening in the browser`, then `Opened in the browser`, `No browser: xdg-open is
  missing` or `No browser could open it`. A browser that doesn't answer in 10 seconds is
  stopped, with `The browser didn't answer`. An address longer than 150 bytes isn't
  opened, as the dialog couldn't show it whole: Enter says `Address too long: not opened`.
  An address has no spaces, so it wraps where the line ends; one of 150 bytes takes five
  lines. Built and tested headless with stand-in programs; no browser has been tried on the
  device.

  ![The question before a link opens, with its whole address](../../pictures/nfc-open.png)
  ![The question with an address of 150 bytes over five lines](../../pictures/nfc-open-long.png)
- Preview the fields of a [vCard](https://www.rfc-editor.org/rfc/rfc6350)
  before sharing a contact.
- Check the latitude and longitude of a [map pin](https://www.rfc-editor.org/rfc/rfc5870)
  and show the exact coordinates before sharing.
- Preview the start time, time zone and duration of an
  [iCalendar event](https://www.rfc-editor.org/rfc/rfc5545).

Use Tab to inspect the source tag. Check the encoded message size against
the writable space on the destination tag. If it will not fit, offer a
larger tag or a temporary tap. The receiving app must understand the
NDEF record format.

**Music cards.** Link a card to an album in the [local music library](music.md#design).
Tapping the card previews the album and track count. Enter starts playback.
Keep the current music playing while previewing another card. If the linked
album is missing, say so and leave playback alone. Press `S` to share
the title as text. The audio and the card-to-album link stay on the device.

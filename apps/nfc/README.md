# NFC

NFC reads tags with the NFC chip of the CC1101 cap, makes and edits messages, writes them to tags, and gives them to a phone by acting as a tag.
[How to Use It](../../docs/1-using-qubix-os/6-apps/17-nfc.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/09-nfc.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It loads the settings, sets the cap up and runs `--check`. |
| [screen.zig](src/screen.zig) | It has the screens Read, New, Edit and Share, and the steps of a write. |
| [draft.zig](src/draft.zig) | It has the forms, checks what was typed, and turns a record into fields and back. |
| [editor.zig](src/editor.zig) | It is a text field for long texts and for any bytes. |
| [reader.zig](src/reader.zig) | It says where tags come from: the chip or a folder of tag images. |
| [st25r3916.zig](src/st25r3916.zig) | It is the driver of the chip. |
| [type2.zig](src/type2.zig) | It knows the memory of a tag of type 2, and plans a write. |
| [type4.zig](src/type4.zig) | It answers a phone as a tag of type 4. |
| [phone.zig](src/phone.zig) | It is the simulated phone of the tests. |
| [ndef.zig](src/ndef.zig) | It reads and writes the records of a message. |
| [content.zig](src/content.zig) | It turns a message into what the screen shows. |
| [contentline.zig](src/contentline.zig), [vcard.zig](src/vcard.zig), [icalendar.zig](src/icalendar.zig), [geo.zig](src/geo.zig) | They read contacts, events and places. The first one also changes single lines and keeps the others. |
| [music.zig](src/music.zig) | It links a card to an album. Its first lines describe `cards.txt`. |
| `sample/` | It has sample tags and a sample music folder. |

## How It Works

```text
tag -> ST25R3916 -> SPI -> pages of memory -> NDEF message -> content -> screen
```

### The Chip

1. The app turns on the [power of the cap](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#the-power-of-a-cap), with GPIO26 for the chips, and loads the overlay
   `spi0-spidev2-gpio22-overlay`. An **overlay** is a piece of configuration that tells Linux about hardware. This one makes `/dev/spidev0.2`, with GPIO22 to select the chip.
2. Only root can load it. The app tries `sudo` without a password first, and then opens the [password prompt](../../docs/3-changing-qubix-os/3-system/08-password-prompt.md).
   It asks for no password when an app has found the LoRa Cap since the device started, as that cap has no NFC chip.
3. It talks to the chip over **SPI**, the bus between the processor and the chip, in mode 1 at 1 MHz, and checks its identity.
4. It turns on the field that powers a tag, but only if no other reader's field is there.

The chip makes the radio signal and the checksums of **NFC-A** at 106 kbit/s, and of **NFC-F**, the technology of FeliCa cards, at 212 kbit/s. The driver writes a frame into the chip's memory, and reads its interrupt registers every
250 µs until the answer is there. It does not use the interrupt pin.

The chip forgets its settings when its power fails for a moment. So after each look that finds no tag, `keepReader` checks that the field and the mode are still set. If they aren't, it starts the chip again.

### Reading a Tag

The app looks for a tag every 250 ms: it wakes all tags, finds the ID of one, and checks that the tag is of **type 2**, such as NTAG213, 215 and 216. When none answers, every second look also asks for a FeliCa card. The field stays on
for that, and only the mode, the bit rate and the receiver change. Of a card that isn't of type 2 the app shows only the kind and the ID.

When two tags answer at once, their bits collide. The app doesn't pick one of them. After two such looks for the same kind of tag, NFC-A or FeliCa, it asks for a single tag.
FeliCa cards answer in one of four time slots by chance. When two of them don't collide, the app takes the first one. A second tag that comes to one that was found already doesn't disturb it.

The memory of a tag of type 2
has pages of 4 bytes. Pages 0 to 2 have the ID and the locks, page 3 says how large the tag is, and the content starts at page 4. The app reads only the pages in use, four at a time. A
tag is gone after three looks without an answer.

A **control block** at the start of the data area can say that some bytes are lock bytes or reserved. `type2.gather` leaves them out of the message, and the data area ends later by as many. The tags above
have such a block too, but their lock bytes lie behind the data area.

### What Is on It

The content is an **NDEF message**, the standard format for tags, made of records. The first record of a known kind is shown first, and Z and C
go through the others.

| Record | Shown As |
| --- | --- |
| Text in UTF-8 | Text |
| URI, Smart Poster | A Web Link, or a Map Pin for `geo:` |
| `text/vcard`, `text/x-vcard` | A Contact (vCard 3.0 and 4.0) |
| `text/calendar` | An Event (iCalendar) |

### Writing a Tag

Only an unlocked tag with enough room is written, and none with reserved bytes inside its data area or with a control block that makes no sense. A tag is **blank** when its data area holds only control blocks, an empty message and zeros. For anything else a question says what is on it. The answer belongs to
the bytes that were read: right before the first page, `startWriting` in `screen.zig` reads the tag again and compares them all.

`type2.plan` first sets the old length to zero, then writes the content, clears what is left of the old message, and writes the new length last. A longer message covers what follows the old one. Only what lies behind the end of the new message stays. The app writes 4 pages every 40 ms. So a tag that is
taken away too early has an empty message, not half of one. Then the app reads everything back and compares every byte with the plan. If the last page or this check
gets no answer, the result is unknown until the same tag is read again. Esc in between puts back the pages that were there, and reads the tag to see that it is as before.

The app counts the pages that the tag has confirmed. A cut-off write needs no second question only if the tag has exactly those pages, or one more whose answer was lost, and is the same byte for byte otherwise. After a
finished write to the tag that shows, `finishWrite` takes the memory that was read back as the new content of that tag.

Share passes on the record that shows, as a message of its own. The only record of a tag and a whole tag keep their bytes as they were read.

### Making and Editing

`Draft` has the fields of the six kinds. It remembers each field as it was filled in. On Enter, a field that didn't change leaves its part of the record as it was, byte for byte: `contentline.rewrite` replaces only the
changed lines of a contact or an event. A line that says `VALUE=uri` and a web address are written without escapes, as a URI has none. Of several titles of a link only the one in the form changes. A record that can't be shown in its form without a loss opens as a Custom Record. The edited message lies beside the memory of the tag, never in it. `unsent` says which of its records
have a change that no tag and no phone has yet.

### Sharing by Tap

The device acts as an **NFC Forum Type 4 Tag**. The chip answers the first calls of a phone by itself, from a memory with a random ID. Then a thread takes over, because a phone waits only a short time for an answer, and
drawing the screen can take longer. The answer to the first command asks the phone to wait up to 77 ms each time.

1. `type4.zig` answers with the blocks of **ISO 14443-4**. It repeats an answer that was lost, and cuts long ones into parts.
2. The phone selects the NDEF application, reads the capability container `E103` and then the message in file `E104`. Every command that would change something is refused.
3. An answer that was sent may still be lost. The message counts as read when the phone goes on after its end: with a new block number, or with `DESELECT`, the block that ends the exchange. If the phone goes away
   or stays silent for half a second instead, the result is `read_unconfirmed`.
4. The card ends after the message was sent in one of these two ways, after 30 seconds, on Esc, or when another app comes to the front. Then the chip is a reader again.

The device's own field is off all the time. The phone's field carries both directions. `st25r3916.zig` names the table or section of the datasheet for the settings of the chip.

### Links and Music Cards

After a question the app runs `xdg-open <address>` without a shell, for `http` and `https` only. A **music card** is a tag of type 2 that NFC can read and whose ID has a line in `cards.txt`, such as
`01 04:00:00:00:00:00:06 Night Shift`. The ID there has all seven bytes, with a colon between two of them, where the screen has a space. A FeliCa card, or a tag that can't be read, is never one. Then the screen shows the album folder of that name and counts its songs.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `cards.txt` in the Music Folder | It links tag IDs to album folders. The folder is `~/Music`, unless the system names another. |
| `QUBIX_MUSIC` | It names another music folder. |
| `QUBIX_NFC_SIM` | It names a folder of tag images in place of the chip. The key `t` puts the next one on the reader. `--check` looks at the same folder, and then not at the chip. It takes up to 16 files with names of up to 64 bytes. When there is no tag, the app and `--check` say why, and `--check` also counts files that it can't read. The app looks into the folder when it starts. For a tag that you add later, write its name into the file `field` of the folder. Until its file is there and whole, no tag is on the reader, and the screen names the one that it waits for. A longer name in `field` names no tag, and the screen says so. |
| `QUBIX_OPENER` | It names a program in place of `xdg-open`. |
| `QUBIX_HARDWARE` | `real` lets the app use a cap in the emulator, which leaves it alone otherwise. |

The app writes one file: `~/.local/state/qubix/cap` has the cap that was found last, for the lock screen. NFC writes it when its chip answers, also with `--check`, and never with sample tags. An installed Qubix OS and a test copy share it, as
[Where Files Go](../../docs/2-making-apps/06-qubix-command.md#where-files-go) says. A tag image is a text file `*.tag` with the bytes in hexadecimal, four on a line. Writing to it changes it only in memory. An image that ends before the last page of its tag can be read, but not written: Info says `Not Writable`.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Pages of a Tag | 231 | That is an NTAG216, the largest of the three. |
| Records | 8 | They have a fixed place in memory. |
| A Message | 868 Bytes | An NTAG216 has no more room. |
| A Link That Opens | 150 Bytes | The question shows the whole address. |
| Waiting for the Browser | 10 s | One that hangs is stopped. |
| `cards.txt` | 8 KiB | It is read as a whole. Of a longer one only the lines count that are whole within this size. |

## When Something Fails

- Without the chip the screen says what is missing and what to connect. The identities `0x00` and `0xFF` mean that no cap is there, and another one that it is another cap. An app that has the cap, a missing power
  and an overlay that needs a password have texts of their own.
- A tag that is not of type 2, or is damaged, gives `This tag can't be read.` with its kind and its ID.
- Several tags at once give `There is more than one tag.`
- If the chip loses its settings, the app starts it again. If it doesn't answer any more, the app says so and tries again at every look for a tag.
- If another reader is near, the app says so and leaves its own field off.
- A tag with reserved memory in its data area is read, but never written. Info says `Not Writable`.
- The same holds for a tag that states more memory than the 231 pages that NFC reads, because nobody knows what the rest has.
- If a write is cut off, the screen says whether nothing was changed, the message is empty, or it isn't known.
- If the phone leaves too soon, the screen says so, and the next one can read. If it leaves right after the end, Share says `The phone may have it. Check there.`, and an edit still counts as not shared. If the chip fails as a tag, Share says so.
- Behind other apps NFC is paused. `focused` in `screen.zig` turns the field and the chip off before that, and starts them again on return. If that fails, it tries again at
  every look for a tag. At the end the field and the power go off, also after a crash.

## Run and Test

```sh
./qubix test nfc       # The tests, and a run without a screen that reads, writes and shares.
QUBIX_NFC_SIM=../apps/nfc/sample/tags QUBIX_MUSIC=../apps/nfc/sample/music ./qubix run nfc    # The emulator. The paths count from emulator/.
qubix-nfc --check      # On the device: the power, the overlay and the chip. The field stays off.
QUBIX_NFC_SIM= qubix-nfc --check    # The same when the variable names sample tags in your terminal.
```

In the tests a stand-in for the chip has its registers, a tag, a FeliCa card and a simulated phone, so the real driver runs against it. With the cap only reading a tag was tried. FeliCa cards, writing a real tag and Share by Tap with a real phone are still to try.

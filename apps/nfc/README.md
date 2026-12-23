# NFC

NFC reads tags with the NFC chip of the CC1101 cap, shows what is on them, and writes it to other tags.
[How to Use It](../../docs/1-using-qubix-os/6-apps/17-nfc.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/09-nfc.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It loads the settings, sets the cap up and runs `--check`. |
| [screen.zig](src/screen.zig) | It has the screens Read, Share and Note, and the steps of a write. |
| [reader.zig](src/reader.zig) | It says where tags come from: the chip or a folder of tag images. |
| [st25r3916.zig](src/st25r3916.zig) | It is the driver of the chip. |
| [type2.zig](src/type2.zig) | It knows the memory of a tag of type 2. |
| [ndef.zig](src/ndef.zig) | It reads and writes the records of a message. |
| [content.zig](src/content.zig) | It turns a message into what the screen shows. |
| [contentline.zig](src/contentline.zig), [vcard.zig](src/vcard.zig), [icalendar.zig](src/icalendar.zig), [geo.zig](src/geo.zig) | They read contacts, events and places. |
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
3. It talks to the chip over **SPI**, the bus between the processor and the chip, in mode 1 at 1 MHz, and checks its identity.
4. It turns on the field that powers a tag, but only if no other reader's field is there.

The chip makes the radio signal and the checksums of **NFC-A** at 106 kbit/s. The driver writes a frame into the chip's memory, and reads its interrupt registers every
250 µs until the answer is there. It does not use the interrupt pin.

### Reading a Tag

The app looks for a tag every 250 ms: it wakes all tags, finds the ID of one, and checks that the tag is of **type 2**, such as NTAG213, 215 and 216. The memory of such a tag
has pages of 4 bytes. Pages 0 to 2 have the ID and the locks, page 3 says how large the tag is, and the content starts at page 4. The app reads only the pages in use, four at a time. A
tag is gone after three looks without an answer.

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

Only an unlocked tag without a message and with enough room is written. It is **blank** when its data area holds only control blocks, an empty message and zeros. Anything else is
`has_other_data` in `type2.zig`, and the app asks before it writes over it. The app writes 4 pages every 40 ms, and the page with the length of the message comes last. So a tag that is
taken away too early has an empty message, not half of one. Then the app reads everything back and compares it. If the last page or this check
gets no answer, the result is unknown until the same tag is read again. Esc in between puts back the pages that were there.

Share passes on the record that shows, as a message of its own. The only record of a tag and a whole tag keep their bytes as they were read. A note becomes one text record, with the language `zh` if it has a Chinese character and `en` otherwise.

### Links and Music Cards

After a question the app runs `xdg-open <address>` without a shell, for `http` and `https` only. A **music card** is any tag whose ID has a line in `cards.txt`, such as
`01 04:00:00:00:00:00:06 Night Shift`. Then the screen shows the album folder of that name and counts its songs.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `cards.txt` in the Music Folder | It links tag IDs to album folders. The folder is `~/Music`, unless the system names another. |
| `QUBIX_MUSIC` | It names another music folder. |
| `QUBIX_NFC_SIM` | It names a folder of tag images in place of the chip. The key `t` puts the next one on the reader. |
| `QUBIX_OPENER` | It names a program in place of `xdg-open`. |
| `QUBIX_HARDWARE` | `real` lets the app use a cap in the emulator, which leaves it alone otherwise. |

The app writes no files. A tag image is a text file `*.tag` with the bytes in hexadecimal, four on a line. Writing to it changes it only in memory.

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Pages of a Tag | 231 | That is an NTAG216, the largest of the three. |
| Records | 8 | They have a fixed place in memory. |
| A Note | 252 Bytes | It fits in one short record. |
| A Link That Opens | 150 Bytes | The question shows the whole address. |
| Waiting for the Browser | 10 s | One that hangs is stopped. |
| `cards.txt` | 8 KiB | It is read as a whole. |

## When Something Fails

- Without the chip the screen says what is missing, for example that the chip gives the wrong identity, or that the overlay needs a password.
- A tag that is not of type 2, or is damaged, gives `This tag can't be read.`
- If another reader is near, the app says so and leaves its own field off.
- Sharing by tap works only with tag images. With the cap the screen says `Tap isn't built for this cap yet.`
- Behind other apps NFC is paused. `focused` in `screen.zig` turns the field and the chip off before that, and starts them again on return. If that fails, it tries again at
  every look for a tag. At the end the field and the power go off, also after a crash.

## Run and Test

```sh
./qubix test nfc       # The tests, and a run without a screen that reads, writes and shares.
QUBIX_NFC_SIM=../apps/nfc/sample/tags QUBIX_MUSIC=../apps/nfc/sample/music ./qubix run nfc    # The emulator. The paths count from emulator/.
qubix-nfc --check      # On the device: the power, the overlay and the chip. The field stays off.
```

In the tests a stand-in for the chip has its registers and a tag, so the real driver runs against it. No cap has been tried yet.

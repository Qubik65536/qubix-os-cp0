# NFC

| Read a tag | Share |
| --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](../../pictures/nfc.png) | ![Write a tag or share by tap](../../pictures/nfc-share.png) |

NFC reads and writes **tags**: stickers or cards with a small chip that keep a text, a link, a contact, a place or a calendar
event.

## Keys

| Key | What it does |
| --- | --- |
| **Enter** | open the link on the tag |
| **S** | share what you read |
| **N** | write a note of your own |
| **Tab** | details of the tag |
| **F X** | scroll |
| **Esc** | go back |

## How to

### Connect the cap

1. Turn the device off, plug in the CC1101 cap, and turn the device on.
2. Open NFC. Setting up the cap [asks for your password](../first-steps.md#when-qubix-asks-for-your-password).

### Read a tag

1. Hold the tag against the cap. What is on it appears.
2. For a link, press **Enter**. A question shows the whole address. **Cancel** is selected: open it only if you know the
   address.

### Write a note on a tag

![The note Doors open at 6, 15 of 252 bytes](../../pictures/nfc-note.png)

You need a **blank** tag. NFC never writes over a tag that has something on it.

1. Press **N** and type the note.
2. Press **Enter**. Choose **Write a tag** and press **Enter**.
3. Hold the blank tag against the cap. NFC says how much room it has.
4. Press **Enter**, and keep the tag still until you see `Written and verified.` Enter finishes.

To copy a tag, read it, press **S**, choose **Write a tag**, and go on with step 3.

## If it doesn't work

| What you see | What to do |
| --- | --- |
| A message to push the CC1101 cap on | Turn the device off, push the cap on firmly, and start again |
| `No browser could open it` or `No browser: xdg-open is missing` | The device has no web browser. Type the address into another device |
| `Another reader's field is here` | Take phones and other NFC readers away |
| `This tag already holds a message.` | It stays as it is. Take a blank tag |
| `This tag is read-only.` | Nobody can write to it. Take another tag |
| `Can't read this tag.` | Hold it still. It may also be of a kind that NFC can't read |
| `The tag moved away while writing.` | Hold it against the cap again, and press Enter |
| `Tap isn't built for this cap yet` | Write a tag instead |

`/usr/lib/qubix/qubix-nfc --check` in Terminal says what it finds.

## Good to know

- **Needs** a [cap](../../words.md#on-the-device), the CC1101 cap, which has the NFC chip.
- **Tags:** NTAG213, NTAG215 and NTAG216.
- **Limits:** a note has up to 252 letters, or 84 Chinese characters. A small tag may hold less, and NFC says so.
- **Tags for albums:** a tag can stand for an album. List it in `cards.txt` in the folder `~/Music`, one tag in each line:
  number, tag ID, and the folder of the album. For example, `01 04:00:00:00:00:00:06 Night Shift`.

## Not yet

- It hasn't been tried with the cap or a real tag, only with simulated ones.
- Sharing by a tap, from this device to a phone.
- Starting the album of a tag. NFC only shows it. Play it in [Music](music.md).

Next: [Network](network.md) · Back to [The apps](README.md)

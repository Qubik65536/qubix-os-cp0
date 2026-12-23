# NFC

| Read a Tag | Share |
| --- | --- |
| ![The tag has a calendar event: Open workshop at 18:00 for 90 minutes.](../../pictures/nfc.png) | ![You can choose to write a tag or to share by tap.](../../pictures/nfc-share.png) |

NFC reads and writes **tags**: stickers or cards with a small chip that keep a text, a link, a contact, a place or a calendar
event.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Open the link on the tag. |
| **S** | Share what you read. |
| **N** | Write a note of your own. |
| **Tab** | Show the details of the tag. |
| **F X** | Scroll up or down. |
| **Z C** | Go to the previous or next record of the tag. |
| **Esc** | Go back. |

## How To

### Connect the Cap

1. Turn the device off, plug in the CC1101 cap, and turn the device on.
2. Open NFC. Setting up the cap [asks for your password](../2-first-steps.md#when-qubix-asks-for-your-password).

### Read a Tag

1. Hold the tag against the cap. What is on it appears.
2. A tag can hold more than one thing, each in a **record** of its own. Then you see `Record 1 of 3`, and **C** shows the next one.
3. For a link, press **Enter**. A question shows the whole address. **Cancel** is selected: open it only if you know the
   address.

### Write a Note on a Tag

![The note Doors open at 6 takes 15 of 252 bytes.](../../pictures/nfc-note.png)

You need a **blank** tag. NFC never writes over a message. A tag can also hold data that isn't a message, such as that of another app. NFC then
asks before it writes, but it can't recognise every use of a tag. Take a tag that you keep for writing, and never a bank, travel or door card.

1. Press **N** and type the note.
2. Press **Enter**. Choose **Write a Tag** and press **Enter**.
3. Hold the blank tag against the cap. NFC says how much room it has.
4. Press **Enter**, and keep the tag still until you see `Written and verified.` Enter finishes.

To copy a tag, read it, press **S**, choose **Write a Tag**, and go on with step 3.

If the tag has several records, NFC copies only the one you were looking at. **C** in Share takes them all, and the top line then says
`Whole Tag`. Look at each record before you copy the whole tag, because others can read everything on it.

| Each Record | The Whole Tag |
| --- | --- |
| ![The second of three records is a link to example.org.](../../pictures/nfc-records.png) | ![Share takes the whole tag with all 3 records, and Z takes only one.](../../pictures/nfc-share-all.png) |

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| You see a message to push the CC1101 cap on. | Turn the device off, push the cap on firmly, and start again. |
| `No browser could open it.` or `No browser is found without xdg-open.` | The device has no web browser. Type the address into another device. |
| `Another app uses the cap.` | The cap serves one app at a time. Quit the other one, such as Listener or Messages, in the App Switcher. Then open NFC again. |
| `Another reader's field is here.` | Take phones and other NFC readers away. |
| `The NFC chip doesn't answer.` | Quit NFC and open it again. If it stays, turn the device off and push the cap on firmly. |
| `This tag already holds a message.` | It stays as it is. Take a blank tag. |
| `This tag has no message, but other data. Overwrite it?` | Something else may use the tag. Choose **Cancel**, unless you know that nobody needs the data. |
| `This tag is read-only.` | Nobody can write to it. Take another tag. |
| `This tag can't be read.` | Hold it still. It may also be of a kind that NFC can't read. |
| `The result is unknown.` | The tag moved away at the very end. Hold the same tag again: NFC reads it and says whether the message is there. |
| `Writing stopped before the end.` | The tag moved away, or you left NFC. Hold the tag against the cap again, and press Enter. |
| `Tap isn't built for this cap yet.` | Write a tag instead. |

`/usr/lib/qubix/qubix-nfc --check` in Terminal says what it finds.

## Good to Know

- **Hardware:** NFC needs a [cap](../../glossary.md#on-the-device), the CC1101 cap, which has the NFC chip.
- **Tags:** NFC works with NTAG213, NTAG215 and NTAG216.
- **Whose tag:** Read and copy only tags that are yours or that are there for everyone.
- **Behind other apps:** NFC looks for tags only while you see it. Behind another app its radio field is off, and a write stops.
- **Limits:** A note has up to 252 letters, or 84 Chinese characters. A small tag may hold less, and NFC says so.
- **Tags for albums:** A tag can stand for an album. List it in `cards.txt` in the folder `~/Music`, one tag in each line:
  number, tag ID, and the folder of the album. For example, `01 04:00:00:00:00:00:06 Night Shift`.

## Not Yet

- It hasn't been tried with the cap or a real tag, only with simulated ones.
- You can't share by a tap, from this device to a phone.
- NFC can't start the album of a tag. It only shows it. Play it in [Music](04-music.md).

**Next:** [Network](18-network.md) · **Back:** [The Apps](README.md)

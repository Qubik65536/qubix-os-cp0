# NFC

| Read a Tag | Share |
| --- | --- |
| ![The tag has a calendar event: Open workshop at 18:00 for 90 minutes.](../../pictures/nfc.png) | ![You can choose to write a tag or to share by tap.](../../pictures/nfc-share.png) |

NFC reads and writes **tags**: stickers or cards with a small chip that keep a text, a link, a contact, a place or a calendar
event. You can also make such a message yourself, change one that you read, and give it to a phone without a tag.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Open the link on the tag. |
| **N** | Make a new message. You need no tag for it. |
| **E** | Edit the record that shows. |
| **S** | Write what shows to a tag, or share it by tap. |
| **Tab** | Show the details of the tag. |
| **F X** | Scroll up or down. |
| **Z C** | Go to the previous or next record of the tag. |
| **Esc** | Go back. |

In a form, **Fn+F** and **Fn+X** or **Tab** go to another field, **Z** and **C** change a choice, **Enter** goes on to Share, and
**Ctrl+Space** changes between English and Pinyin.

## How To

### Connect the Cap

1. Turn the device off, put on the CC1101 Cap (`Cap-CC1101`), and turn the device on.
2. Open NFC. Setting up the cap [asks for your password](../2-first-steps.md#when-qubix-asks-for-your-password).

### Read a Tag

1. Hold the tag against the cap. What is on it appears.
2. A tag can hold more than one thing, each in a **record** of its own. Then you see `Record 1/3`, and **C** shows the next one.
3. For a link, press **Enter**. A question shows the whole address. **Cancel** is selected: open it only if you know the
   address.

NFC can't read what is on a bank card, a travel card, a MIFARE Classic card or a phone. It then says which kind it is, and shows its ID.

### Make a Message

| What You Can Make | A Form |
| --- | --- |
| ![New offers Text, Web Link, Contact, Place, Event and Custom Record.](../../pictures/nfc-new.png) | ![The text Doors open at 6 takes 22 of 868 bytes.](../../pictures/nfc-note.png) |

1. Press **N**. You can do this before any tag was read, and also without the cap.
2. Choose a kind and press **Enter**.
3. Fill in the fields. The line at the bottom says what belongs there. At the top you see how many bytes the message takes, and the most that a tag can hold.
4. Press **Enter**. If something is wrong, the field is marked and the bottom line says why. Otherwise Share opens.
5. Go on with [Write a Tag](#write-a-tag) or [Share by Tap](#share-by-tap).

| Kind | What You Fill In |
| --- | --- |
| **Text** | You type a text. `\n` makes a new line. |
| **Web Link** | You type an address, such as `https://example.org`, `tel:+10000000000` or `mailto:alex@example.org`. A title is optional. |
| **Contact** | You need a name. The rest is optional. |
| **Place** | You need the latitude and the longitude in degrees. |
| **Event** | You need a title and a date. Without a time it lasts whole days. |
| **Custom Record** | You choose the type and give the content yourself. This is for makers. |

A **Custom Record** has a **Format**: `MIME Type` for a file type such as `text/plain`, `External` for a type of your own such as
`example.org:thing`, and `Well-Known` for a short standard type such as `T`. **Input** says how you type the content: as text, or as
hexadecimal bytes such as `01 A0 FF`. When you change it, NFC converts what is there.

![A custom record has the type example.org:thing and the text hello.](../../pictures/nfc-custom.png)

### Edit What You Read

1. Read a tag. With several records, go to the one that you want with **C**.
2. Press **E**. The form opens, filled in. A record that has no form of its own opens as a Custom Record with its bytes.
3. Change it and press **Enter**. Share opens for this record. If the tag has several, **C** takes the whole tag, with your change in it.

The tag itself doesn't change until you write to it. Until then the top line says `Edited`, and whether you have shared the edit. With several records each one speaks for itself: one that you haven't changed says `Not Edited`, or `Another Record` for a text. If the record holds parts that the form can't show, the top line says how many,
such as `2 other parts stay.`, and they are kept. **Esc** goes back to what the tag says, and asks before it drops a change that you haven't shared. With several records it says which one that is.

| The Form | Back at the Tag |
| --- | --- |
| ![The form for an event has its title, date and time filled in.](../../pictures/nfc-edit.png) | ![The top line says that the text was edited and not shared.](../../pictures/nfc-edited.png) |

### Write a Tag

Take a tag that you keep for writing, and never a bank, travel or door card.

1. Read a tag, make a message or edit one. Press **S** if Share isn't open yet.
2. Choose **Write a Tag** and press **Enter**.
3. Hold the tag against the cap. If it still lies there, NFC looks at it at once.
4. If the tag is blank, NFC says how much room it has. Press **Enter**.
5. If something is on the tag, NFC says what. **It will be replaced and can't be brought back.** `Cancel` is selected. To go on, choose `Overwrite` with **C** and press **Enter**.
6. Keep the tag still until you see `Written and verified.` Enter finishes. If it is the tag that you read before, Read then shows its new content.

![NFC says that the tag has the text Open 9 to 6 and 2 more records, and asks before it overwrites it.](../../pictures/nfc-overwrite.png)

If you put another tag there, NFC asks again. A tag can also hold data that isn't a message, such as that of another app. NFC asks then too, but it can't recognise every use of a tag.

To copy a tag, read it, press **S** and go on with step 2. If the tag has several records, NFC copies only the one you were looking at. **C** in Share takes them all. The
top then says `Whole Tag` and lists every kind of record, such as `NDEF Text (2), HTTPS Link`. Look at each record before you copy the whole tag, because others can read everything on it.

| Each Record | The Whole Tag |
| --- | --- |
| ![The second of three records is a link to example.org.](../../pictures/nfc-records.png) | ![Share takes the whole tag with all 3 records, two texts and a link, and Z takes only one.](../../pictures/nfc-share-all.png) |

### Share by Tap

The device then acts as a tag, and a phone reads it. You need the cap, but no tag.

1. Read a tag, make a message or edit one. Press **S** if Share isn't open yet.
2. Choose **Share by Tap** and press **Enter**.
3. Hold the back of the phone against the cap within 30 seconds. Its screen has to be on and unlocked.
4. When the phone has read everything, NFC says `Read once. The card has ended.` **Esc** ends it earlier.

The phone can only read. It gets a random ID, never that of a tag that you read.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `The CC1101 Cap isn't there.` or `The NFC chip doesn't start.` | Turn the device off, push the CC1101 Cap on firmly, and start again. |
| `This isn't the CC1101 Cap.` or `The LoRa Cap has no NFC.` | Another cap is on the device. Turn the device off, and change it. |
| `The cap has no power.` or `The cap can't be reached.` | The line below says why, and what to do. |
| `The cap isn't set up yet.` | Open NFC again, and type your password when it asks. |
| `No browser could open it.` or `No browser is found without xdg-open.` | The device has no web browser. Type the address into another device. |
| `The cap is in use.` | The cap serves one app at a time. Quit the other one, such as Listener or Messages, in the App Switcher. Then open NFC again. |
| `Another reader is near.` or `Another reader's field is here.` | Take phones and other NFC readers away. |
| `The NFC chip doesn't answer.` | NFC tries again by itself. If the line stays, turn the device off and push the cap on firmly. |
| `This tag already holds this message.` | There is nothing to do. Hold another tag there to write it too. |
| `It will be replaced and can't be brought back.` | The tag isn't blank. Choose `Cancel`, unless you know that nobody needs what is on it. |
| `It is 300 bytes, NTAG213 holds 142.` | Take a larger tag, or press Enter to share by tap. |
| `This tag is read-only.` | Nobody can write to it. Take another tag. |
| `NFC can't write to this tag safely.` | Some of its memory is reserved, and NFC could damage it. You can still read it. Take another tag, such as an NTAG215. |
| `Only a part of this tag is here.` | The tag has more memory than NFC reads, so NFC doesn't write to it. You can still read it. Take another tag, such as an NTAG215. |
| `This tag can't be read.` | The line below says which kind of card it is. If it says that the tag may have moved, hold it still and try again. |
| `There is more than one tag.` or `Hold only one tag near the cap.` | Hold one tag alone against the cap. Take a card out of the wallet, away from the others. |
| `The result is unknown.` | The tag moved away at the very end. Hold the same tag again: NFC reads it and says whether the message is there. |
| `Writing stopped before it began.` | The tag moved away in time, and nothing on it has changed. Hold it there again. |
| `Writing stopped at the first page.` | The tag moved away at the very start, and its message may be empty now. Hold it there again: NFC looks at it and asks if something is still on it. |
| `Writing stopped before the end.` | The tag moved away, or you left NFC. Its message is empty now. Hold the tag against the cap again, and press Enter. |
| `The tag reads back something else.` or `The tag has something else on it.` | The tag didn't keep what was written. Try once more, and take another tag if it stays. |
| `The phone left too soon. Hold it again.` | Hold the phone still against the cap until it shows the message. |
| `The phone may have it. Check there.` | The phone left right after the end, and NFC can't tell whether the last part arrived. Look at the phone. If the message isn't there, share it again. |
| The phone does nothing in Share by Tap. | Turn NFC on in the phone and unlock it. Move its back slowly over the cap: its antenna is often near the top. |
| `The chip doesn't work as a card now.` | Quit NFC and open it again. If it stays, write a tag instead. |
| `This is edited. Esc drops it first.` | Another tag would take the place of your change. Share it, or press Esc to drop it. |
| `NFC can't change a group like this.` | The name of the group has a semicolon in it. Leave the field as it was, or empty it. |
| `Another title has this language.` | The link has another title in the same language, which NFC can't show. Leave the title as it was. |
| `It has 900 bytes. A tag holds 868.` | Shorten the message. No tag that NFC works with has more room. |

`/usr/lib/qubix/qubix-nfc --check` in Terminal says what it finds.

## Good to Know

- **Hardware:** NFC needs a [cap](../../glossary.md#on-the-device), the CC1101 Cap (`Cap-CC1101`), which has the NFC chip.
- **Tags:** NFC works with NTAG213, NTAG215 and NTAG216.
- **Whose tag:** Read and copy only tags that are yours or that are there for everyone.
- **Behind other apps:** NFC looks for tags only while you see it. Behind another app its radio field is off, and a write or Share by Tap stops.
- **Limits:** A message has up to 868 bytes, about 850 letters or 280 Chinese characters. A small tag holds less, and NFC says so.
- **Tags for albums:** An NTAG tag can stand for an album, also a blank one. List it in `cards.txt` in the folder `~/Music`, one tag in each line:
  number, tag ID, and the folder of the album. For example, `01 04:00:00:00:00:00:06 Night Shift`. **Tab** shows the ID of a tag.
  Type its seven bytes with a colon in place of each space.

## Not Yet

- Reading a tag was tried with the cap. Making, editing and writing were tested with simulated tags only, and so were FeliCa cards, such as some travel cards.
- Share by Tap was tested with a simulated phone. It is still to try with a real one.
- NFC can't start the album of a tag. It only shows it. Play it in [Music](04-music.md).

**Next:** [Network](18-network.md) · **Back:** [The Apps](README.md)

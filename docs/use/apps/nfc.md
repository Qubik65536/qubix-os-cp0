# NFC

| Read a tag | Share |
| --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](../../pictures/nfc.png) | ![Write a tag or share by tap](../../pictures/nfc-share.png) |

Reads notes, web links, contacts, map pins and calendar events from tags. S shares what it read,
to a blank tag or by a tap, and N writes a note of your own. A link opens only after you confirm
it. Tab shows the details of the tag. A tag can also stand for an album in `~/Music`, listed in `cards.txt`
there.

- **Needs** the CC1101 cap, which has the NFC chip.
- **Your password:** setting up the cap [asks for it](../first-steps.md#when-qubix-asks-for-your-password).
- **Tags:** the cap reads and writes NTAG213, 215 and 216. **It hasn't been tried with the cap or a real tag**, only
  with simulated ones.
- **Not yet:** sharing by a tap with the cap, which says `Tap isn't built for this cap yet`, and starting the
  album of a music card. Open it in [Music](music.md).

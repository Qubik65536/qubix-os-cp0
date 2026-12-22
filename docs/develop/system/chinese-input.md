# Chinese input

## Simplified Chinese input

| Search |
| --- |
| ![find EN with the query s](../../pictures/search.png) |

**Built in the kit, Home search and every app that takes text.** Ctrl+Space switches between `EN` and `CN`. Letters
spell a word or a sentence, up to six candidates appear beside the cursor, 1 to 6 or Space choose, Fn+Z/C turn
pages, Enter keeps the letters and Esc cancels first. A word can cover the start of a
longer spelling, and the rest stays open. An apostrophe ends a syllable, as in `xi'an`. Chinese
text draws with a 12-pixel font. The dictionary and the font are
listed in the [README](../../../README.md#licence). [Terminal](../apps/terminal.md#design), and so SSH, and the
[language apps'](../apps/code.md#design) prompts use it too, and so do Editor, Files' forms, Calculator,
Messages, Keyboard's macro form, Infrared's names, the Store, the catalogue's search and
first-time setup. Tested headless.

**Decided and built: the words come from Rime.** Rime (librime) is a library for Chinese input.
It makes whole sentences and learns the user's words, all on the device. Thirty words, phrases
and sentences were typed into each, and the right result came first:

| Dictionary | Right of 30 | Resident memory |
| --- | --- | --- |
| the small one of the kit | 7 | part of each app |
| **Rime with Debian's Luna Pinyin** | 25 | 14 MB at the start, 25 MB after typing |
| Rime with the rime-ice data | 26 | 50 MB at the start, up to 100 MB after typing |

Debian's data is the default: it is one result behind, takes a quarter of the memory and comes
with `apt`. Rime-ice is an addition that the [user prepares](../../use/typing.md). Measured in a
Debian 13 container on an arm64 computer; still to measure on the device.

- One program, `qubix-pinyin`, holds Rime for all apps. It starts when a field switches to `CN`
  and ends after three minutes without a letter of Chinese input, so its memory is only taken
  while someone types Chinese.
- Without Rime, and while its program starts, hangs or fails, the small dictionary goes on. The
  user is told once what to install.
- Rime learns from the words that are chosen, in a folder of the user. A password field has no
  input method, so nothing of a password is shown, sent or learned.

| A sentence | Without Rime, once |
| --- | --- |
| ![A spelling of 55 letters in Editor. The sentence has the first two rows of the popup and five shorter candidates share the third](../../pictures/editor-sentence.png) | ![The notice with the apt command over Editor](../../pictures/pinyin-notice.png) |

A page whose candidates are too wide for two rows of three gives the first a line of its own, or
two, and puts the others one after the other below it. Such a page can hold fewer than six. A
candidate is never cut. A spelling has up to 64 letters; where the line is too narrow for it,
its end shows.

Press **Ctrl+Space** in any Qubix text input to switch directly
between English (`EN`) and offline Simplified Chinese Pinyin (`CN`). Show
the active input language while editing. Keep the cursor, selection and
existing text in place. The interface language stays the same.

| Sketch · English in Files | Sketch · After switching and inserting 世界 |
| --- | --- |
| ![Renaming a folder with the EN indicator and Ctrl+Space hint](../../pictures/sketch-input-en.png) | ![The same field in CN with the name Hello 世界](../../pictures/sketch-input-cn.png) |

Use one input method across the launcher, bundled apps and app kit. This
includes Search, Settings, file names, Editor and its Find and Replace
fields, Messages, NFC, forms and dialogs. In [Terminal](../apps/terminal.md#design) and
[SSH](../apps/network.md#ssh), send committed UTF-8 text to the session. Preserve each
field's validation rules and byte limits.

Only the focused input handles the shortcut. Consume the key press and
its repeats once, without inserting a space or activating an app command.
Outside text entry, keep the usual navigation and shortcuts. Discard
unfinished spelling on focus loss so it cannot enter a different field.

| Sketch · Candidates below the cursor | Sketch · Candidates above the last line |
| --- | --- |
| ![Six numbered choices beside the underlined spelling shijie](../../pictures/sketch-pinyin.png) | ![The popup moves above the cursor on the last line](../../pictures/sketch-pinyin-bottom.png) |

Underline the spelling at the cursor. Show up to six numbered candidates
in two rows of three. Keep the popup inside the screen and above the key
hints. If there is too little room below the line, place it above. Keep
the document in place.

Press `1` through `6` to insert a candidate or Space for the first on the
current page. Use `Fn+Z` and `Fn+C` to change pages. Backspace edits the
spelling. Enter keeps the Latin spelling without submitting the field.
Esc cancels it before leaving Edit. If `Ctrl+Space` is pressed mid-word,
keep the spelling and show how to finish or cancel it before switching.
App shortcuts must leave typed letters alone.

For example, type `A`, press `Ctrl+Space`, type `nihao`, choose `1 你好`,
press `Ctrl+Space` again and type `B`. The result is `A你好B`.
The sketches use a sample dictionary and a host font.

Send committed text separately from key presses. Decode UTF-8 and measure visible
characters instead of bytes. Try a fallback font with Chinese glyphs two cells wide.
Test editing `A你好B`, wrapping and message byte limits. Do not save or suggest passwords.

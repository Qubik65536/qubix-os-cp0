# Writing Documents

This page says how the documents are ordered and written.

## Decisions

These were made on Dec 22, 2026. Before, ten long guides lay in one folder, and one topic was in up to four of them.

| Choice | Why |
| --- | --- |
| Each kind of reader has one folder. | You see only what concerns you. |
| Folders and files have a number in reading order. | A list of files is then a table of contents. |
| A file is named by its title, such as `2-first-steps.md` for First Steps. | You find a page by the words that you know. |
| Each app has a page for users, and one with its design. | There is one place to look. Before, Music was in four files. |
| Each fact has one home, and other pages link to it. | Copies drift apart. |
| A page has up to about 2,500 words. Reference tables may be longer. | A long page hides its answers. |
| The [Glossary](../glossary.md) defines every name. | Three names for one switch made ADB look broken. |
| A page says what was tried on a real device. | A reader must know what to rely on. |

## Sentences and Titles

**Every text is one of two things:**

| Kind | How It Is Written | Where |
| --- | --- | --- |
| A Sentence | It is complete, starts with a capital and ends with a period, as in "Choose a file." | Paragraphs, list items, and table cells that explain something |
| A Name | It is in Title Case and has no period, as in "Folder or File" | Headings, the heads of tables, labels, and names of pages and screens |

- **In Title Case** small words stay small: a, an, the, and, or, of, in, on, to, for, with, from, by, at, as. The first and the last word are always large.
- **One column, one kind.** A column of a table has sentences or names, not both.
- **Code stays as it is.** So do commands, file names and keys. A key is written as on the keyboard, such as **Enter**.
- **Texts of the screen** follow the same rule, and are quoted exactly in the documents. So do the messages of `./qubix` and of the emulator.
- **On the small screen** a status of up to about four words is a name, such as `Not Connected`. Anything longer is a sentence.
- **Units stay small,** as in `5 min` and `12 km`. What other people or programs wrote also stays as it is.

## A Page

1. The first line says what the page is for.
2. Then comes what most readers came for, such as what to press or the command to type. Reasons and details follow.
3. Steps are numbered. Each says what to do, and what you see then.
4. A word that isn't everyday language is explained where it first appears, or links to the [Glossary](../glossary.md).
5. The last line leads to the next page, and back to the page of the folder.

**The page of an app for users** always has the same parts, and leaves out the empty ones. They are a picture, one sentence on what the app
does, Keys, How To with one part for each thing that people want, If It Doesn't Work, Good to Know, and Not Yet. It never mentions our source code, the test
copy or `./qubix`. Where an app works with one that others made, it names that app exactly, with its version, its package and a link to its source.

**The page with the design of an app** has What It Does Now, Decisions as a table of choices and reasons, How It Works with links to the source, Tested,
and Ideas. It leaves out how a decision came about.

## Checks

`dune test` in `scripts/qubix` looks for links that lead nowhere, apps of Qubix OS without a page, and samples that no longer match the source.

**Next:** [Release Checklist](9-release-checklist.md) · **Back:** [Changing Qubix OS](README.md)

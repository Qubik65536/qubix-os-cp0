# Editor

Editor edits text and code. [Source](../../../apps/editor) · [How to Use It](../../1-using-qubix-os/6-apps/02-editor.md)

| View | Edit | Find | Pinyin |
| --- | --- | --- | --- |
| ![The file main.zig is open in View, with line 5 selected.](../../pictures/editor.png) | ![The same line is open in Edit, with the cursor after the semicolon.](../../pictures/editor-edit.png) | ![Find looks for square, and the third of three matches is selected.](../../pictures/editor-find.png) | ![The word nihao is being spelled after the semicolon, with six candidates above the line.](../../pictures/editor-pinyin.png) |

## What It Does Now

- **Colours** mark the parts of Zig, C, C++, Rust, OCaml, Python, shell, Markdown, JSON, TOML and YAML files. The ending of the file name chooses them.
- **Selecting:** Ctrl+M sets a mark, and what lies between it and the cursor is selected. Ctrl+X, Ctrl+C and Ctrl+V cut, copy and paste.
  Without a selection they take the whole line, and pasting puts that above the line of the cursor.
- **Finding** ignores the case of letters unless you type a capital. In Find, Ctrl+H opens Replace, for one match, or with Ctrl+A for all.
- **Line numbers** stand on the left. The bracket at the cursor and its partner are marked.
- **Tabs:** Up to three show, with dots when more files are open. `*` marks a file with changes, and `~` ends a name that is too long.
- **A Chinese character** takes two columns and moves as one. A character that the font doesn't have shows as a box.
- **Pinyin** works in Edit, Find and Replace, and each keeps its own language. The title shows it, such as `Editor / Edit CN`.
  While you spell a word, Esc drops the word first.

- **Saving:** A read-only file isn't replaced, and Editor says why, such as `Can't save notes.md: no permission.`. A file keeps its line ends, also when both kinds are in it; a CR then shows
  as a box. Esc in View warns once about unsaved changes.
- **A file that changed:** If another program wrote the file since Editor opened or saved it, Ctrl+S asks. You can keep both, with your text under a free
  name such as `notes 2.md`, replace the file, or go on editing. If the file was deleted, you can save it again. Saving all files to leave asks about each.
- **Copying:** What the clipboard of all apps refuses, such as text that isn't UTF-8, says `Copied here only` and still pastes in Editor. Text
  from another app gets the line ends of the file, and control characters other than tabs are left out.

**New lines.** Enter keeps the indentation of the line above. After `{`, `(`, `[` or `:` it goes one level deeper. A closing bracket at the
start of a line moves the line back one level, and one undo takes back both.

## Decisions

| Choice | Why |
| --- | --- |
| A file opens in View. Enter goes to Edit, Esc comes back and keeps the changes. | In View the plain keys F X Z C move. In Edit letters type, and Fn with the same keys moves. |
| Saving writes a new file and then renames it. | A save that fails leaves the old file as it was. |
| Before it replaces a file, Editor compares what the disk has with what it last read or wrote. If they differ, it asks, and **Keep Both** is selected. | Enter loses neither text. The time of the file isn't enough, as it can stay the same. |
| After Keep Both you go on in the new file. | Your next save doesn't ask again. |
| Only you can read a draft, and the new file of Keep Both. | The file may be private, and a copy of its text must not be open to others. |
| A save writes only files whose names it has just created. | A file that looks like a leftover may be someone's backup. |
| A held Esc only warns about unsaved changes. A new press discards them, and the hint says so. | The Esc that leaves Edit would otherwise throw work away. |
| A copy of unsaved work, a **draft**, is written 3 seconds after the last change, and at once when Editor leaves the front. | A crash, an empty battery or closing Editor in the [App Switcher](../3-system/04-app-switcher.md) loses little. |
| A second Editor with the same file keeps a draft of its own. An Editor deletes only the draft that it wrote, or that you discarded. The draft of an Editor that still runs is named, but not offered. | Closing one Editor must not lose the work in another. |
| A draft from before the last save of its file is offered too, as an **older draft**. Saving it asks whether to keep both. | Another program may have saved the file, and then the draft is the only copy of your text. |
| What you copy goes to the clipboard of all apps. | You can paste it in [Terminal](03-terminal.md). |

## How It Works

The [README of the app](../../../apps/editor/README.md) says how it works: the text and its undo, saving, drafts, the clipboard and the colours.

## Tested

- It was tested **headless**, without a screen, in both themes, and through the system as the emulator runs it.
- **On the device, on Dec 27, 2026:** Typing, undo, redo and saving worked, with keys from a script and a picture in memory instead of the display.
- The real keys and the look on the real display are still **to try**.

## Ideas

Searching a whole folder, a view of a project, and comparing two versions of a file aren't built, and aren't part of the first release.

**Next:** [Python, OCaml, Rust and Go](22-programming-languages.md) · **Back:** [The Design of the Apps](README.md)

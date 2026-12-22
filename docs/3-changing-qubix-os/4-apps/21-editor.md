# Editor

Edits text and code. [Source](../../../apps/editor) · [how to use it](../../1-using-qubix-os/6-apps/02-editor.md)

| View | Edit | Find | Pinyin |
| --- | --- | --- | --- |
| ![main.zig in View with line 5 selected](../../pictures/editor.png) | ![The same line in Edit with the cursor after the semicolon](../../pictures/editor-edit.png) | ![Find square with the third of three matches selected](../../pictures/editor-find.png) | ![nihao spelled after the semicolon, with six candidates above the line](../../pictures/editor-pinyin.png) |

## What It Does Now

- **Colours** for Zig, C, C++, Rust, OCaml, Python, shell, Markdown, JSON, TOML and YAML. The ending of the file name chooses them.
- **Selecting:** Ctrl+M sets a mark, and what lies between it and the cursor is selected. Ctrl+X, Ctrl+C and Ctrl+V cut, copy and paste.
  Without a selection they take the whole line, and pasting puts that above the line of the cursor.
- **Finding** ignores the case of letters unless you type a capital. In Find, Ctrl+H opens Replace, for one match, or with Ctrl+A for all.
- **Line numbers** stand on the left. The bracket at the cursor and its partner are marked.
- **Tabs:** up to three show, with dots when more files are open. `*` marks a file with changes, and `~` ends a name that is too long.
- **A Chinese character** takes two columns and moves as one. A character that the font doesn't have shows as a box.
- **Pinyin** works in Edit, Find and Replace, and each keeps its own language. The title shows it, such as `editor / edit CN`.
  While you spell a word, Esc drops the word first.

- **Saving:** a read-only file isn't replaced: `no permission`. A file keeps its line ends, also when both kinds are in it; a CR then shows
  as a box. Esc in View warns once about unsaved changes.
- **Copying:** what the clipboard of all apps refuses, such as text that isn't UTF-8, says `copied here only` and still pastes in Editor. Text
  from another app gets the line ends of the file, and control characters other than tabs are left out.

**New lines.** Enter keeps the indentation of the line above. After `{`, `(`, `[` or `:` it goes one level deeper. A closing bracket at the
start of a line moves the line back one level, and one undo takes back both.

## Decisions

| Choice | Why |
| --- | --- |
| A file opens in View. Enter goes to Edit, Esc comes back and keeps the changes. | In View the plain keys F X Z C move. In Edit letters type, and Fn with the same keys moves. |
| Saving writes a new file and then renames it. | A save that fails leaves the old file as it was. |
| A copy of unsaved work, a **draft**, is written 3 seconds after the last change, and at once when Editor leaves the front. | A crash, an empty battery or closing Editor in the [App Switcher](../3-system/04-app-switcher.md) loses little. |
| What you copy goes to the clipboard of all apps. | You can paste it in [Terminal](03-terminal.md). |

## How It Works

| File | What It Does |
| --- | --- |
| [editor.zig](../../../apps/editor/src/editor.zig) | The tabs, the modes and the screen. It draws the text itself, in rows of 16 pixels. |
| [text.zig](../../../apps/editor/src/text.zig) | The text of one file, with up to 1,000 steps of undo. |
| [files.zig](../../../apps/editor/src/files.zig), [drafts.zig](../../../apps/editor/src/drafts.zig) | Reading, saving, and the drafts. A draft is offered only while its file is as it was when the draft was written. |
| [find.zig](../../../apps/editor/src/find.zig), [syntax.zig](../../../apps/editor/src/syntax.zig) | Finding, and the colours. |

`qubix-editor file …` opens each file in a tab. Files starts it like this, with one file.

## Tested

- **Headless**, without a screen, in both themes, and through the system as the emulator runs it.
- **Not tried:** on the device.

## Ideas

Not built, and not part of the first release: searching a whole folder, a view of a project, and comparing two versions of a file.

**Next:** [Python, OCaml, Rust and Go](22-programming-languages.md) · **Back:** [The Design of the Apps](README.md)

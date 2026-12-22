# Editor

## Design

| View | Edit | Find | Pinyin |
| --- | --- | --- | --- |
| ![main.zig in View with line 5 selected](../../pictures/editor.png) | ![The same line in Edit with the cursor after the semicolon](../../pictures/editor-edit.png) | ![Find square with the third of three matches selected](../../pictures/editor-find.png) | ![nihao spelled after the semicolon, with six candidates above the line](../../pictures/editor-pinyin.png) |

**Built: the first version, on the kit's [layout](../system/components.md#layout-and-components).** The `editor` tile on the page of code opens
`notes.md` in the home folder; Files opens any file. Each file on the command line gets a
tab, and Ctrl+Tab switches between them. View and Edit work as described below. Ctrl+S
saves atomically and keeps the original if the save fails. A read-only file isn't replaced:
the save says `no permission`. Files with CRLF line ends keep them, and one with both kinds
keeps each, with a box for the CR. Ctrl+Z and Ctrl+Y undo and redo,
Ctrl+F finds, ignoring case unless the query has a capital, and Ctrl+G jumps to a line. Zig,
C, C++, Rust, OCaml, Python, shell, Markdown, JSON, TOML and YAML are highlighted. Esc in
View warns once about unsaved changes. Files over 256 KiB and binary files are refused.
Ctrl+H in Find replaces one match or, with Ctrl+A, all of them. Ctrl+M sets a mark for a
selection, and Ctrl+X, Ctrl+C and Ctrl+V cut, copy and paste, with the clipboard that all apps
share, as below. The bracket at the cursor and
its partner are highlighted. Unsaved documents are kept as drafts in
`~/.local/state/qubix/editor`, and after a crash Editor offers to recover them; a save that
fails because the disk is full keeps both the file and the draft. Closing Editor in the
[app switcher](../system/app-switcher.md) keeps the drafts too: a draft is written three seconds after
the last change, and at once when Editor leaves the front. Line numbers show on the left,
and a new line starts with the indentation of the line before, also after a blank line;
after `{`, `(`, `[` or `:` it goes one level deeper, and a closing bracket moves its line
back. Ctrl+Space switches Edit, Find and Replace between English and
[Pinyin](../system/chinese-input.md#simplified-chinese-input), so `A你好B` goes into the document as UTF-8. A Chinese
character takes two columns and moves as one; a character the font doesn't have shows as a
box. Tested headless in both themes, and through the system as the emulator runs it; not
yet on the device.

The tile says **editor**. Files open in **View**.
The title and key hints show the current mode.

| Sketch · View | Sketch · Edit | Sketch · Find |
| --- | --- | --- |
| ![View mode with F X Z C for movement and Enter to edit](../../pictures/sketch-editor-view.png) | ![Edit mode with a modified Zig file and a second tab for notes](../../pictures/sketch-editor.png) | ![Find with the second occurrence of square highlighted](../../pictures/sketch-find.png) |

- In View, `F/X` moves up and down and `Z/C` moves left and right. Press
  Enter to edit at the cursor. Esc goes back.
- In Edit, letters type text. Hold Fn with the same four keys to move.
  Esc returns to View and keeps unsaved changes. If a [Pinyin
  composition](../system/chinese-input.md#simplified-chinese-input) is active, Esc cancels it first.
- Open documents from Files. `Ctrl+Tab` switches documents and preserves each
  cursor position and draft. Tab indents in Edit. `Ctrl+S` saves and `Ctrl+F` finds text.
- Select, cut, copy and paste. Undo and redo changes. Find and replace text in the current file.
- Show line numbers, jump to a line, indent automatically and highlight matching brackets.
- Indent automatically. Enter keeps the indentation of the line above. It adds one level,
  the width of a Tab, when the line before the cursor ends in `{`, `(`, `[` or `:`. Spaces
  at the end don't count. Typing `}`, `)` or `]` on a line with only spaces before the cursor
  moves the line back one level, never past column 0, then types the bracket. One undo takes
  back the bracket and its change of indentation. A word spelled in Pinyin never indents:
  its Enter only keeps the letters.
- For example, in a Zig file type `fn main() {` and Enter: the cursor is at column 4. Type
  `return;` and Enter: still column 4. Type `}`: the line is `}` at column 0. In Python,
  Enter after `if x:` indents the next line too.
- Highlight syntax, starting with Zig, C, C++, Rust, OCaml, Python, shell scripts, Markdown,
  JSON, TOML and YAML.
- Warn before discarding edits. Keep the original file intact if a save fails. Recover unsaved
  edits after a crash.

Folder-wide search, a project browser and a view that compares file versions are outside
the first release.

The details of the screens:

- The tabs are the kit's tabs for documents: up to three, around the current one, with page
  dots when more are open. A name too long for its tab ends in `~`, and `*` marks unsaved
  changes.
- The text is Editor's own drawing, in rows of 16 pixels: six in View and Edit, five with
  the field of Find or Go to line, and three in Replace, which shows the query above the
  replacement. The count of matches, or `of 7` for the lines, stands beside the field.
- Messages, the warning about unsaved changes and the question about a draft show as a
  notification over the tabs, and the hint bar shows the keys that answer.
- What Editor cuts or copies goes on the clipboard that all apps share, so it pastes in
  [Terminal](terminal.md#design) too. Without a selection it is the whole line, and pasted in Editor that
  goes above the cursor's line. Text that another app copied goes in at the cursor: its line ends
  become the file's, and control characters other than tabs are left out. What the clipboard
  refuses, such as text that isn't UTF-8, says `copied here only` with the reason, and still
  pastes in Editor.
- In Edit, the word being spelled is underlined at the cursor and the rest of the line moves
  right to make room; the candidates show beside it, above the line when there is no room
  below. Esc cancels the word first, and while a word is spelled no shortcut acts.
- Edit, Find and Replace each keep their own input language, shown in the title, such as
  `editor / edit CN`. Go to line takes digits only and stays in English.

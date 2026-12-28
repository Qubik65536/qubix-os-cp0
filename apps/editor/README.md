# Editor

Editor edits text and code, with up to six files open. [How to Use It](../../docs/1-using-qubix-os/6-apps/02-editor.md) · [Design](../../docs/3-changing-qubix-os/4-apps/21-editor.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It opens the files that the arguments name. |
| [editor.zig](src/editor.zig) | It has the documents, the modes, the keys and the drawing. |
| [text.zig](src/text.zig) | It has the text of one document, its lines and columns, and undo. |
| [files.zig](src/files.zig) | It loads and saves a file. |
| [drafts.zig](src/drafts.zig) | It keeps copies of unsaved work. |
| [find.zig](src/find.zig) | It finds and counts matches. |
| [syntax.zig](src/syntax.zig) | It finds the words, strings and comments of a line, for the colours, and the partner of a bracket. |

## How It Works

`qubix-editor [file …]` opens each file in a tab, as Files does with one. Without a file it opens `notes.md` in the home folder, which exists only once it is saved.

1. `files.zig` reads the whole file into the buffer of a document.
2. A key goes to the mode: View, Edit, Find, Replace or Go to Line. In Edit, letters go through the input method of the kit first, for Pinyin.
3. Each change goes through `text.zig`, which moves the bytes and records the step for undo.
4. The view draws the lines in sight, in rows of 16 pixels. `syntax.zig` gives each part its colour role.

### Text and Undo

The text is one flat array of bytes in **UTF-8**, where a character takes one to four bytes. Inserting moves what comes after it, which is quick at this size. A tab shows up to the next multiple of 4 columns, the Tab key inserts four spaces, and a Chinese character takes 2 columns.

A step of undo has the place, the removed bytes, the inserted bytes and the cursor. Typed letters next to each other become one step, up to a space, a new line or a move of the cursor. Replacing all matches is one step too.

### Loading and Saving

A file whose lines all end in CR and LF, as on Windows, has only LF in memory and gets the CRs back when it is saved. A file with both kinds is kept as it is.

Saving never writes into the old file:

1. The path is resolved, so a link stays a link and its target is saved. The target must be writable.
2. The text goes into a new file beside it, with the permissions of the old one. Its name is `.qubix-editor-<number>.new`, with a random number, and it is created only if nothing has that name. So no other file is touched.
3. `fsync` waits until the disk has it.
4. The file on the disk is read once more. If it isn't as Editor last read or wrote it, the new file goes and Editor asks.
5. A rename puts it in the place of the old file, in one step.

The new file gets the permissions of the old one, and a file that wasn't there before gets the usual ones. Only you can read a draft or a copy beside the file, as the file may be private (`0600`).

To notice a change, Editor keeps the size and a **hash** of the file, a short number made from its content. The time alone would miss a change, as a copy can keep the old time. For a copy beside the file, and where there was no file, the rename refuses to replace one.

### Drafts

A **draft** is a copy of unsaved work. It is written 3 seconds after the last change, and at once when Editor leaves the front. Its file starts with a header: the line `qubix editor draft`, the path of the document, and the time and size that the file had. It also has the size and the hash that Editor knew, so that saving a recovered draft still notices a change from before the crash. When the document is opened again, the draft is offered. If the file has another time or size by then, the question calls it an older draft, and saving it asks before it replaces the file. Saving, discarding and quitting delete a draft. One with the same text as the file goes at the next start.

Two Editors can have the same file open, for example one that Files opened. Each keeps a draft of its own, up to nine for a file, and the names of the others end in `-2` to `-9`. A draft stays **locked** while its Editor runs, and Linux gives the lock back when the program ends, however it does. So another Editor doesn't offer that draft, and only says that there are unsaved changes. No draft is ever written over by another Editor, also after the file was saved.

An Editor notes the content of the draft that it wrote or asked about, and deletes or replaces only that version. When it leaves the front, it looks whether the draft is still there, and writes it again if not. Of several drafts the one that was written last is offered first. Esc goes on to the next one, and after Enter the message counts those that are left. If a draft can't be written, Editor says so and tries again every 3 seconds, and when it leaves the front.

### The Clipboard

What is copied goes to the clipboard of all apps, a file that the kit manages, and into a buffer of Editor. The clipboard takes only UTF-8, up to 256 KB. What it refuses can still be pasted in Editor. For that case Editor keeps a hash of what the clipboard held at that moment. Once the hash differs, another app has copied something newer, and that is pasted.

### Colours

The ending of the name, or a first line such as `#!/bin/sh`, chooses the language. The program reads line by line and carries only what crosses lines: a comment, a long string or a code block. It starts at the top of the file for each frame. The partner of a bracket is found by counting, also through strings and comments.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.local/state/qubix/editor/<hash>.draft` | It is a draft. The name is a hash of the document's full path. That of a second Editor is `<hash>-2.draft`. |
| `$XDG_RUNTIME_DIR/qubix/clipboard` | It is the clipboard of all apps. |
| `QUBIX_HOME` | It gives another home folder, also for the drafts. |
| `XDG_STATE_HOME` | It gives another folder than `~/.local/state`. |
| `QUBIX_EXAMPLE` | The tour of Qubix OS sets it to `editor-find`, and the app opens two sample documents. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Open Files | 6 | Each has buffers of a fixed size. |
| Size of a File | 256 KB | The whole file is in memory and moves with each key. |
| Undo | 1,000 Steps, 512 KB | It holds one change of the largest file. The oldest steps go first. |
| Search Text | 40 Bytes | It must fit in the field. |
| Kept Indentation | 128 Bytes | A new line copies it. |

## When Something Fails

- A file that is too large, has NUL bytes, or is a folder or a device is refused. The tab says why, and it cannot be edited.
- A save that fails, such as on a full disk, leaves the old file and the changes in memory. The message names the reason.
- If another program changed or deleted the file, nothing is written before you choose. Saving all files to leave asks about each of them.
- A power cut in the middle of a save can leave a `.qubix-editor-<number>.new` file. Editor never deletes it.
- After a crash or a power cut the draft is offered at the next start. If the file itself can't be opened then, Editor says that the draft is kept.

## Run and Test

From the folder of the repository, with a home folder for the test:

```sh
zig build
mkdir -p /tmp/qubix-home
cd emulator
QUBIX_HOME=/tmp/qubix-home cargo run -- ../zig-out/bin/qubix-editor
```

```sh
./qubix test editor
```

The unit tests work in temporary folders, simulate a full disk, and press random keys, after which undo must bring back the first text. Then the built app starts without a screen in a temporary folder. There `QUBIX_CLOCK=manual` lets time pass only with lines such as `tick 3000`, so the draft is written at a known moment.

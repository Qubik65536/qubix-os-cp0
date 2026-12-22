# Editor

![A small program in Edit, with the cursor after the semicolon in line 5](../../pictures/editor-edit.png)

Editor writes notes and changes text files. It colours program code.

It has two sides. **View** is for reading: the letters F X Z C move. **Edit** is for typing.

## Keys

| Key in View | What It Does |
| --- | --- |
| **F X Z C** | Move |
| **Enter** | Start Typing |
| **Esc** | Leave Editor |

| Key in Edit | What It Does |
| --- | --- |
| **Fn+F X Z C** | Move |
| **Esc** | Back to View. |
| **Tab** | Move the text in by four spaces. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |

| Key in Both | What It Does |
| --- | --- |
| **Ctrl+S** | Save |
| **Ctrl+Z** · **Ctrl+Y** | Undo · Redo |
| **Ctrl+C** · **Ctrl+X** · **Ctrl+V** | Copy · cut · paste. Copy and cut take the whole line, or what you selected. |
| **Ctrl+M** | Start to select: set a mark, then move. Ctrl+M again ends it. |
| **Ctrl+F** | Find |
| **Ctrl+G** | Go to a line by its number. |
| **Ctrl+Tab** | The next open file. |
| **Fn+L** · **Fn+M** | A page up · a page down. |

## How To

### Write a Note

1. Open Editor. Your note `notes.md` opens. The first time it is empty.
2. Press **Enter** and type.
3. Press **Ctrl+S** to save.
4. Press **Esc** for View, and **Esc** again to leave.

### Open Another File

Select it in [Files](01-files.md) and press **Enter**. The names of the open files stand at the top.

### Find and Replace

![Find square: two matches in view, 3 of 3](../../pictures/editor-find.png)

1. Press **Ctrl+F** and type what you look for.
2. Press **Enter** for the next place. The numbers say where you are, such as `3 / 3`.
3. To replace, press **Ctrl+H** and type the new text. **Enter** replaces this one, **Fn+X** skips it, and **Ctrl+A**
   replaces all.
4. Press **Esc** to go back.

### Leave with Unsaved Changes

Editor says `Unsaved changes`. **Ctrl+S** saves everything and leaves. **Esc** leaves without saving, and the changes are
lost.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| Letters Move the Cursor | You are in View. Press Enter. |
| `Unsaved draft of` And a Name | Editor closed before you saved. **Enter** brings your text back, and Esc throws it away. |
| `It is larger than 256 KiB.` | The file is too large for Editor. |
| `It has NUL bytes, so it isn't text.` | Editor opens only text, not pictures or songs. |
| `6 files are open already` | Leave Editor and open the file again. |

## Good to Know

- **Files:** the tile opens `~/notes.md`. Unsaved work is kept in `~/.local/state/qubix/editor`, about three seconds after
  your last change.
- **Limits:** text files up to 256 KiB, and six open files.
- **Colours** for Zig, C, C++, Rust, OCaml, Python, shell scripts, Markdown, JSON, TOML and YAML.

**Next:** [Calculator](03-calculator.md) · **Back:** [The Apps](README.md)

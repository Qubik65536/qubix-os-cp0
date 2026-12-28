# Editor

![Edit shows a small program, with the cursor after the semicolon in line 5.](../../pictures/editor-edit.png)

Editor writes notes and changes text files. It colours program code.

It has two sides. **View** is for reading: the letters F X Z C move. **Edit** is for typing.

## Keys

| Key in View | What It Does |
| --- | --- |
| **F X Z C** | Move the cursor. |
| **Enter** | Start typing. |
| **Esc** | Leave Editor. |

| Key in Edit | What It Does |
| --- | --- |
| **Fn+F X Z C** | Move the cursor. |
| **Esc** | Go back to View. |
| **Tab** | Move the text in by four spaces. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |

| Key in Both | What It Does |
| --- | --- |
| **Ctrl+S** | Save the file. |
| **Ctrl+Z** · **Ctrl+Y** | Undo or redo. |
| **Ctrl+C** · **Ctrl+X** · **Ctrl+V** | Copy, cut or paste. Copy and cut take the whole line, or what you selected. |
| **Ctrl+M** | Start to select. Set a mark, then move. Ctrl+M again ends it. |
| **Ctrl+F** | Find text. |
| **Ctrl+G** | Go to a line by its number. |
| **Ctrl+Tab** | Go to the next open file. |
| **Fn+L** · **Fn+M** | Go a page up or down. |

## How To

### Write a Note

1. Open Editor. Your note `notes.md` opens. The first time it is empty.
2. Press **Enter** and type.
3. Press **Ctrl+S** to save.
4. Press **Esc** for View, and **Esc** again to leave.

### Open Another File

Select it in [Files](01-files.md) and press **Enter**. The names of the open files stand at the top.

### Find and Replace

![The search for square has two matches in view, and stands at 3 of 3.](../../pictures/editor-find.png)

1. Press **Ctrl+F** and type what you look for.
2. Press **Enter** for the next place. The numbers say where you are, such as `3 / 3`.
3. To replace, press **Ctrl+H** and type the new text. **Enter** replaces this one, **Fn+X** skips it, and **Ctrl+A**
   replaces all.
4. Press **Esc** to go back.

### Leave with Unsaved Changes

Editor says `Unsaved Changes`. **Ctrl+S** saves everything and leaves. **Esc** leaves without saving, and the changes are
lost.

### Save a File That Changed Meanwhile

Editor notices when another program wrote the file since you opened it, and asks when you save:

- **Keep Both** saves your text beside it, for example as `notes 2.md`. You go on in that file. Other users can't read it.
- **Replace It with Mine** throws the other version away.
- **Go On Editing** saves nothing yet. Esc does the same.

If the file was deleted, **Save It Again** writes it.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| Letters move the cursor. | You are in View. Press Enter. |
| You see `Unsaved Draft of` and a name. | Editor closed before you saved. **Enter** brings your text back, and Esc throws it away. |
| You see `Older Draft of` and a name. | The same, but the file was saved after that. **Enter** brings the older text back, and Ctrl+S then lets you keep both. Esc throws it away. |
| `Another Editor has unsaved changes.` | The file is open in a second Editor too. Go there with [Fn+Tab](../3-home-screen.md#switch-between-apps), and save. |
| `Recovered. 1 more for the next start.` | There were several drafts. Save this one, then open the file again. |
| `An unsaved draft of it is kept.` | The file can't be opened now, but your unsaved text is safe. It is offered when the file opens again. |
| `It is larger than 256 KiB.` | The file is too large for Editor. |
| `It has NUL bytes, so it isn't text.` | Editor opens only text, not pictures or songs. |
| `6 files are open already.` | Leave Editor and open the file again. |

## Good to Know

- **Files:** The tile opens `~/notes.md`. Unsaved work is kept in `~/.local/state/qubix/editor`, about three seconds after
  your last change.
- **Limits:** Editor opens text files up to 256 KiB, and up to six at once.
- **Colours:** Editor colours Zig, C, C++, Rust, OCaml, Python, shell scripts, Markdown, JSON, TOML and YAML.

**Next:** [Calculator](03-calculator.md) · **Back:** [The Apps](README.md)

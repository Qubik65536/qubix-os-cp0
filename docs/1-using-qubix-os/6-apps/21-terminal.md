# Terminal

![A list of files has left the screen, and the title says Back 7/8.](../../pictures/terminal-scroll.png)

Terminal is the command line of the device: you type a command, and Linux carries it out. Some pages of this guide ask you to
type something here.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Run what you typed. |
| **Fn+F** | Bring back an earlier command. |
| **Ctrl+C** | Stop the command that runs. |
| **Fn+L** · **Fn+M** | Scroll back or forward. |
| **Fn+Alt+L** · **Fn+Alt+M** | Scroll by a whole screen. In a program that uses a mouse, turn its wheel. |
| **Fn+6** (F6) | Switch between 40 and 80 columns. |
| **Fn+4** · **Fn+5** (F4, F5) | Look left or right at 80 columns. |
| **Ctrl+V** | [Paste](../4-typing.md#copy-and-paste) what you copied. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |
| **Esc**, Tapped | Go back to the newest line, if you scrolled. Otherwise, the program gets the key. |
| **Esc**, Held | Go Home. Terminal stays open. |

These send a key to the program that Terminal would keep for itself:

| Key | What the Program Gets |
| --- | --- |
| **Fn+Ctrl+V** · **Fn+Ctrl+Space** | Ctrl+V · Ctrl+Space |
| **Ctrl+F4** to **Ctrl+F6** | F4 to F6 |

## How To

### Run a Command

1. Type it, such as `ls`, which lists the files of the folder.
2. Press **Enter**.
3. A command that starts with `sudo` runs with the rights of the administrator, so it can change or delete anything. Check it
   first. It may ask for your password. Nothing shows while you type that. Press **Enter**.

### Read Wide Output

Lines are cut into pieces at 40 columns. Press **Fn+6** for 80. You then see one half, and **Fn+4** and **Fn+5** move it.

### Close Terminal

Type `exit` and press **Enter**. If you hold Esc instead, your command goes on while you use another app.

### Use the Fish Shell

A shell is the program that reads your commands. **Fish** suggests how a command could go on. Qubix OS has a look for it.

1. Type `sudo apt install fish`.
2. In [Editor](02-editor.md) write the line `profile fish` into `~/.config/qubix/terminal.conf`.
3. Close Terminal and open it again. **Fn+C** takes a suggestion, and **Tab** lists what fits.

The program `starship` makes a richer prompt. If it is installed, Terminal uses it, with Fish and without.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `command not found` | The word is misspelled, or its program isn't installed. |
| Esc doesn't leave Terminal. | Hold it for three seconds, or type `exit`. |
| A program is cut off at the right. | Press Fn+6 for 80 columns. |
| `fish isn't installed, so bash runs.` | Install it, as in [Use the Fish Shell](#use-the-fish-shell). In place of `bash` you see the name of your own shell. |
| `fish can't be set up, so bash runs.` | Fish is there, but Terminal can't write its files. The disk may be full. Delete files you don't need in [Files](01-files.md). |

Another app may open Terminal for one command, such as SSH. When the command has ended, any key closes it.

## Good to Know

**Size:** Terminal shows 8 lines of 40 or 80 characters.

**Next:** [Python, OCaml, Rust and Go](22-programming-languages.md) · **Back:** [The Apps](README.md)

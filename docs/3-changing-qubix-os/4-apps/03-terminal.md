# Terminal

Terminal runs your Linux shell on the device. [Source](../../../apps/terminal) · [How to Use It](../../1-using-qubix-os/6-apps/21-terminal.md)

| 40 Columns | Columns 26 to 65 of 80 | Looking Back | Pinyin |
| --- | --- | --- | --- |
| ![Two-line prompts show qubix@cp0 and ~/term as blocks above each $. The commands are stty size, a failed cat with a status block of 1, and a pipeline that is being typed.](../../pictures/terminal.png) | ![The table of mix.txt is panned, and the pan bar is below it.](../../pictures/terminal-wide.png) | ![A list of files has left the screen. The title says back 7/8, and the hints are for Fn+L and M and for Esc.](../../pictures/terminal-scroll.png) | ![After echo 你好, shijie is being spelled, with six candidates below it.](../../pictures/terminal-pinyin.png) |

## What It Does Now

- It runs the shell that `SHELL` names, in the home folder. If that program can't run, `/bin/sh` runs, and a line above it says so. Terminal quits when the shell ends.
- Other apps run a command in it, such as `ssh`. When the command ends, its screen stays until a key.
- **80 columns** have the same font size. F4 and F5 move the view by five columns, and the title shows which ones you see.
- **Looking back** goes through the last 500 lines. The title says how far back you are, such as `back 7/120`. New output doesn't move the view. A key for the shell brings
  you back and is typed. `clear` empties what is kept, and Ctrl+L keeps it.
- **In `vi` and `less`** Fn+L and Fn+M go to the program. In a pager that stays on the normal screen, as `git log` starts `less`, Space and B turn the pages.
- **Chinese** takes two columns for a character. Emoji take two as well and show as `?`. The program gets a word only when you have chosen it. Fn+Ctrl+Space sends Ctrl+Space itself.
- **The title** has the folder, the columns and the language, such as `~/term 40 CN`, or the title that a program sets. A long folder keeps its end.
- **The bell** is a line under the title.

## Decisions

| Choice | Why |
| --- | --- |
| It starts at 40 columns, with long lines wrapped. F6 changes to 80 without a new start of the shell. | 40 columns fit the screen at the size of the font. |
| A tap of Esc and Tab go to the program, and F4 to F6 with Ctrl. | A program must be able to get every key. |
| Alt+PgUp and Alt+PgDn turn the mouse wheel in a program that asks for the mouse. Otherwise they look back by a whole page (Dec 20, 2026). | The device has no mouse. |
| It goes on behind other apps. | Running jobs go on. |

**Paste and Copy** (Dec 21, 2026):

| Choice | Why |
| --- | --- |
| Ctrl+V pastes from the clipboard that all apps share. Control characters other than tabs are left out. | A line copied in [Editor](21-editor.md) runs here. |
| A program that asks for **bracketed paste**, as bash and `vi` do, gets marks around the text. | It knows then that nobody typed it. Bash waits for Enter before it runs any of it. |
| The mark for the end is taken out of the text itself. | A paste can't end early and run as typed commands. |
| A long paste goes in parts, and the next keys go after it. Ctrl+C drops the rest. Another long one is refused meanwhile: `the last paste isn't done yet`. | A program that reads slowly doesn't stop the app. |
| A program can copy to the clipboard, with the escape sequence OSC 52 and up to 256 KiB, but never read it. | A program on another computer, over [SSH](04-network-ssh-and-tailscale.md#ssh), can do this too. |

**The prompt** has two lines (Dec 21, 2026):

| Choice | Why |
| --- | --- |
| Line 1 is a strip of blocks. It has `user@host` and the folder. When they apply, it also has a Python environment, the number of background jobs, and the exit status of a command that failed. | The facts stay on the screen. |
| Line 2 is `$ `, or `# ` for root, and the command. | The command has 38 of the 40 columns. |

When line 1 is too long, `user@host` goes first, and then the folder keeps its end. There is no git branch. Bash, Fish and [starship](https://starship.rs) look the same. Your own files, such as
`~/.bashrc`, are read and never changed.

**Colours** of programs become colours of the theme:

| The Program's Colour | The Role in the Theme |
| --- | --- |
| Red, Yellow, Magenta | Highlight |
| Green, Cyan | Icon |
| Blue | Main |
| Bright Black | Wallpaper |
| White | Name |
| Black | The Background |

| Choice | Why |
| --- | --- |
| Normal text on a coloured background has a contrast of at least 4.5 in both themes. | It stays readable. |
| Text that would get the colour of its background, such as yellow on red, gets the colour of normal text there. | It would be invisible. |
| Where two background colours meet, one pixel stays empty. | Blocks side by side read as separate blocks. |

### Optional Fish Profile

![After a failed cat, Fish suggests git log in a dimmed colour.](../../pictures/terminal-fish.png)

A line `profile fish` in `~/.config/qubix/terminal.conf` starts [Fish](https://fishshell.com) with a configuration of Terminal's own, with the same prompt and the colours of the theme. Right
accepts a suggestion, and Tab completes. Without Fish, Terminal says so once and starts the usual shell.

| Choice | Why |
| --- | --- |
| The profile lives only in Terminal. | Your own Fish configuration and your login shell stay as they are. |

## How It Works

The shell runs on a **pseudoterminal**. It is Linux's stand-in for a terminal, so programs behave as on a real one.

| File | What It Does |
| --- | --- |
| [terminal.zig](../../../apps/terminal/src/terminal.zig) | It has the screen, the view and the keys. |
| [grid.zig](../../../apps/terminal/src/grid.zig) | It turns the output of programs into characters and colours. It knows the escape sequences of `xterm` that shells, `less`, `top` and `vi` use. |
| [keys.zig](../../../apps/terminal/src/keys.zig) | It turns keys, pastes and the wheel into bytes. |
| [pty.zig](../../../apps/terminal/src/pty.zig) | It has the pseudoterminal and starts the shell. |
| [profile.zig](../../../apps/terminal/src/profile.zig), [qubix.fish](../../../apps/terminal/src/qubix.fish) | They make the Fish profile. |
| [qubix.bash](../../../apps/terminal/src/qubix.bash) | It is the start file for bash. It reads your `~/.bashrc`, then sets `PROMPT_COMMAND`, which builds the prompt for the width each time. It keeps a command that you have there. |
| [starship.toml](../../../apps/terminal/src/starship.toml) | It has the settings for starship, when that is installed. |

- Terminal writes the last two to `~/.local/state/qubix/terminal` at each start.
- With **starship**, ten common languages have blocks of their own, with ASCII symbols, as the font draws ASCII. It cuts a folder by its number of names, not by the width, and keeps `user@host`.
- **Zsh** gets the prompt only in `PS1`, which its own start files may replace. It can't drop a block or see a virtual environment, so line 1 is cut at its start.
- **Other shells** show the whole folder above `$`.

## Tested

- It was tested **headless**, without a screen, on macOS and Linux and in a Linux container for arm64: shells, `less`, the wheel, both kinds of paste, a program that reads 256 KiB late, and Chinese. The prompt was tested
  on macOS with bash 3.2, Fish 4.9 and starship 1.27.
- **On the device, on Dec 21, 2026,** these were tried: bash, looking back with `less` and `top`, and the prompt in bash, zsh and starship.
- Paste and copying with OSC 52 **haven't been tried there**.

**Next:** [Network, SSH and Tailscale](04-network-ssh-and-tailscale.md) · **Back:** [The Design of the Apps](README.md)

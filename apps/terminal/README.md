# Terminal

Terminal runs a Linux shell, or one command for another app, and draws what it writes. [How to Use It](../../docs/1-using-qubix-os/6-apps/21-terminal.md) ·
[Design and Decisions](../../docs/3-changing-qubix-os/4-apps/03-terminal.md)

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It reads the arguments and starts the app. |
| [src/pty.zig](src/pty.zig) | It opens the pseudoterminal, and starts and ends the program. |
| [src/grid.zig](src/grid.zig) | It turns the output of the program into a grid of characters. |
| [src/keys.zig](src/keys.zig) | It turns keys, pastes and the mouse wheel into bytes. |
| [src/terminal.zig](src/terminal.zig) | It has the screen, the view and the ticks. |
| [src/profile.zig](src/profile.zig) | It chooses the shell and writes its start files. |
| [src/qubix.bash](src/qubix.bash), [src/qubix.fish](src/qubix.fish), [src/starship.toml](src/starship.toml) | They draw the prompt. |

## How It Works

The program runs on a **pseudoterminal** (PTY). This is a pair of devices that Linux gives in place of a real terminal: the program has one end, and Terminal the other.

```text
key    -> keys.zig -> outbox -> PTY -> shell
screen <- terminal.zig <- grid.zig <- PTY <- shell
```

### Starting a Program

| Arguments | What Runs |
| --- | --- |
| None | The shell in `SHELL` runs with `-i`, so it is interactive but no login shell. |
| One | `/bin/sh -c` runs it as a command line. Other apps open Terminal this way. |
| Several | They are a program and its arguments, and are passed on unchanged. |

On Linux Terminal opens `/dev/ptmx` and calls `fork`. The child makes the other end its controlling terminal, goes to the home folder and calls `execve`. `TERM` is `xterm`. `QUBIX_FRAMEBUFFER`,
`QUBIX_CLOCK`, `COLUMNS` and `LINES` are taken out of the environment. In the emulator `QUBIX_HARDWARE=none` takes their place, so that an app started from the shell still knows that it isn't on the device.

### Reading and Drawing

There is one thread. It looks for output every 30 ms while something happens, and every 200 ms after 2 quiet seconds. It reads 4 KiB at a time. After the first output it waits 1 ms for more, up to 64 times a
tick, so long output is fast.

[grid.zig](src/grid.zig) is a state machine for the **escape sequences** of `xterm`, which are commands in the output that start with the byte ESC. It knows:

- moving the cursor, erasing, inserting, deleting and scroll regions,
- colours and styles. The 256 colours and true colours become the nearest of 16, and those take [colours of the theme](../../docs/3-changing-qubix-os/4-apps/03-terminal.md#decisions),
- the alternate screen, which full-screen programs use, and the line drawing of ncurses,
- the modes for cursor keys, line wrap, the mouse and bracketed paste,
- questions for the cursor position and the kind of terminal,
- the title (OSC 0 and 2) and copying (OSC 52).

Other sequences have no effect. The output is UTF-8. A character takes 0, 1 or 2 cells, as in Unicode's East Asian Width. The font has ASCII and Chinese, so lines of
boxes are drawn as `-`, `|` and `+`, and unknown characters as `?`.

F6 changes the size of the PTY between 40 and 80 columns. The kernel tells the program with the signal `SIGWINCH`.

### Keys, Paste and Copy

- **Keys** become the bytes that `xterm` sends. The input method for Chinese has each key first, and sends a word only when it is chosen.
- **The outbox** keeps what the program has not read yet, so a slow one never blocks the app.
- **Ctrl+V** reads the [clipboard of all apps](../../docs/3-changing-qubix-os/3-system/15-how-apps-run.md#the-clipboard). Control characters other than tabs and line ends are taken out. In **bracketed paste** the text goes between `ESC [200~` and
  `ESC [201~`, and these marks are taken out of the text itself. Otherwise each line ends as with Enter.
- **OSC 52** brings a text in Base64, which goes to the clipboard. A program that asks for the clipboard gets no answer.

### The Prompt

| Shell | How It Gets the Prompt |
| --- | --- |
| Bash | It starts with `--rcfile`. That file reads `~/.bashrc`, and then builds the prompt in `PROMPT_COMMAND`, before each command. |
| Fish | With `profile fish` it starts with `--init-command` and a configuration folder of its own. Programs in it get back the user's `XDG_CONFIG_HOME`. |
| Zsh | It gets `PS1`, which its start files may replace. It cannot leave out a block or show a Python environment, so line 1 is cut at its start. |
| Others | They get a plain `PS1` with the whole folder. |

With **starship** installed, bash and the Fish profile use its preset. It has blocks for ten languages, cuts a folder by its number of names and not by the width, and always keeps `user@host`.

### Ending

- **The shell:** Terminal quits with it.
- **A command:** Its screen stays, with a line such as `[Exited 0] Press a key.` Output of programs that it left running is read for another 500 ms.
- **Closing Terminal** sends `SIGHUP` to the program.

In the background everything goes on.

## Files and Settings

| Name | What It Is For |
| --- | --- |
| `~/.config/qubix/terminal.conf` | It has the line `profile fish` or `profile shell`. Of a longer file only the lines count that are whole within the first 1,024 bytes. |
| `~/.config/qubix/terminal/` | It is the configuration folder of the Fish profile. |
| `~/.local/state/qubix/terminal/bashrc`, `starship.toml` | Terminal writes them at each start with bash, and the second also with Fish. |
| `$XDG_RUNTIME_DIR/qubix/clipboard` | It is the clipboard. |
| `SHELL` | It names the shell. |
| `QUBIX_HOME` | It names another folder to start in, and to keep these files in. |

## Limits

| Limit | Reason |
| --- | --- |
| The screen has 8 rows, and 40 or 80 columns. | 40 columns fill the screen at the size of the font. |
| 500 lines are kept to look back at. | The memory is fixed. |
| A paste or a copy has up to 256 KiB. | This is the size of the clipboard. |

## When Something Fails

- **The shell in `SHELL` cannot run:** `/bin/sh` runs, and a line above it says so. Without Fish, the usual shell runs.
- **A command closes its terminal but goes on:** It gets `SIGHUP` after 2 seconds.
- **The start file cannot be written:** Bash runs with a plainer prompt.
- **The clipboard cannot be used:** A message says why until the next key.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test terminal` | It runs the tests, and then the app twice without a screen. |
| `zig build`, then `cd emulator && cargo run -- ../zig-out/bin/qubix-terminal` | It opens your own shell in the emulator. |

The tests run real programs on a PTY. Those for Fish and starship are skipped when these are not installed. Others send random bytes and keys.

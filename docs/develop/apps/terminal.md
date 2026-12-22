# Terminal

## Design

| 40 columns | Columns 26 to 65 of 80 | Pinyin |
| --- | --- | --- |
| ![Two-line prompts: qubix@cp0 and ~/term as blocks above each $, stty size, a failed cat with a status block of 1, and a pipeline being typed](../../pictures/terminal.png) | ![The panned mix.txt table with the pan bar below](../../pictures/terminal-wide.png) | ![echo 你好 with shijie being spelled and six candidates below it](../../pictures/terminal-pinyin.png) |

**Built: the first version.** The `terminal` tile runs `$SHELL` (else `/bin/sh`) on a
pseudoterminal in the home folder, with `TERM=xterm`. F6 switches between 40 columns with
wrapping and 80 columns, and F4 and F5 pan by five columns; the program is told the new
size. Ctrl+F4, Ctrl+F5 and Ctrl+F6 send those keys to the program instead. The other keys, a
tap of Esc and Ctrl+letters go to the program. Terminal keeps running in the background, so
jobs go on while another app is in front. The screen handles the escape sequences that
shells, `less`, `top` and `vi` use, and maps their colours to theme roles, as below. PgUp
and PgDn look back through 500 lines, as below. Shift+Tab goes to the program as back tab.
When `SHELL` names a program that can't run, `/bin/sh` runs with a prompt of its own and a
line above it says so. Terminal quits when the shell ends. Tested headless on macOS and
Linux, with the device build in an arm64 Linux container, and with bash on the device. While
a program asks for mouse reports, Alt+PgUp and Alt+PgDn turn its mouse wheel, as below. Tests
drive such programs through the pseudoterminal.

| Looking back |
| --- |
| ![A list of files that has left the screen, titled back 7/8, with hints for Fn+L and M and for Esc](../../pictures/terminal-scroll.png) |

**Built (Dec 21, 2026): looking back.** Once a line has left the screen, the hint bar names
`fn+l scroll`. PgUp and PgDn, which are Fn+L and Fn+M on the device, then move the view by a
page less one row. The title says how far back it is, as in `back 7/120`: 7 lines of the 120
kept. New output doesn't move the view. Esc returns to the newest line and does only that; a
key for the shell returns too, and is typed. A finished command's output scrolls the same
way before a key closes it. On the alternate screen, where `vi` and `less` run, both keys
are the program's, and the hint bar names only F6. A pager that stays on the main screen, as
`git log` starts `less`, doesn't get them: there Space and B turn its pages. Lines go into
the scrollback at 40 and 80 columns and after F6. `clear` empties it, as in xterm, and
Ctrl+L keeps it. Tested headless, with bash and `less` on macOS, and on the device on Dec 21, 2026, with `less` and `top` too.

**Decided (Dec 20, 2026): Alt+PgUp and Alt+PgDn are the wheel.** The device has no mouse.
When a program asks for mouse reports (modes 1000, 1002 or 1003), such as `less` or `vi`
with the mouse on, Alt+PgUp sends a wheel turn up and Alt+PgDn one down, at the cursor's
cell. The report is in the SGR form when the program asks for it (mode 1006), else in
xterm's first form. When the program stops asking, the keys look back through the
scrollback again, a whole page at a time.

**Built (Dec 21, 2026): paste.** Ctrl+V pastes the text of the clipboard that all apps share,
such as a line copied in [Editor](editor.md#design). Each line end goes to the program as Enter does
(CR), so a pasted line runs in the shell, and control characters other than tabs are left out.
A program that asks for bracketed paste (mode 2004), as bash and `vi` do, gets the text between
`ESC[200~` and `ESC[201~` instead, with its line ends unchanged: it knows then that the text
wasn't typed, and bash waits for Enter before it runs any of it. An `ESC[201~` inside the text is
taken out, so a paste can't end early and run as typed commands. A program that reads slowly
gets a long paste in parts, without a pause in the app, and the next keys go after it. Ctrl+C
drops what it hasn't taken yet. While a
long one waits, another that doesn't fit is refused: `the last paste isn't done yet`. An empty
clipboard, or one that can't be read, says so in a notification until the next key. Fn+Ctrl+V
sends Ctrl+V itself to the program.

A program copies to the clipboard with the escape sequence OSC 52, also one on another computer
over [SSH](network.md#ssh), up to the clipboard's 256 KiB. It can never read the clipboard: a request for
its text gets no answer. Tested headless on macOS and in an arm64 Linux container with programs
that ask for both kinds of paste and one that reads all 256 KiB late; not yet on the device.

**Built: Chinese.** Wide characters, such as Chinese, take two cells and draw with the
Chinese font. Emoji take two cells as well, as programs count them, and show as `?`.
Ctrl+Space switches the [input method](../system/chinese-input.md#simplified-chinese-input) between `EN` and `CN`, and
the title shows which, after the columns: `~/term 40 CN`. A word being spelled shows
underlined at the cursor with six candidates; the program sees none of it until a candidate
is chosen, and then gets the text as UTF-8. Esc drops the word first; the next Esc goes to
the program. Fn+Ctrl+Space sends Ctrl+Space itself to the program. A word half spelled is
dropped when Terminal leaves the front. The title has the kit's `title_room` of 22 cells:
the kit cuts a long title and keeps the columns and the language whole after it. A folder
keeps its end, so `~/projects/qubix/apps/terminal` shows as `...apps/terminal 40 EN`; a
program's own title, such as `vim notes.md`, keeps its start and ends in `~`. The bell is a
line in the highlight colour under the title bar. [SSH](network.md#ssh) sessions run in Terminal, so
they get the same. Tested headless with a shell that reads `A你好B` typed this way.

**Decided (Dec 21, 2026): a prompt of two lines, in blocks.** It replaces the short prompt
of the same day, the folder's name and `$`, which left room for the command but dropped the
facts. Line 1 is a strip of filled blocks, each with a space on each side and no cell
between them: `user@host` on the main colour, the folder with `~` for home on the darker
block, then, only when they apply, a Python virtual environment's name, the number of
background jobs, and the last command's exit status when it is not 0, on the highlight
colour. Line 2 is `$ ` in the highlight colour, `#` for root, and the command, which so has
the whole width. There is no git branch. When line 1 is wider than the columns, `user@host`
goes first, then the folder keeps its end after `...`, from the last whole folder name that
fits, as in `~/.../qubix`; this is worked out at each prompt from `COLUMNS`, so it follows
F6. Every shell that Terminal starts looks the same: bash, the Fish profile, and starship
when it is installed.

**Built (Dec 21, 2026): the prompt of two lines.** Bash reads an rc file of Terminal's own,
`~/.local/state/qubix/terminal/bashrc` (`kit.paths.state`), written at each start from
[qubix.bash](../../../apps/terminal/src/qubix.bash): it runs the user's `~/.bashrc` when there is
one, then sets a `PROMPT_COMMAND` that builds `PS1` for the width, after the user's own
`PROMPT_COMMAND`, which it keeps and which still sees the last status. The text of the
blocks sits in variables that `PS1` names, so a folder's name is never read as prompt code.
The [Fish profile](#optional-fish-profile) draws the same blocks. zsh gets the prompt in
`PS1` in the environment, where its start files, such as macOS's `/etc/zshrc`, may set
another: from `PS1` alone zsh can't drop a block or see a virtual environment, so its line 1
is cut at the start when it is too wide, which drops `user@host` first and keeps the
folder's end. Other POSIX shells show the whole folder on the darker block above `$`. The
user's files are never changed. A title of the form `user@host: path` or `user@host:path`,
as shells set it, shows as the path alone, so it reads `~/projects 40 EN`; other titles stay
as the program sets them, and a command that Terminal runs for another app keeps its own
title. Tested headless on macOS with bash 3.2 and a `~/.bashrc` that sets a long prompt, a
failing command, a narrow folder, a virtual environment and a background job, and with fish
4.9 and starship 1.27. On the device, bash showed the strip, a cut folder and a failure's
block on Dec 21, 2026; zsh and starship did too.

**Built: starship.** Beside the rc file Terminal writes a preset for
[starship](https://starship.rs/), `~/.local/state/qubix/terminal/starship.toml`, from
[starship.toml](../../../apps/terminal/src/starship.toml). When `starship` is in `PATH`, after the
user's `~/.bashrc` for bash, Terminal's bash and Fish profile point `STARSHIP_CONFIG` at it
and start starship, which then draws the same two lines and colours. Ten common
languages, such as C, Rust, Node.js, OCaml and Zig, get blocks of their own on the
virtual environment's colour, with ASCII symbols, since the font draws ASCII; starship's
other modules follow in its own style. starship cuts the folder by its number of names, not
by the width, and keeps `user@host`.

**Built: background colours and the seam.** Background colours follow the text colours'
roles: red, yellow and magenta, and their bright forms, the highlight colour; green and cyan
the icon colour; blue the main colour; bright black the wallpaper colour; white the name
colour. Black stays the screen's own. Default text on them stays readable: text-on-main on
main, the name colour on the wallpaper colour, and the background colour on the others, each
at a contrast of at least 4.5 in both themes. Text in another colour with the role of its
background, such as yellow on red, gets the same colour as default text. Where two different
background colours meet, the last pixel of the left cell stays the screen's own, so coloured
blocks side by side, as in the prompt, read as separate blocks without a cell between them.
This helps every program's coloured runs.

Terminal opens the current user's configured interactive shell on the
CardputerZero. Use installed Linux commands, scripts, pipes, redirection and job
control with the user's normal permissions. [SSH](network.md#ssh) opens a remote session.

| Sketch · Local shell at 40 columns | Sketch · Columns 26 to 65 of an 80-column report |
| --- | --- |
| ![Shell prompt with a pipeline that counts two lines](../../pictures/sketch-terminal.png) | ![Panned view of the track names and levels in mix.txt](../../pictures/sketch-terminal-wide.png) |

Start at 40 columns with long lines wrapping. Press F6 (Fn + 6) to switch to 80
columns at the same font size. Use F4 and F5 to pan left and right. The title
shows the visible columns. F6 returns to 40 columns without restarting the shell.

Connect the shell through a pseudoterminal (PTY), the Linux interface that lets
interactive programs use Terminal like a physical terminal. Report width changes
to the running program. Panning only moves the view. Pass letters, arrow keys,
Tab, a tap of Esc and control keys through to the shell or foreground program
unless [text input](../system/chinese-input.md#simplified-chinese-input) consumes them. Keep a way
to send reserved shortcuts, including `Ctrl+Space`, to the program.
Programs must also be able to receive the function keys used for the view.

### Optional Fish profile

| Fish |
| --- |
| ![A failed cat, then a dimmed suggestion for git log](../../pictures/terminal-fish.png) |

**Built.** A line `profile fish` in `~/.config/qubix/terminal.conf` starts fish with a
Qubix configuration of its own; the user's fish configuration and login shell stay
untouched. Its prompt has the two lines of [Terminal's prompt](#design), with the same
blocks, colours and cutting; with starship installed, starship draws them from Terminal's
preset. Without fish, Terminal says so once and starts the usual shell. Tested with fish
4.9 on macOS.

Terminal will use the user's configured shell by default. Choose the Qubix
profile to start an interactive [Fish](https://fishshell.com/docs/current/interactive.html)
session. Keep the profile local to Terminal. Leave the login shell and the
user's existing shell configuration untouched.

A failed command shows its status in a block on the prompt's first line, and `$ ` leaves 38
of 40 columns for input. Use the active theme for syntax highlighting
and dim the suggested continuation. Press Right to accept a suggestion or
Tab for completions. Enter runs the command.

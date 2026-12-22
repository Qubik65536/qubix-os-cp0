# Python, OCaml, Rust and Go

## Design

| Python | Rust |
| --- | --- |
| ![convert.py, the interactive prompt and New script](../../pictures/python.png) | ![A cargo project and hello.rs above New program](../../pictures/rust.png) |

**Built: the first version, for Python, OCaml, Rust and Go.** One app has four tiles,
`python`, `ocaml`, `rust` and `go`, each with its own folder: `~/python`, `~/ocaml`,
`~/rust` and `~/golang`. Go's is not `~/go`, because Go's own tools keep their modules and
programs there. Enter runs a file on the output screen below with `python3`, `ocaml`,
`rustc` or `go build` and then the program (`cargo run` for a Rust project). T runs it in
Terminal instead, E opens it in Editor, and New opens Editor on a free name. For Python, OCaml and Go, **Interactive prompt** opens a Qubix
REPL screen, as in the sketch below, over the real interpreter: `python3`, `ocaml`
(entries end in `;;`) or `yaegi -i`. Up recalls, Ctrl+C interrupts, and Esc or Ctrl+D on an
empty line leaves. Ctrl+Space switches the entry between English and
[Pinyin](../system/chinese-input.md#simplified-chinese-input), and the title shows which. Rust runs files but has no
REPL: the REPLs available for Rust need more memory than the device has
([device](../hardware.md#to-check)), so its list shows its files and then New program. The tools
come from the system; a missing one is named in a sheet over the list, with how to get it.
Tested on macOS and Linux and in an arm64 Linux container.

**Built: the output screen** (decided Dec 20, 2026), as in the sketch below. The file runs
on the app's own pseudoterminal, from the home folder, so the screen shows
`$ python3 python/convert.py`, then what the program prints, and errors with a bar beside
them. A line typed while it runs goes to the program, such as an answer to `input()`; it
follows the question on the same line, as on a terminal. Ctrl+C stops the program, Ctrl+D
ends its input, and Esc on an empty line stops it and returns to the list. When it has
ended, the last row says `Exited with status 0`, and the hints are Esc for the scripts, E
to edit, F5 to run again and T to run the same command in Terminal, for a program that
draws a full screen. T on the list does the same. Errors are told apart by how they start:
Python's traceback, rustc's `error:` or `error[E0425]:` up to the next blank line, a Rust
panic, the OCaml compiler's `File "..."` place followed by its `Error`, an uncaught OCaml
exception, and yaegi's errors. A line that a program prints, such as `errors: 0` or
`Line 3`, stays ordinary output. The test of a run uses a stand-in for `python3` on a real
pseudoterminal. On macOS, a file in each language also ran with the real tools, by hand.
On the device, Python's prompt, `input()` and Ctrl+C were checked on Dec 21, 2026. The other
languages say there which program is missing.
The interactive prompts of `python3`, `ocaml` and `yaegi` have live tests, which run
where the interpreter is installed. The one for `python3` also passes in an arm64 Linux
container.

**Built: New without a file** (decided Dec 20, 2026). New opens Editor on the first free
name, such as `untitled-1.py`, and writes nothing. The file exists, and is listed and
selected, once Editor saves it.

| Output | A failing run |
| --- | --- |
| ![convert.py printed 69.8 and exited with status 0](../../pictures/python-output.png) | ![A NameError traceback, marked as an error, and exit status 1](../../pictures/python-output-failed.png) |

**Built: Go.** Files are built with Go's own `go build`, from Debian's `golang-go`. On the
device the first run of a small program takes about 6 seconds and the next ones less than one;
through the interpreter it took 19 or more, and that needs `go` too. The prompt runs
in [yaegi](https://github.com/traefik/yaegi), a Go interpreter
written in Go: one static program of about 65 MB, which uses about 70 MB of memory at the
prompt. The `yaegi` package of Linux distributions is the older version 0, so Qubix builds
version 2 for the device and attaches it to its releases; the sheet for a missing `yaegi`
says so. Its types are checked before an
entry runs. yaegi can't stop a running entry: Ctrl+C ends the whole session, the hint says
`^c end` while an entry runs, and the screen says how to start a new one. Tested with yaegi
2.0.2 on Linux, x86-64.

| Python REPL | Go REPL |
| --- | --- |
| ![21 * 9 / 5 + 32 gives 69.8, with the next entry being edited](../../pictures/python-prompt.png) | ![21.0 * 9 / 5 + 32 gives 69.8 in yaegi](../../pictures/go-prompt.png) |

The Python tile opens recent scripts, **Interactive prompt** and
**New script**. Move with `F/X`. Selecting a script leaves it idle until you
press Enter to run it or `E` to open it in [Editor](editor.md#design).

| Sketch · Python tile | Sketch · Run a recent script |
| --- | --- |
| ![Python with convert.py selected above Interactive prompt and New script](../../pictures/sketch-python-scripts.png) | ![Output from convert.py showing 69.8 and exit status 0](../../pictures/sketch-python-output.png) |

Enter runs the selected file on the output screen, which shows the output and the exit
status. Esc returns to the script list. T, on the list or once the run has ended, runs the
same command in [Terminal](terminal.md#design).
**New script** starts a Python document in Editor. Save with `Ctrl+S`
so the file is available from the recent list.

| Sketch · Interactive prompt | Sketch · Edit the saved script |
| --- | --- |
| ![Python prompt with a conversion from 21 degrees Celsius and a second expression ready to run](../../pictures/sketch-python-prompt.png) | ![Editor showing convert.py with an unsaved change from 21 to 25 on line 2](../../pictures/sketch-python-editor.png) |

**Interactive prompt** opens `python3`.
Type an expression and press Enter. Use `Fn+F` to recall a command.
For example, `21 * 9 / 5 + 32` gives `69.8`. Change `21` to `25` and
run it again for `77.0`.

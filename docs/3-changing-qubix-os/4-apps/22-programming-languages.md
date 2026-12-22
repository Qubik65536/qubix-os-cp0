# Python, OCaml, Rust and Go

This is one app with four tiles. It runs programs that you write on the device. [Source](../../../apps/python) · [How to Use It](../../1-using-qubix-os/6-apps/22-programming-languages.md)

| Python | Rust |
| --- | --- |
| ![The list has convert.py, the interactive prompt and New Script.](../../pictures/python.png) | ![The list has a cargo project and hello.rs above New Program.](../../pictures/rust.png) |
| **The Output** | **A Program That Failed** |
| ![The program convert.py printed 69.8 and exited with status 0.](../../pictures/python-output.png) | ![The output is a NameError traceback, marked as an error, and exit status 1.](../../pictures/python-output-failed.png) |
| **Python's Prompt** | **Go's Prompt** |
| ![21 * 9 / 5 + 32 gives 69.8, and the next entry is being edited.](../../pictures/python-prompt.png) | ![In yaegi, 21.0 * 9 / 5 + 32 gives 69.8.](../../pictures/go-prompt.png) |

## What It Does Now

| Tile | How It Runs a File | Its Prompt |
| --- | --- | --- |
| Python | It uses `python3`. | It is `python3`. |
| OCaml | It uses `ocaml`. | It is `ocaml`. An entry ends in `;;`. |
| Rust | It uses `rustc` and then runs the program, or uses `cargo run` in a folder with a `Cargo.toml`. | It has none. |
| Go | It uses `go build` and then runs the program. | It is [yaegi](https://github.com/traefik/yaegi), a Go interpreter. |

- **The output screen** shows the command, what the program prints, and `Exited with status 0` at the end. A line that you type goes to the program,
  such as an answer to Python's `input()`. **Ctrl+D** ends its input. Esc on an empty line stops it and goes back to the list.
- Errors have a bar beside them. The app knows them by how they start, such as Python's `Traceback` or Rust's `error:`. An ordinary line such as
  `errors: 0` stays ordinary.
- **The prompt** takes Pinyin too. The title shows the language of the input.
- The languages come from the system. A missing one is named over the list, with how to get it.
- **New** opens Editor on the first free name, such as `untitled-1.py`. The file exists only once you save it.

## Decisions

| Choice | Why |
| --- | --- |
| Four languages have one source. | They share every screen and differ only in one table. |
| A program runs on a screen of the app (Dec 20, 2026). T runs the same command in Terminal. | Terminal is for a program that draws a full screen. |
| New writes no file (Dec 20, 2026). | A new file that you don't save leaves nothing behind. |
| Go's folder is `~/golang`, not `~/go`. | Go's own tools keep their modules and programs in `~/go`. |
| Rust has no prompt. | The ones that exist for Rust need more memory than the device has. |
| Go files are built with `go build`, not run by yaegi. | On the device the first run of a small program takes about 6 seconds, and the next ones less than one. With yaegi it took 19 or more, and that needs `go` too. |
| Qubix builds yaegi 2 itself. | Linux distributions have the older version 0. |
| In Go's prompt Ctrl+C ends the session, and the hint says `^c end`. | Yaegi can't stop a running entry. |

## How It Works

| File | What It Does |
| --- | --- |
| [language.zig](../../../apps/python/src/language.zig) | It has the table of languages. The name of the program, such as `qubix-go`, chooses one, or `QUBIX_LANGUAGE`. |
| [runner.zig](../../../apps/python/src/runner.zig), [scripts.zig](../../../apps/python/src/scripts.zig) | They have the list, with the newest files first. |
| [output.zig](../../../apps/python/src/output.zig) | It draws the output screen. |
| [repl.zig](../../../apps/python/src/repl.zig), [dialect.zig](../../../apps/python/src/dialect.zig) | They have the prompt, and know when an interpreter has finished an entry. |
| [session.zig](../../../apps/python/src/session.zig), [pty.zig](../../../apps/python/src/pty.zig) | They have the running program, on a **pseudoterminal**. It is Linux's stand-in for a terminal, so that the program behaves as it does for a person. |
| [tools.zig](../../../apps/python/src/tools.zig) | It knows which programs are installed. |

Yaegi is one static program, 43 MB on arm64. At the prompt it used about 70 MB of memory, measured on x86-64.

## Tested

- It was tested **headless**, without a screen, on macOS and Linux and in a Linux container for arm64, with a stand-in for `python3`.
- **With the real programs:** The prompts of `python3`, `ocaml` and `yaegi` have tests that run where they are installed. A file in each language
  ran on macOS, by hand.
- **On the device, on Dec 21, 2026:** Python's prompt, `input()` and Ctrl+C were tested. The other languages say there which program is missing.
- Whether `rustc` and `cargo` fit in its memory, and yaegi's prompt, **haven't been tried there**.

## Ideas

`yaegi` is to come with a release of Qubix OS, and there is no release so far.

**Next:** [Games and Demos](23-games.md) · **Back:** [The Design of the Apps](README.md)

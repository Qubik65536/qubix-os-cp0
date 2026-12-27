# Python, OCaml, Rust and Go

This is one app with four tiles. It runs programs that you write on the device. [Source](../../../apps/python) · [How to Use It](../../1-using-qubix-os/6-apps/22-programming-languages.md)

| Python | Rust |
| --- | --- |
| ![The list has convert.py, Interactive Prompt and New Script.](../../pictures/python.png) | ![The list has a cargo project and hello.rs above New Program.](../../pictures/rust.png) |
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

- **The output screen** shows the command, what the program prints, and `Exited with Status 0` at the end. A line that you type goes to the program,
  such as an answer to Python's `input()`. **Ctrl+D** ends its input. Esc on an empty line stops it, and the output stays.
  The next Esc goes back to the list.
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
| Without yaegi, Go's prompt names the guide, not a command. | The steps are too long for the screen, and no package has it. |
| Qubix builds yaegi 2 itself. | Linux distributions have the older version 0. |
| **Esc does one thing at a time,** in all four languages, while a file is built or runs and at the prompt. It clears the typed line, then stops what runs, as Ctrl+C does, and goes back when nothing runs. | It used to end the program and close its output in one press. The result was gone. |
| If the program goes on after Esc, the hint says `End Now`, and the next Esc ends it with `SIGKILL`. | A program can ignore the gentle way. |
| A program pauses with the app and ends with it, with all that it started, also what ignores the hangup of its terminal or runs in the background. | You could neither see nor stop it, and it would use the battery. |
| Only a fresh press of Esc counts. | An Esc that is held for Home, or from the step before, stops nothing. |
| In Go's prompt Esc and Ctrl+C end the session, and the hint says `Esc End`. | Yaegi can't stop a running entry. |

## How It Works

The [README of the app](../../../apps/python/README.md) says how it works: the commands, the pseudoterminal, and how it knows that an entry has finished.

## Tested

- It was tested **headless**, without a screen, on macOS and Linux and in a Linux container for arm64, with a stand-in for `python3`.
- **With the real programs:** The prompts of `python3`, `ocaml` and `yaegi` have tests that run where they are installed. A file in each language
  ran on macOS, by hand.
- **On the device, on Dec 21, 2026:** Python's prompt, `input()` and Ctrl+C were tested. The other languages say there which program is missing.
- Yaegi is one static program, 43 MB on arm64. At the prompt it used about 70 MB of memory, measured on x86-64.
- **On the device, on Dec 22, 2026:** Go's prompt was tested with the yaegi of a rehearsed release.
- **Pausing and ending with the app** was tested on macOS, on Linux and on the device (Dec 27, 2026), with a script that ignores the hangup.
- Whether `rustc` and `cargo` fit in its memory **hasn't been tried there**.

`yaegi` is a download of each release, since the device is too small to build it.

**Next:** [Games and Demos](23-games.md) · **Back:** [The Design of the Apps](README.md)

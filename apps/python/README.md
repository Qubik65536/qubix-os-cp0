# Python, OCaml, Rust and Go

One source makes four programs, which list, run and create the files of a language. Python, OCaml and Go also have an interactive prompt. [How to Use It](../../docs/1-using-qubix-os/6-apps/22-programming-languages.md) · [Design](../../docs/3-changing-qubix-os/4-apps/22-programming-languages.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It chooses the language and starts the app. |
| [language.zig](src/language.zig) | It has the table of the languages, and the command that runs a file. |
| [tools.zig](src/tools.zig) | It looks for the tools in the folders of `PATH`. |
| [scripts.zig](src/scripts.zig) | It lists the files of the language's folder, the newest first. |
| [shell.zig](src/shell.zig) | It builds a command line and quotes its words. |
| [runner.zig](src/runner.zig) | It has the list, and opens the other screens, Editor and Terminal. |
| [output.zig](src/output.zig) | It has the screen of a file that runs. |
| [repl.zig](src/repl.zig), [line_editor.zig](src/line_editor.zig) | They have the prompt, and the line being typed with its history. |
| [dialect.zig](src/dialect.zig) | It says how to start each interpreter, and which lines are errors. |
| [session.zig](src/session.zig) | It follows a running program and gives its output to the transcript. |
| [pty.zig](src/pty.zig) | It starts a program on a pseudoterminal. |
| [transcript.zig](src/transcript.zig) | It turns output into lines and keeps them. |
| [live_test.zig](src/live_test.zig) | It tests the prompt with the real interpreters. |

## How It Works

```text
keys -> line editor -> session -> pseudoterminal -> program
screen <- transcript <- reader <- pseudoterminal <-
```

The name of the program chooses the language: `qubix-python`, `qubix-ocaml`, `qubix-rust` or `qubix-go`.

### Running a File

| Language | Folder | Command |
| --- | --- | --- |
| Python | `~/python` | `python3 python/hello.py` |
| OCaml | `~/ocaml` | `ocaml ocaml/hello.ml` |
| Rust | `~/rust` | `rustc rust/hello.rs -o .cache/qubix/rust/hello && .cache/qubix/rust/hello` |
| A Rust Project | `~/rust/<name>` | `cd rust/<name> && cargo run` |
| Go | `~/golang` | `go build -o .cache/qubix/go/hello golang/hello.go && .cache/qubix/go/hello` |

`/bin/sh` runs the command in the home folder. A name with a space or another special character is put in single quotes. **T** gives the same line to `qubix-terminal`.

### The Pseudoterminal

A **pseudoterminal** (PTY) lets a program believe that it runs in a terminal, so that it asks and answers as it does for a person. The app opens `/dev/ptmx`, starts a child process with `fork`, makes the PTY its terminal, and starts the program with `execve`. Its size is 39 columns and 7 rows. The echo is off, because the app draws what is typed. `TERM=dumb` and `NO_COLOR=1` ask for plain text.

Esc and Ctrl+C send the signal `SIGINT` to the program and all that it started. If it still runs, the next Esc sends `SIGKILL`, which no program can ignore. Closing the app does too.

A program on a PTY has a session of its own, so it is outside the **process group** of the app, the processes that Qubix OS pauses and ends together. Two small processes make up for that:

| Process | What It Does |
| --- | --- |
| The Supervisor | It starts the program, and ends with the same status. |
| The Sentinel | It stays in the group of the app and only waits. |

The system tells the supervisor when the sentinel is paused, goes on or ends. The supervisor then does the same to all that the program started. On Linux that includes programs in the background and in sessions of their own. It finds them in `/proc`. On macOS it reaches only the process group of the program. The sentinel also ends when the app has gone, so nothing runs on after a crash. When the program has ended by itself, what it left in the background ends too.

The program doesn't see `QUBIX_FRAMEBUFFER`. In the emulator it gets `QUBIX_HARDWARE=none` in its place, so that an app started from it still knows that it isn't on the device.

The screen reads without waiting, every 30 ms, and every 200 ms after 2 seconds without output or keys. A prompt that works on an entry stays at 30 ms.

### Knowing When an Entry Has Finished

| Interpreter | How It Is Started | How Its Prompt Is Found |
| --- | --- | --- |
| `python3` | `-q -i -c <setup>` | The setup changes the prompts to marks: control characters around a word, such as `\x1eready\x1f`. It also puts marks around errors. |
| `ocaml` | No Arguments | The app first types lines that change its prompts to the same marks. |
| `yaegi` | `-i` | Its prompts are fixed: `> ` and `. `. They count when the output stops right after them. |

Errors that are not marked are known by how their line starts, such as `Traceback` or `error:`. `dialect.zig` has a function for each language.

### From Output to Lines

The reader takes the output byte by byte. It leaves out **control sequences**, the codes that move a cursor or set a colour. A carriage return starts the line again. Chinese characters take two columns. Characters that the font does not have become `?`, or a simple form such as `-` for a line of a table.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.cache/qubix/rust`, `~/.cache/qubix/go` | They have the programs that are built from single files. |
| `QUBIX_HOME` | It gives another home folder. |
| `QUBIX_LANGUAGE` | It can be `python`, `ocaml`, `rust` or `go`, and wins over the name of the program. |
| `PATH` | It has the folders with the tools. |

**New** writes nothing. It opens Editor on the first free name, such as `untitled-1.py`.

## Limits

| What | Limit |
| --- | --- |
| Files in the List | The 64 Newest |
| Lines of Output | The 300 Newest, of 160 Bytes Each |
| Line That Is Typed | 1,024 Bytes |
| History of the Prompt | 64 Entries |
| Output Read at Once | 256 KB, So That the Screen Can Draw |
| Environment and Arguments of a Program | 64 KB |

A longer line of output becomes several lines.

## When Something Fails

- A missing tool is named over the list, with the command that installs it.
- The last row says how a program ended, such as `Exited with Status 1` or `Stopped by Signal 9`.
- `yaegi` cannot stop an entry, so Esc or Ctrl+C ends it, and the prompt says how to go on.
- On Windows there is no pseudoterminal, and the screens say so.

## Run and Test

From the folder of the repository:

```sh
zig build
cd emulator
QUBIX_HOME=../apps/python/sample cargo run -- ../zig-out/bin/qubix-python
```

```sh
./qubix test python
```

The unit tests use an interpreter inside the test, `Fake` in `session.zig`. The tests in `live_test.zig` run where `python3`, `ocaml` or `yaegi` is installed, and are skipped elsewhere. Then each of the four programs starts without a screen, with `sample/` as its home and keys on its standard input.

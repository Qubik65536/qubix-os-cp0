# Python, OCaml, Rust and Go

| Scripts | A run |
| --- | --- |
| ![convert.py, the interactive prompt and New script](../../pictures/python.png) | ![convert.py printed 69.8 and exited with status 0](../../pictures/python-output.png) |

These four apps are for programming languages. You write a program on the device and run it with one key.

## Keys

| Key in the list | What it does |
| --- | --- |
| **F X** | choose |
| **Enter** | run the file, or open the row |
| **E** | change the file in [Editor](editor.md) |
| **T** | run it in [Terminal](terminal.md), for a program that draws on the whole screen |
| **Esc** | leave the app |

| Key while a program runs | What it does |
| --- | --- |
| letters, **Enter** | answer the program |
| **Ctrl+C** | stop it |
| **Ctrl+D** | tell it that no more input comes |
| **Fn+F** | an earlier answer |
| **Fn+L** · **Fn+M** | scroll |

| Key after a run | What it does |
| --- | --- |
| **Fn+5** (F5) | run it again |
| **E** · **T** | change it · run it in Terminal |
| **Esc** | back to the list |

## How to

### Write and run a program

1. Choose **New script** and press **Enter**. In Rust and Go it is called **New program**. Editor opens a new file.
2. Press **Enter** and type, such as `print("hello")` in Python.
3. Press **Ctrl+S** to save. Press **Esc** twice to go back.
4. Your file is selected. Press **Enter**. You see what it prints, and `Exited with status 0` when all went well.

### Try single lines

![Two lines at the prompt of Python: 21 times 9 divided by 5 plus 32 is 69.8](../../pictures/python-prompt.png)

1. Choose **Interactive prompt** and press **Enter**. Rust has none.
2. Type a line and press **Enter**. The answer stands below. In OCaml a line ends with `;;`.
3. **Ctrl+D** leaves.

| Key at the prompt | What it does |
| --- | --- |
| **Fn+F** · **Fn+X** | an earlier line · a later one |
| **Ctrl+C** | stop a line that takes too long. In Go it ends the prompt |
| **Ctrl+U** · **Ctrl+L** | clear the line · clear the screen |
| **Tab** | move the text in |
| **Ctrl+Space** | switch between English and [Chinese](../typing.md#chinese) |

## If it doesn't work

| What you see | What to do |
| --- | --- |
| A name and `isn't installed.` | Type the command that the screen shows, in Terminal. See the table below |
| `Exited with status` and a number that isn't 0 | The program stopped with an error. The lines above say where. Press **E** to correct it |
| It waits and nothing happens | It may wait for your answer. Type it and press Enter, or stop it with Ctrl+C |

## Good to know

| App | Your files | Program it needs | On the stock image |
| --- | --- | --- | --- |
| Python | `~/python` | `python3` | yes |
| OCaml | `~/ocaml` | `ocaml` | no: `sudo apt install ocaml` |
| Rust | `~/rust` | `rustc`, or `cargo` for a project | no: `sudo apt install rustc cargo` |
| Go | `~/golang` | `go`, and `yaegi` for the prompt | no: `sudo apt install golang-go` |

- **The list** shows the newest 64 files. In Rust it also shows folders of `cargo`, Rust's tool for larger programs.
- **File names:** a new file is called `untitled-1.py`, `untitled-2.py` and so on. Rename it in [Files](files.md).

## Not yet

`yaegi`, for the prompt of Go, comes with a release of Qubix OS, and there is none so far.

Next: [Tracker](tracker.md) · Back to [The apps](README.md)

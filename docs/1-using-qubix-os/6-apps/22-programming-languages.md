# Python, OCaml, Rust and Go

| Scripts | A Run |
| --- | --- |
| ![The list has convert.py, Interactive Prompt and New Script.](../../pictures/python.png) | ![The program convert.py printed 69.8 and the last row says Exited with Status 0.](../../pictures/python-output.png) |

These four apps are for programming languages. You write a program on the device and run it with one key.

## Keys

| Key in the List | What It Does |
| --- | --- |
| **F X** | Choose a file or a row. |
| **Enter** | Run the file, or open the row. |
| **E** | Change the file in [Editor](02-editor.md). |
| **T** | Run it in [Terminal](21-terminal.md), for a program that draws on the whole screen. |
| **Esc** | Leave the app. |

| Key While a Program Runs | What It Does |
| --- | --- |
| Letters, **Enter** | Answer the program. |
| **Esc** | Clear what you typed. If the line is empty, stop the program. What it printed stays. If it goes on, press Esc again to end it at once. |
| **Ctrl+C** | Stop the program. |
| **Ctrl+D** | Tell it that no more input comes. |
| **Fn+F** | Bring back an earlier answer. |
| **Fn+L** · **Fn+M** | Scroll back or forward. |

| Key After a Run | What It Does |
| --- | --- |
| **Fn+5** (F5) | Run it again. |
| **E** · **T** | Change it, or run it in Terminal. |
| **Esc** | Go back to the list. |

## How To

### Write and Run a Program

1. Choose **New Script** and press **Enter**. In Rust and Go it is called **New Program**. Editor opens a new file.
2. Press **Enter** and type, such as `print("hello")` in Python.
3. Press **Ctrl+S** to save. Press **Esc** twice to go back.
4. Your file is selected. Press **Enter**. You see what it prints, and `Exited with Status 0` when all went well.

### Try Single Lines

![The prompt of Python shows that 21 times 9 divided by 5 plus 32 is 69.8.](../../pictures/python-prompt.png)

1. Choose **Interactive Prompt** and press **Enter**. Rust has none.
2. Type a line and press **Enter**. The answer stands below. In OCaml a line ends with `;;`.
3. **Ctrl+D** leaves.

| Key at the Prompt | What It Does |
| --- | --- |
| **Fn+F** · **Fn+X** | Bring back an earlier line or a later one. |
| **Esc** | Clear the line. While an answer is worked out, stop that. In Go this ends the prompt. If nothing runs, leave. |
| **Ctrl+C** | Stop a line that takes too long. In Go it ends the prompt. |
| **Ctrl+U** · **Ctrl+L** | Clear the line or the screen. |
| **Tab** | Move the text in. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| You see a name and `isn't installed.` | Type the command that the screen shows, in Terminal. See the table below. For `yaegi` see [The Prompt of Go](#the-prompt-of-go). |
| You see `Exited with Status` and a number that isn't 0. | The program stopped with an error. The lines above say where. Press **E** to correct it. |
| It waits and nothing happens. | It may wait for your answer. Type it and press Enter, or stop it with Esc. |

## Good to Know

| App | Your Files | Program It Needs | On the Stock Image |
| --- | --- | --- | --- |
| Python | `~/python` | `python3` | Yes |
| OCaml | `~/ocaml` | `ocaml` | No: `sudo apt install ocaml` |
| Rust | `~/rust` | `rustc`, or `cargo` for a Project | No: `sudo apt install rustc cargo` |
| Go | `~/golang` | `go`, and [`yaegi`](#the-prompt-of-go) for the Prompt | No: `sudo apt install golang-go`, and the Download for `yaegi` |

- **The list** shows the newest 64 files. In Rust it also shows folders of `cargo`, Rust's tool for larger programs.
- **When you go to another app,** your program pauses, and goes on when you come back. A program that you run with **T** doesn't pause.
- **When your program ends or you close the app,** everything that it started ends too.
- **File names:** A new file is called `untitled-1.py`, `untitled-2.py` and so on. Rename it in [Files](01-files.md).

### The Prompt of Go

It needs `yaegi`, a program that comes with the [releases](https://github.com/Qubik65536/qubix-os-cp0/releases/latest) of Qubix OS. It isn't in the stock image or in `apt`. On the device, type this in [Terminal](21-terminal.md):

```sh
curl -fLO https://github.com/Qubik65536/qubix-os-cp0/releases/download/v0.1.1/yaegi-linux-arm64.tar.gz &&
tar -xzf yaegi-linux-arm64.tar.gz &&
mkdir -p ~/.local/bin &&
cp yaegi-linux-arm64/yaegi ~/.local/bin/
```

`&&` runs the next line only if the one before it worked. If `curl` shows an error, nothing is unpacked: do it again.

Then open Go again. The prompt was tried with this program on a CardputerZero on Dec 22, 2026.

**Next:** [Tracker](23-tracker.md) · **Back:** [The Apps](README.md)

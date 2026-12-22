# Python, OCaml, Rust and Go

| Scripts | A run |
| --- | --- |
| ![convert.py, the interactive prompt and New script](../../pictures/python.png) | ![convert.py printed 69.8 and exited with status 0](../../pictures/python-output.png) |

Four tiles that run programs you write on the device. Enter runs the selected file, E opens it in
Editor, and T runs it in Terminal. **Interactive prompt** runs each line as you type it; Rust has
none.

| Tile | Your files | Program it needs | On the stock image |
| --- | --- | --- | --- |
| Python | `~/python` | `python3` | yes |
| OCaml | `~/ocaml` | `ocaml` | no |
| Rust | `~/rust` | `rustc`, or `cargo` for a project | no |
| Go | `~/golang` | `go`, and `yaegi` for the prompt | no |

While a program runs, **Ctrl+C** stops it. After it, **F5** runs it again and E edits it. In the prompt, **Ctrl+D** leaves,
Fn+F brings back an earlier line, and Fn+L and Fn+M scroll. In Go's prompt Ctrl+C ends the session.

When a program is missing, the app says how to get it. **Not yet:** `yaegi` comes with a release of Qubix, and there is none
so far.

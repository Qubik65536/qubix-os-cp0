# Calculator

| Lines and Results | A Graph |
| --- | --- |
| ![The lines define a function, work out a bitwise and, convert a data size and show an error.](../../pictures/calculator.png) | ![The graph of the square function is traced at x = 2, y = 4.](../../pictures/calculator-graph.png) |

Calculator works out what you type as a line, such as `12 * 7`. It also converts units, and draws graphs.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Work out the line. |
| **Tab** | Show the list of tools, with an example of each. |
| **Fn+F** · **Fn+X** | Bring back an earlier line or a later one. |
| **Fn+Z** · **Fn+C** | Move the cursor. |
| **Ctrl+U** | Clear the line. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |
| **Esc** | Leave Calculator. |

| Key on a Graph | What It Does |
| --- | --- |
| **Z C** | Follow the curve and read x and y. |
| **F** · **X** | Zoom in or out. |
| **Fn+F X Z C** | Move the picture. |
| **Esc** | Go back to the lines. |

## How To

### Calculate

1. Type a line, such as `sqrt(144)`.
2. Press **Enter**. The result, `12`, stands on the right.
3. Use the last result again with `ans`, such as `ans * 2`.

| What You Type | What It Does |
| --- | --- |
| `5 km to mi` | It converts kilometres to miles. |
| `20 degC to degF` | It converts Celsius to Fahrenheit. |
| `2 MiB to MB` | It converts one size of data to another. |
| `hex(144)` | It gives `0x90`, a number as computers write it. `bin` and `oct` do the same for base 2 and 8. |
| `r = 2` | It gives a value a name. You can use `r` from now on. |
| `square(x) = x^2`, Then `square(12)` | The first line makes your own function. The second one gives `144`. |
| `deg` or `rad` | It sets angles to degrees or to radians. Calculator starts with radians. |
| `cplx` or `real` | It turns complex numbers on or off. Calculator starts without them. |

### Find a Tool

1. Press **Tab**.
2. Type part of a name, such as `unit`, or choose with **Fn+F** and **Fn+X**.
3. Press **Enter**. Its example stands in your line. Change it, and press **Enter** again.

### Draw a Graph

1. Type `plot(`, a formula with x, and `)`, such as `plot(x^2)`.
2. Press **Enter**. The graph goes from x = −5 to 5.
3. For other ends, name them: `plot(sin(x), -pi, pi)`.

### Use an Earlier Line Again

1. Press **Fn+F** until the line is selected.
2. Press **Enter**. It is in the entry line, and you can change it.

## If It Doesn't Work

A result that starts with `?` says what is wrong. For example, `? No Real Result` comes from the square root of a negative
number: type `cplx` first.

## Good to Know

- **Gone when you close it:** Your lines, names and functions aren't saved. Hold Esc to go Home and keep them.
- **Limits:** Calculator keeps the last 32 lines, 64 characters in a line, 16 names and 8 functions.

**Next:** [Music](04-music.md) · **Back:** [The Apps](README.md)

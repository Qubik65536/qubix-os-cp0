# Calculator

| Lines and results | A graph |
| --- | --- |
| ![A defined function, a bitwise and, a data size conversion and an error](../../pictures/calculator.png) | ![The square function traced at x = 2, y = 4](../../pictures/calculator-graph.png) |

Calculator works out what you type as a line, such as `12 * 7`. It also converts units, and draws graphs.

## Keys

| Key | What it does |
| --- | --- |
| **Enter** | work out the line |
| **Tab** | the list of tools, with an example of each |
| **Fn+F** · **Fn+X** | an earlier line · a later one |
| **Fn+Z** · **Fn+C** | move the cursor |
| **Ctrl+U** | clear the line |
| **Ctrl+Space** | switch between English and [Chinese](../typing.md#chinese) |
| **Esc** | leave Calculator |

| Key on a graph | What it does |
| --- | --- |
| **Z C** | follow the curve and read x and y |
| **F** · **X** | zoom in · out |
| **Fn+F X Z C** | move the picture |
| **Esc** | back to the lines |

## How to

### Calculate

1. Type a line, such as `sqrt(144)`.
2. Press **Enter**. The result, `12`, stands on the right.
3. Use the last result again with `ans`, such as `ans * 2`.

| Type | Get |
| --- | --- |
| `5 km to mi` | kilometres in miles |
| `20 degC to degF` | Celsius in Fahrenheit |
| `2 MiB to MB` | one size of data in another |
| `hex(144)` | `0x90`, a number as computers write it. `bin` and `oct` do the same for base 2 and 8 |
| `r = 2` | a name for a value. You can use `r` from now on |
| `square(x) = x^2`, then `square(12)` | your own function, then `144` |
| `deg` or `rad` | angles in degrees or in radians. It starts with radians |
| `cplx` or `real` | with or without complex numbers. It starts without |

### Find a tool

1. Press **Tab**.
2. Type part of a name, such as `unit`, or choose with **Fn+F** and **Fn+X**.
3. Press **Enter**. Its example stands in your line. Change it, and press **Enter** again.

### Draw a graph

1. Type `plot(`, a formula with x, and `)`, such as `plot(x^2)`.
2. Press **Enter**. The graph goes from x = −5 to 5.
3. For other ends, name them: `plot(sin(x), -pi, pi)`.

### Use an earlier line again

1. Press **Fn+F** until the line is selected.
2. Press **Enter**. It is in the entry line, and you can change it.

## If it doesn't work

A result that starts with `?` says what is wrong. For example, `? no real result` comes from the square root of a negative
number: type `cplx` first.

## Good to know

- **Gone when you close it:** your lines, names and functions aren't saved. Hold Esc to go Home and keep them.
- **Limits:** the last 32 lines, 64 characters in a line, 16 names and 8 functions.

Next: [Music](music.md) · Back to [The apps](README.md)

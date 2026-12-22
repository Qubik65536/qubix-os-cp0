# Calculator

Calculator calculates with functions, units, bits and complex numbers, and draws graphs. [Source](../../../apps/calculator) · [How to Use It](../../1-using-qubix-os/6-apps/03-calculator.md)

| History | Searchable Tools | Graph |
| --- | --- | --- |
| ![The history has a defined function, a bitwise and, a data size conversion and an error. A plot is typed at the prompt.](../../pictures/calculator.png) | ![The search field stands above the first five tools with their examples.](../../pictures/calculator-tools.png) | ![The square function is traced at x = 2, y = 4.](../../pictures/calculator-graph.png) |

## What It Does Now

### The History and the Tools

- The history shows four lines, each with its result on the right. A mistake is named there, such as `? division by zero`.
- **Tab** opens a search over 36 tools, by name or by example. Fn+F and Fn+X choose, because letters type. Enter puts the example
  into the line at the cursor. Tab or Esc closes the list and keeps the line.
- The title shows both modes and the input language, such as `calc rad real EN`.
- `ans` is the last result, and `r = 2` stores a number under a name.

### Numbers

| Kind | What You Can Type | Details |
| --- | --- | --- |
| Angles | `deg` or `rad` | The mode stays until Calculator quits. In degrees `sin(180)` is 0. |
| Complex Numbers | `3 + 4i`, `2j`, `2 ang 90` | `polar(3+4i)` writes `5 ang 53.13010235`. `abs`, `arg`, `re`, `im` and `conj` take a number apart. A part that is ten digits smaller than the other shows as 0. |
| Whole Numbers | `0xFF`, `0b1010`, `0o17` | `hex(144)`, `bin(10)` and `oct(64)` write one in that base. They are exact below 2^53. |
| Bits | `&` `\|` `xor` `~` `<<` `>>` | `1 << 2 + 1` is 8, as in C. A negative result keeps its sign: `hex(-1)` is `-0x1`. |
| Bits of a Width | `hex(-1, 32)` | It gives `0xFFFFFFFF`, as a program stores it. The width is 1 to 53 bits. A width of 8 takes -128 to 255. |
| Units | `5 km`, `9.81 m/s^2`, `(1 + 2) m` | `to` converts: `5 km to mi`. Without it the result is in base units, or in the named unit that fits, such as N or W. |

The units are in [units.zig](../../../apps/calculator/src/units.zig): metres, kilograms, seconds, amperes, kelvins, moles and what
is made of them, inches to miles, tonnes to ounces, litres, hours and days, energy, pressure, and data with `kB` in thousands and `KiB` in 1024s.
`degC` and `degF` only convert: `20 degC to degF` works, and `20 degC + 5 degC` doesn't, because each has a zero of its own.

### Graphs

- `plot(f(x))` draws x from -5 to 5 and fits y to the curve. `plot(f(x), -2, 2)` sets the range of x, and
  `plot(f(x), -2, 2, 0, 4)` that of y too.
- Z and C move the cursor by a fifth of a square, so x stays a round number. At the edge the graph follows.
- F and X zoom by two around the cursor. Fn with F X Z C moves the graph by a quarter of the screen.
- The line above the graph has the function, and `x` and `y` at the cursor, or `no real y`.

## Decisions

| Choice | Why |
| --- | --- |
| A result is written so that you can type it again. | You can go on with it. This is also why a width ends at 53 bits. |
| `real` is the mode at the start: `sqrt(-4)` is a mistake there, and `2i` in the mode `cplx`. With a number that has an i, `real` calculates with complex numbers too. | A mistake in a real formula stays visible. |
| The title shows the modes. | A result is never a surprise. |
| The empty search shows one tool of each kind first. | You see at once what Calculator can do. |
| The curve isn't joined at a jump, as of `tan(x)`. | A line there would show values that the function doesn't have. |

## How It Works

| File | What It Does |
| --- | --- |
| [expression.zig](../../../apps/calculator/src/expression.zig) | It reads and calculates a line. Its first lines have the order of the operators. |
| [number.zig](../../../apps/calculator/src/number.zig) | It has a number, complex or with units, and writes a result with ten digits. |
| [units.zig](../../../apps/calculator/src/units.zig), [tools.zig](../../../apps/calculator/src/tools.zig) | They have the tables of units and tools. A test runs the example of every tool. |
| [graph.zig](../../../apps/calculator/src/graph.zig) | It draws the graph and its cursor. |
| [calculator.zig](../../../apps/calculator/src/calculator.zig) | It draws the screens. |

## Tested

- It was tested **headless**, without a screen. This covers calculating, units, complex numbers, bits, graphs, and the screens in both themes.
- **On the device** it was opened on Dec 21, 2026.

**Next:** [Satellites](18-satellites.md) · **Back:** [The Design of the Apps](README.md)

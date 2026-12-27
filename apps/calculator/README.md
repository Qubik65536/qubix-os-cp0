# Calculator

Calculator evaluates one line at a time, with functions, units, bits and complex numbers, and draws graphs. [How to Use It](../../docs/1-using-qubix-os/6-apps/03-calculator.md) · [Design](../../docs/3-changing-qubix-os/4-apps/17-calculator.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app. |
| [calculator.zig](src/calculator.zig) | It has the three screens: the history with the prompt, the search over the tools, and the graph. |
| [expression.zig](src/expression.zig) | It reads and evaluates a line, and keeps the variables, functions and modes in a `Session`. |
| [number.zig](src/number.zig) | It has the `Value` type, the arithmetic, the functions such as `sin`, the writing of results, and the texts of the mistakes. |
| [units.zig](src/units.zig) | It has the table of units and prefixes. |
| [graph.zig](src/graph.zig) | It chooses the ranges, draws the curve and moves the cursor. |
| [tools.zig](src/tools.zig) | It has the 36 tools of the search, each with an example. |

## How It Works

```text
keys -> prompt -> Session.run -> Outcome -> history line, or graph
```

1. The prompt is a text field of the kit. Enter gives its text to `Session.run`.
2. `run` looks at the form of the line. `deg`, `rad`, `cplx` and `real` switch a mode. `plot(…)` opens the graph. `name = …` stores a variable, and `name(p) = …` a function. Every other line is an expression.
3. The result or the mistake goes into the history as text. `ans` keeps the value of the last result.

### The Parser

It is a **recursive-descent parser**: one function for each level of precedence, and each calls the next tighter one. It calculates while it reads and builds no syntax tree. From loosest to tightest the levels are:

| Operators | Meaning |
| --- | --- |
| `\|`, then `xor`, then `&` | Bitwise Or, Exclusive Or, And |
| `<<` `>>` | Shifts |
| `+` `-` | Sum and Difference |
| `*` `/` `ang` | Product, Quotient, Complex Number from Size and Angle |
| `-` `~` Before a Number | Sign and Bitwise Not |
| `^` | Power, from Right to Left |
| A Unit or `i` After a Number | Part of the Number |

A user's function is kept as text and read again at each call. A nesting limit stops a function that calls itself.

### Values and Units

A `Value` has a real and an imaginary part, both 64-bit floating-point numbers (`f64`), and seven exponents, one for each base unit: metre, kilogram, second, ampere, kelvin, mole and byte. `5 km` is 5000 with the exponent 1 for metre. Multiplying adds the exponents, and adding needs equal ones, so `1 m + 1 s` is a mistake. An exponent goes from -127 to 127, and one beyond is a mistake too. `to` divides by the size of the target unit.

- The table has 35 units. A name that stands in the table wins over a prefix and a unit, so `min` is a minute.
- `degC` and `degF` have a zero of their own. They can only be converted.
- In the mode `real`, a result that would need `i` is a mistake, unless a number in the line is complex already.
- Bit operations take whole numbers below 2^53, which an `f64` holds exactly.

### Writing a Result

A result has up to 10 significant digits. From 1e12 on, and below 1e-6, it is written with an exponent and six decimals. A part of a complex number that is smaller than 1e-12 of the other part is written as 0, because it is a rounding error.

### The Graph

- The function is evaluated once for each column of pixels.
- Without a range for y, 129 points give the lowest and highest value, and a tenth of that is added as a margin.
- Where the curve steps by a quarter of the height or more between two columns, the program halves the distance ten times. If the step is still there, it is a jump, and the two points are not joined.
- Grid lines are at 1, 2 or 5 times a power of ten. The cursor moves by a fifth of a square.

## Files and Settings

Calculator reads and writes no files and starts no programs. The history, variables, functions and modes are lost when it quits. `QUBIX_EXAMPLE=calculator-plot` is set by the tour of Qubix OS, and the app then reports when the example is done.

## Limits

The app keeps everything in buffers of a fixed size, so each has a limit. The nesting limit protects the stack.

| What | Limit |
| --- | --- |
| Line, and Body of a Function | 64 Bytes |
| Result | 48 Bytes |
| History | 32 Lines, 4 in View |
| Variables | 16 |
| Functions | 8 |
| Name | 12 Bytes |
| Nesting of Brackets and Calls | 32 |
| Shift | 0 to 63 Bits |
| Width in `hex(x, width)` | 1 to 53 Bits |

## When Something Fails

A mistake is an error value of Zig. `describe` in [number.zig](src/number.zig) turns it into a text, such as `? Division by Zero`, which stands in the place of the result. A result that is too long says `? Too Long to Show`. In the graph, a column without a real value stays empty, and the line above it says `No Real y`.

## Run and Test

From the folder of the repository:

```sh
zig build
cd emulator
cargo run -- ../zig-out/bin/qubix-calculator
```

```sh
./qubix test calculator
```

This runs `zig build test` in `apps/calculator`. The unit tests evaluate lines and compare the text of the results, run the example of every tool, and press 8,000 random keys. Then the built app starts without a screen: `QUBIX_FRAMEBUFFER` names a file for its frames, and the keys come on its standard input.

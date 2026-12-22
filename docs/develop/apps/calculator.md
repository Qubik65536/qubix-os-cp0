# Calculator

## Design

| History | Searchable tools | Graph |
| --- | --- | --- |
| ![A defined function, a bitwise and, a data size conversion and an error, with a plot typed at the prompt](../../pictures/calculator.png) | ![The search field and the first five tools with their examples](../../pictures/calculator-tools.png) | ![The square function traced at x = 2, y = 4](../../pictures/calculator-graph.png) |

**Built.** The `calculator` tile on the page of tools opens it. Expressions,
functions, variables, your own functions, degrees and radians, the editable history, the
searchable tools, complex numbers, graphs, programming and units all work as described
below. The screens use the kit's layout: the prompt and the tools' search are the kit's
text field, so Ctrl+Space switches them to Pinyin as in every other field. Tested headless:
unit tests of the parser, the units table, complex arithmetic, bits and the graph's cursor
after tracing, panning and zooming, and screen tests in both themes. Opened on the device on
Dec 21, 2026.

Type an expression and press Enter. Continue with the result or recall an earlier calculation
from the history, edit it and run it again. Store values in variables and define functions
to reuse a formula. For example, define `square(x) = x^2` and enter `square(12)` to get `144`.

Press Tab at the prompt to search tools by name or example. Type `plot`, then press
Enter to insert `plot(square(x))`. Edit the expression or press Enter again to run it.
Esc closes the list and keeps the draft. Typed expressions and ones inserted from
the list share one history.

- **Scientific.** Use powers, roots, logarithms, trigonometry and mathematical constants.
  Choose degrees or radians for angles.
- **Complex numbers.** Use `i` or `j` for the imaginary unit. Work in rectangular form
  (real and imaginary parts) or polar form (magnitude and angle).
- **Graphs.** Plot a real-valued function, including one you defined. Use the keyboard to pan,
  zoom, set the visible range and move a cursor along the curve to read its coordinates.
- **Programming.** Convert integers between binary, octal, decimal and hexadecimal.
  Use bitwise operations and shifts to work with individual bits.
- **Units.** Convert physical quantities and data sizes. Support engineering prefixes such as
  kilo and mega, and distinguish decimal and binary units such as MB and MiB.

### How Calculator writes things

These details follow from the design and the sketches. A result can always be typed again.

- **History.** Four rows of the kit's list, each with the line on the left and its result
  on the right, such as `32768 KiB` or `defined square`. A mistake is named in the
  highlight colour, such as `? units don't match`. A long line ends in `...` before its
  result. The title shows both modes and the input language, as `calc rad real EN`, so a
  result is never a surprise. The graph's title shows the angle unit too.
- **Tools.** Tab opens a search field over five compact rows. The search ignores case and
  matches names and examples. Fn+F and Fn+X choose, because letters type. Enter puts the
  example into the prompt at the cursor; Tab or Esc closes the list. The empty search lists
  one tool of each kind first.
- **Numbers.** Ten digits. In degrees `sin(180)` is 0 and `tan(90)` says `? division by zero`.
  A number too large to hold says `? too large`.
- **Complex numbers.** `3 + 4i`, `2j` and `4i^2` (which is -4). A result is written `3 + 4i`;
  a part ten digits smaller than the other shows as 0, so `e^(i*pi)` is `-1`. `polar(3+4i)`
  writes `5 ang 53.13010235`, and `r ang a` enters that form, with the angle in the current
  unit. `abs`, `arg`, `re`, `im` and `conj` take a number apart. Complex results come only
  from a number written with i or j, or in the complex mode. `real`, the mode at start,
  keeps a mistake in a real formula visible: `sqrt(-4)` has no real result, while
  `sqrt(-4 + 0i)` is `2i`. `cplx` tries such an input again as complex: `sqrt(-4)` is
  `2i`, `ln(-1)` is `3.141592654i` and `asin(2)` is `1.570796327 + 1.316957897i`. Like
  `deg` and `rad`, the mode lasts until Calculator quits. A value with units stays real.
- **Graphs.** `plot(f(x))` draws x from -5 to 5 and fits y to the curve, with a tenth more
  above and below. `plot(f(x), -2, 2)` sets the x range and `plot(f(x), -2, 2, 0, 4)` both.
  Z and C move the cursor a fifth of a grid square, so x stays round; past an edge the
  view follows. A steep curve is joined, and the parts beside an asymptote, as of `tan(x)`, or
  a jump aren't. F and X zoom in and out by two around the cursor. Fn with Z, C, F and X
  pans a quarter of the view. The line above shows the function and the cursor's `x` and
  `y`, or `no real y`. Grid lines are 1, 2 or 5 times a power of ten apart.
- **Programming.** `0xFF`, `0b1010` and `0o17` are whole numbers; `hex(144)`, `bin(10)` and
  `oct(64)` write one in that base. `&`, `|`, `xor`, `~`, `<<` and `>>` bind as in C, so
  `1 << 2 + 1` is 8. Bits work on whole numbers below 2^53, which are exact and show every
  digit; a negative
  result keeps its sign, as `hex(-1)` is `-0x1`. A width of 1 to 53 bits writes a number
  as a program stores it, in two's complement and with every digit: `hex(-1, 32)` is
  `0xFFFFFFFF` and `bin(5, 8)` is `0b00000101`. A width takes -128 to 255 in 8 bits and
  says `? doesn't fit the width` beyond. It stops at 53 bits so the result can be typed
  again.
- **Units.** A unit follows a number or a bracket: `5 km`, `9.81 m/s^2`, `(1 + 2) m`. `to`
  converts: `5 km to mi`. Without it a result is in base units (`m kg s A K mol B`) or the
  named unit that matches (`N J W Pa Hz C V ohm`). The prefixes are `P T G M k c m u n p`,
  with `u` for micro. Data has `bit` and `B`, with `kB` and `MB` in thousands and `KiB` and
  `MiB` in 1024s. Also `in ft yd mi`, `t lb oz`, `min h d`, `L`, `eV Wh cal`, `bar atm
  psi`. `degC` and `degF` start from their own zero, so they only convert: `20 degC to
  degF` is `68 degF`, and `20 degC + 5 degC` is refused.

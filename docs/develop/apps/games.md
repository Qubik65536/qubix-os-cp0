# Games and demos

| Trace | Bank Shot | Key Lab |
| --- | --- | --- |
| ![The trace two moves from the first contact](../../pictures/trace.png) | ![The first beam bounced into a receiver, one of two](../../pictures/bank-shot.png) | ![QUBIX typed, X lit with ASCII 88](../../pictures/key-lab.png) |

**Built.** Trace, Bank Shot and Key Lab each open as a standalone app, on the page of
games. Tested headless.
The [developer catalogue](../system/templates.md#app-templates) is on the page after it.

### Trace

![Sketch of a circuit board with an orange trace, three contacts and chips blocking the path](../../pictures/sketch-trace.png)

Connect all three contacts. Press `F/X/Z/C` to extend the trace one cell
at a time. Avoid the chips, the edge and your own path. Space undoes
one move and Enter resets the board. On this board, three presses of
`C` reach the first contact.

### Bank Shot

![Sketch of a rover facing a mirror with two ring-shaped receivers](../../pictures/sketch-bank-shot.png)

Light both receivers by bouncing a beam off mirrors. Turn the rover
with `Z/C`, drive forward or backward with `F/X` and fire with Space.
Each mirror turns the beam through a right angle. The title counts
distinct receivers hit. Enter resets the arena.

### Key Lab

![Sketch of Key Lab showing QUBIX in the history, the X key highlighted and its ASCII value of 88](../../pictures/sketch-key-lab.png)

Type a letter or digit to light its key. The panel shows the
displayed character's ASCII code as a number and as eight bits.
For example, `X` is 88, or `01011000` in binary.

Space replays the last eight presses on the diagram. Esc stops playback
and clears the history. Only keys typed in Key Lab appear in the demo.

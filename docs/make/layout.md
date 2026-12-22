# Layout

How the parts of a screen get their place and size, how much fits, and what happens when it doesn't.
For the first steps with `view`, see [Screens](screens.md). The names are those of Zig. C++, Rust
and OCaml have [the same in their own style](languages.md).

## Rows and columns

The body of a screen is one element. An **element** is a part of a screen, such as a line of text,
an icon or a list. A row or a column holds several:

```zig
b.column(.{
    b.text("Humidity"),
    b.row(.{ b.icon(.sensors), b.text("61 %").color(.highlight) }).gap(.small),
}).gap(.medium)
```

`b.row` and `b.column` take one element, an element that may be `null`, or a list of them. Those
that are `null` are left out. Methods set the look, and each gives the element back, so you can
write one after another:

| Method | What it does |
| --- | --- |
| `.gap(.small)` | room between the children |
| `.padding(.medium)`, `.paddingX`, `.paddingY` | room between the edge and what is inside |
| `.grow()` | takes the free room along the row or column. Several share it |
| `.fillWidth()`, `.fillHeight()` | takes the whole width or height inside the parent |
| `.width(n)`, `.height(n)`, `.size(w, h)`, `.widthPercent(n)` | a fixed size in pixels, or a part of the parent |
| `.center()`, `.alignment(…)`, `.justify(…)` | where the children sit |
| `.textAlign(.center)` | where a text sits in its own width |
| `.wrap()`, `.ellipsis()` | a long text goes on in the next line, or ends in `...`. The last of the two counts |
| `.color(.highlight)`, `.background(…)`, `.border(…)`, `.font(.clock)` | the look. Colours are [roles of the theme](../develop/principles.md#themes) |
| `.at(corner, x, y)` | takes the element out of the row or column and puts it into a corner of its parent |
| `.clip()` | cuts what the children draw at the edge |

`b.spacer()` is an empty box that grows: it pushes what follows to the end.

**Distances** come from a scale: `.tiny` is 2 pixels, `.small` 4, `.medium` 8, `.large` 12, and
`.screen` 3, the gap between the parts of a standard screen. `.px(n)` gives any other.
[Why these numbers](../develop/system/components.md#layout-and-components).

## Who gets the room

1. Each child first gets the size of its content plus padding, or its fixed size.
2. Growing children share what is left. One whose content needs more keeps the size of its content,
   unless it ends in dots or is clipped.
3. Across the row or column, a child is stretched, unless the parent aligns it.
4. When parts side by side need more than there is, the last text that ends in dots and doesn't grow
   gives way. So a value that is too wide for its row ends in `...` inside it.

A spacer counts as a child, so it brings a gap on each side.

## How much fits

The display has 320 by 170 pixels. Between the bars, the body has 312 by 130, with small margins
around it. `.layout = .edge_to_edge` in the screen gives it the whole room between the bars.

| Part | Height in pixels | In Zig |
| --- | --- | --- |
| the body | 130 | `kit.ui.body_height` |
| a row of a list | 26 | `kit.ui.row_height` |
| a compact row, tab or button | 18 | `kit.ui.compact_height` |
| a dense row | 16 | `kit.ui.dense_height` |
| a text field | 23 | `kit.ui.field_height` |

Use the names, not the numbers. `kit.ui.roomLeft(&.{kit.ui.field_height})` is the height left under
a text field, and `kit.ui.rowsThatFit(room, kit.ui.row_height)` says how many whole rows fit there.
Give that number to a list as `ListState.rows`. Then its keys page by the rows that show.

**Too long?** The title has 22 cells (`kit.ui.title_room`) and ends a longer text in `~`. A row of a
list ends a long label in `...` and keeps its value whole. For a path as the title,
`.title_fit = .{ .keep = .end }` keeps the end, and a suffix such as Terminal's `" 40 EN"` stays
whole. `kit.fit(text, cells, .{}, &buffer)` cuts any other text by the same rule. A Chinese
character takes two cells.

## The look of a selected part

A box of your own can look selected as a row of a list does: `b.selectable(box, selected)`.
`b.selectableTile` gives it the look of a tile of Home. Text and icons inside follow. For a part
with a colour of its own, take `b.selectedRole(selected, .icon)` as its colour, so that it stays
readable on a filled box.

## Draw something yourself

`b.paint(data, draw)` gives you a place in the layout, and calls your function with the canvas, the
place and the theme. Give it a size, or let it grow. The data is copied; for large data pass a
pointer. To draw the whole screen yourself, see
[Every pixel yourself](how-an-app-works.md#every-pixel-yourself).

## How long things last

- **Your app** keeps its state from frame to frame.
- **An element** lasts one frame. Build it again where you need it, in a function that takes the
  builder and returns a `kit.Element`.
- **Text** given to `b.text` and to components is copied, so it may be in a local buffer. `b.format`
  prints text for a title or a row. `b.borrowText` takes text without a copy: it must stay where it
  is until the frame is painted.
- **What a value points to** must stay too, such as an icon, a text field or the state of a list.

## Limits

The kit works with buffers of a fixed size, so it never runs out of memory while it draws:

| In a frame | At most |
| --- | --- |
| elements | 256 |
| text and data for drawings | 8 KiB |
| hints | 8, and 16 more keys in the help |
| layers, such as a menu, a sheet or a dialog | 6. One is kept for a dialog, so a question always shows |
| text fields | 8 |

Real screens stay far below: Search uses about 20 elements, Settings 36.

Past a limit the kit draws what fits, and a small square shows in the top right corner when elements
or text ran out. Your app's log names the limit once, what to do, and the screen:

```text
kit: 256 elements in a frame are used up; build only the rows in view, such as with listWindow (in calc rad real EN)
```

When the bar has no room for all hints, it keeps the last one, usually Esc, and as many from the
start as fit.

## Mistakes in a frame

An element from an earlier frame, one that is used in two places, or a sheet beside an element that
isn't shown is left out. A column whose parts are higher than its room reaches past its end. The log
says once which mistake it was, unless the app was built without checks (`fast` or `small`).

In a test, `ui.problem` has the mistake, such as `.overflow`, and `kit.limits.take()` the limits
that were reached. `ui.listedRows(&buffer)` and `ui.findRow("Volume")` give the rows that a list
shows, with label, value and place.

Next: [Component reference](components.md). Back to [Make apps](README.md)

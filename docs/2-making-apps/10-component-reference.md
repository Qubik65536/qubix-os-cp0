# Component Reference

Every component of the kit: its defaults, what it answers, its keys and hints, and its limits. For a
lesson, see [Screens](03-screens.md); to see them at work, open [The Demo Catalogue](09-demo-catalogue.md).

- **`ui.` is `b.` in your view.** A view that returns a screen makes the same components from its
  builder, such as `b.list`. Two options differ there: `.density = .compact` or `.dense` for a list,
  and `.check = .on` or `.mixed` for a checkbox.
- **C++, Rust and OCaml** have the same parts with names in their own style, such as `move_by` and
  `List_state`.
- **The tables match the source.** Each piece of code in a row is in a file that the row links to. A
  test checks it, and that no component is missing.

**States.** Your app keeps them, gives them the keys, and decides what a change does, such as saving
a setting. Each takes only its own keys and gives the rest back, so Esc and Ctrl+C stay yours. When
you move a key, its hint moves too.

| State | Defaults | Answers | Keys and Hints | Limits |
| --- | --- | --- | --- | --- |
| [`ListState`](../../kit/ui/keys.zig) | `selected: usize = 0`, `rows: usize = 0` (every row shows), `scroll: Scroll = .last_row`, `wrap: bool = false`, `typing: bool = false`. | `select: usize`, `confirm: usize` or `cancel`, or null when nothing changed; `moveBy` moves by a page and stops at the ends. | `.group(.up, .down, "select")`, `.open = .press(.enter, "open")`, `.back = .press(.esc, "back")`: f/x select, ent open, esc back. F/X repeat; with `typing` only the arrows move. No hint to move or open in an empty list. | Its own none. Through the [C interface](../../kit/include/qubix.h) a list takes `QUBIX_MAX_LIST_ITEMS = 512` rows at once: build a long one with `qubix_ui_list_window`. |
| [`TabsState`](../../kit/ui/keys.zig) | `selected: usize = 0`, `wrap: bool = true`, `vertical: bool = false`, `disabled: bool = false`, `pages: bool = false`, `typing: bool = false` | `select: usize`, or `disabled` for a key that would have moved it. | `.group(.previous, .next, "switch")`: z/c switch, or F/X when `vertical`. With `pages` also `.group(.previous, .next, "page")`: l/m page, with or without Fn, and a held key stops at the ends. With `typing` only the arrows, Page Up and Page Down move. No hint while disabled or with fewer than two. | `QUBIX_MAX_LABELS = 32` labels through the [C interface](../../kit/include/qubix.h). |
| [`SliderState`, `StepperState`](../../kit/ui/controls.zig) | `min: i32 = 0`, `max: i32 = 100`, `step: i32 = 1`, `disabled: bool = false`; `init` starts a value outside the limits at the nearest one. | `.changed`, `.used` at a limit or while disabled, `.ignored`. | `.less = .repeatable(.left, "-")`, `.more = .repeatable(.right, "+")`: z -, c +, both repeat. No hint while disabled. | A value of `i32`; a step saturates. |
| [`SwitchState`, `CheckboxState`](../../kit/ui/controls.zig) | `value: bool = false`, `disabled: bool = false` | `.changed`, `.used` While Disabled, `.ignored` | `.toggle = .press(.enter, "toggle")`: ent toggle, once for each press. No hint while disabled. | None |
| [`ChoiceState`](../../kit/ui/controls.zig) | `value: usize = 0`, `wrap: bool = true`, `disabled: bool = false`; the labels must last as long as the state. | `.changed`, `.used`, `.ignored` | `.group(.previous, .next, "choose")`: z/c choose. No hint while disabled or with fewer than two. | None |
| [`TextField`](../../kit/text_field.zig) | `limit: usize = capacity`, `wrap: bool = false`, English Input | `pub const Outcome = enum { ignored, used, changed };` | Characters and Space type, Backspace and Delete remove, Fn+Z and Fn+C move, Ctrl+Space switches to Pinyin and back, unless the field is from `initSecret`, for a password. Its hints replace the screen's while a word is spelled. | `pub const capacity = 256;` bytes, and `pub const max_fields = 8;` fields drawn in a frame ([paint.zig](../../kit/ui/paint.zig)). |
| [`Confirmation`](../../kit/ui/confirmation.zig) | `default_choice: Choice,` with no default: each caller names it; `order: Order = .cancel_first`, `escape: Choice = .cancel`, `confirm_disabled: bool = false`. | `pub const Outcome = enum { pending, cancelled, confirmed };`. The app keeps it while it is open, and it takes every key. | `.group(.previous, .next, "move")`, `.choose = .press(.enter, "choose")`, `.escape = .press(.esc, "")`: z/c move, ent choose, and esc with the escape answer, such as esc keep. Only a key pressed while it is open counts. | Esc's hint keeps `escape_hint: [16]u8 = undefined` bytes of the answer. |
| [`Form`](../../kit/ui/form.zig) | The first field has the focus; each field starts as declared. | `pub const Event = union(enum) { ignored, used, changed: Name };`. The form keeps the controls; the screen decides when to apply a change. | `.group(.previous, .next, "field")`, `.tab = .press(.tab, "")`: f/x field, then the focused control's hints. Only the arrows move while a text field has the letters. | Fields are declared at compile time: `"a form needs a field"`. |
| [`Navigation`, `MenuApp`](../../kit/ui/navigation.zig) | `current: ?Id = null`: the home, or the menu, has the screen; `screens: Screens = .{}`, one state for each page. | `handleKey` gives what is left of the open page's action, or null for the home's key. Back closes the page, from a key or a tick. | MenuApp: `.relabel(.back, "quit")` on the list's keys: f/x select, ent open, esc quit. A closed page gets no time. | Pages are declared at compile time. |
| [`Bindings`](../../kit/ui/bindings.zig) | `repeats: bool = false`: a `.press` acts once for each press, a `.repeatable` also while held. | `match` gives the action of the first binding a key acts on, or null. | `remap` moves a key and its hint, `relabel` and `group` change only the hint. | `pub const max_hints = 8;` Hints |
| [`HeldKeys`](../../kit/held_keys.zig) | Follows no key. | `filter` gives a key, or null for one pressed before; `handOver` gives the releases of the keys still down. | None of its own. | `pub const capacity = 8;` keys at once; the oldest goes. |

**Components.** They only draw and take no keys. Your app keeps what they show, such as a list state
or a `bool`. What is past a limit is left out, and [the log says so](08-layout.md#limits).

| Component | Defaults | What It Shows | Limits |
| --- | --- | --- | --- |
| [Every component](../../kit/ui/ui.zig) | Laid Out by the Kit, in the Theme's Roles | What its arguments say. | `pub const max_elements = 256;` elements and `pub const max_bytes = 8192;` bytes of text in a frame. |
| [`ui.list`, `ui.listWindow`, `ui.listRow`](../../kit/ui/components.zig) | `scroll_bar: bool = false`, `compact: bool = false`, `dense: bool = false`, `disabled: bool = false`; A Row's `value: ?[]const u8 = null`, `icon: ?icons.Icon = null` | A `ListState`'s rows in view; `listWindow` takes only those rows and the number of all. | Rows through the C interface, as `ListState`. |
| [`ui.tabs`](../../kit/ui/components.zig) | `style: TabStyle = .plain` | A `TabsState`'s choice; counts beside the labels. | Labels, As `TabsState` |
| [`ui.menu`](../../kit/ui/menu.zig) | None | Actions as compact rows, a `TabsState`'s focus selected, muted when `state.disabled`. | Labels, As `TabsState` |
| [`ui.select`](../../kit/ui/select.zig) | `open: ?*const keys.TabsState = null, disabled: bool = false` | The saved choice; while open, a menu in a layer of its own. | Labels, As `TabsState` |
| [`ui.button`](../../kit/ui/components.zig) | `primary: bool = false, disabled: bool = false` | A Label | None |
| [`ui.checkbox`](../../kit/ui/components.zig) | `checked: bool = false, mixed: bool = false, disabled: bool = false` | A checkbox state's value, or mixed. | None |
| [`ui.radio`](../../kit/ui/components.zig) | `chosen: bool = false, disabled: bool = false` | One choice; a vertical `TabsState` keeps which. | None |
| [`ui.toggleSwitch`](../../kit/ui/components.zig) | `label: []const u8 = "", disabled: bool = false` | A switch state's value. | None |
| [`ui.slider`](../../kit/ui/components.zig) | `disabled: bool = false` | A percentage, `@min(percent, 100)`, such as a slider state's. | None |
| [`ui.progress`](../../kit/ui/components.zig) | `caption: []const u8 = "", muted: bool = false` | A percentage of known work. | None |
| [`ui.spinner`](../../kit/ui/components.zig) | None | Running or still, at an angle the app turns on its ticks. | None |
| [`ui.badge`](../../kit/ui/components.zig) | `dot: bool = false, disabled: bool = false` | A count; nothing at 0. | `"99+"` Above 99 |
| [`ui.keyBadge`](../../kit/ui/components.zig) | None | A key as the hint bar shows it. | None |
| [`ui.emptyState`](../../kit/ui/components.zig) | `detail: []const u8 = ""` | What an empty list says. | None |
| [`ui.input`](../../kit/ui/components.zig) | None | A `TextField`; `ui.focus = field;` gives it the candidates and a word's hints. | Fields, As `TextField` |
| [`ui.scrollBar`](../../kit/ui/components.zig) | None | The part of a long list in view, and nothing when every row shows. | A thumb of `@min(height, @max(6, @divTrunc(height * visible, total)))` pixels. |
| [`ui.tile`](../../kit/ui/components.zig) | None | An icon and a name, as on Home; `.size(102, 62)`. | None |
| [`Marquee`](../../kit/marquee.zig) | `elapsed_ms: u32 = 0` | `offset(hidden)`, how far a line that is too long has moved, and `tickInterval(hidden)`, null when it fits. | Rests 1 s at each end, 30 pixels a second between; `restart` it for another line. |
| [`ui.pair`, `ui.descriptionList`](../../kit/ui/components.zig) | `label_width: ?i32 = null, selected: bool = false`; A List's `selected: ?usize = null` | Labels and values in two columns. | Pairs, as labels through the C interface. |
| [`ui.selectable`, `ui.selectableTile`, `ui.selectedRole`](../../kit/ui/components.zig) | None | The selected look on a box of the app's own, filled or framed as the theme says. | None |
| [`ui.accordion`](../../kit/ui/accordion.zig) | `selected: bool = false, disabled: bool = false` | A header, and the body when open. | None |
| [`ui.alert`](../../kit/ui/alert.zig) | `failed: bool = false` | A title and a message until the app dismisses it. | None |
| [`ui.chart`](../../kit/ui/chart.zig) | `cursor: ?usize = null`, `threshold: ?i32 = null`, `style: ChartStyle = .bars`, `gap: Space = .medium`, `guides: []const Guide = &.{}`, `unlit: Role = .main`, `disabled: bool = false` | Values between `low` and `high`; a missing sample leaves a gap. With `.gap = .tiny` 30 or more bars fit. A guide is a quiet dotted line at a value with a short label at its left. `unlit` colours the values that neither the cursor nor the threshold lights. | `pub const max_values = 128;` Values, `pub const max_guides = 4;` Guides |
| [`ui.table`](../../kit/ui/table.zig) | `selected: ?usize = null`, `compact: bool = false`, `disabled: bool = false` | Rows of cells under column titles; columns that don't fit are left out from the end. | `pub const max_columns = 16;` columns, and `QUBIX_MAX_TABLE_ROWS = 64` rows through the [C interface](../../kit/include/qubix.h). |
| [`ui.rating`](../../kit/ui/rating.zig) | `disabled: bool = false` | How many of the most stars are lit. | None |
| [`ui.steps`](../../kit/ui/steps.zig) | `failed: ?usize = null, disabled: bool = false` | The steps done, the current one and those to come. | Names, as labels through the C interface. |
| [`ui.skeleton`](../../kit/ui/skeleton.zig) | None | A bar as wide as a number of characters, while text loads. | None |
| [`ui.splitView`](../../kit/ui/split_view.zig) | `share: u8 = 50`, `stacked: bool = false`, `disabled: bool = false` | Two panes that share the room. | None |
| [`ui.prompt`](../../kit/ui/prompt.zig) | `cursor: usize = 0` | A shell line: what was typed and what comes next. | ASCII, one cell a byte. |
| [`b.stepper`, `b.choice`](../../kit/ui/builder.zig) | None | A `StepperState`'s number between marks, or a `ChoiceState` as a segmented control. | None |

**Layers.** Your app names them, and the kit places them, in this order: sheets, popovers and open
menus, then a dialog, then a notification. A dialog always has its room.

| Layer | Where | Keys | Limits |
| --- | --- | --- | --- |
| [`ui.dialog`, `ui.confirmation`](../../kit/ui/ui.zig) | In the middle, alone between the bars. | Those of its `Confirmation` or `TabsState`, whose hints replace the screen's. | A layer of its own, always kept. |
| [`ui.notification`](../../kit/ui/ui.zig) | Along the top of the content, a compact control high; it waits while a dialog is open. | None: the focus stays where it was. | One line, cut with ... |
| [`ui.sheet`, `ui.popover`, `ui.menuLayer`](../../kit/ui/ui.zig) | Over the bottom of an element, beside it, or under or over a field where there is more room. | Those of the screen's state. | `const max_overlays = 6;` layers in a frame, one kept for a dialog. |

**Next:** [Helper Reference](11-helper-reference.md) · **Back:** [Making Apps](README.md)

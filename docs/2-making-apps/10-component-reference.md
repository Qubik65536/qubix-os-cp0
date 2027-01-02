# Component Reference

This page lists every component of the kit, with its defaults, what it answers, its keys and hints,
and its limits. For a lesson, see [Screens](03-screens.md). To see them at work, open
[The Demo Catalogue](09-demo-catalogue.md).

- **`ui.` is `b.` in your view.** A view that returns a screen makes the same components from its
  builder, such as `b.list`. Two options differ there: `.density = .compact` or `.dense` for a list,
  and `.check = .on` or `.mixed` for a checkbox. The layers aren't in the builder. They are
  [fields of the screen](#layers-in-a-screen).
- **C++, Rust and OCaml** have the same parts with names in their own style, such as `move_by` and
  `List_state`.
- **The tables match the source.** Each piece of code in a row is in a file that the row links to. A
  test checks it, and that no component is missing.

**States.** Your app keeps them, gives them the keys, and decides what a change does, such as saving
a setting. Each takes only its own keys and gives the rest back, so Esc and Ctrl+C stay yours. When
you move a key, its hint moves too.

| State | Defaults | Answers | Keys and Hints | Limits |
| --- | --- | --- | --- | --- |
| [`ListState`](../../kit/ui/keys.zig) | `selected: usize = 0`, `rows: usize = 0`, `scroll: Scroll = .last_row`, `wrap: bool = false`, `typing: bool = false`. With 0 rows, every row shows. | It answers `select: usize`, `confirm: usize` or `cancel`, or null when nothing changed. `moveBy` moves by a page and stops at the ends. | `.group(.up, .down, "Select")`, `.open = .press(.enter, "Open")`, `.back = .press(.esc, "Back")`. The hints are F/X Select, Ent Open, Esc Back. F and X repeat, and with `typing` only the arrows move. An empty list has no hint to move or open. | It has no limit of its own. Through the [C interface](../../kit/include/qubix.h) a list takes `QUBIX_MAX_LIST_ITEMS = 512` rows at once. Build a long one with `qubix_ui_list_window`. |
| [`TabsState`](../../kit/ui/keys.zig) | `selected: usize = 0`, `wrap: bool = true`, `vertical: bool = false`, `disabled: bool = false`, `pages: bool = false`, `typing: bool = false` | It answers `select: usize`, or `disabled` for a key that would have moved it. | `.group(.previous, .next, "Switch")`. The hint is Z/C Switch, and the keys are F and X when `vertical`. With `pages` there is also `.group(.previous, .next, "Page")`, which is L/M Page, with or without Fn, and a held key stops at the ends. With `typing` only the arrows, Page Up and Page Down move. There is no hint while disabled or with fewer than two tabs. | It takes `QUBIX_MAX_LABELS = 32` labels through the [C interface](../../kit/include/qubix.h). |
| [`SliderState`, `StepperState`](../../kit/ui/controls.zig) | `min: i32 = 0`, `max: i32 = 100`, `step: i32 = 1`, `disabled: bool = false`. `init` starts a value outside the limits at the nearest one. | They answer `.changed`, `.used` at a limit or while disabled, or `.ignored`. | `.less = .repeatable(.left, "-")`, `.more = .repeatable(.right, "+")`. The hints are Z - and C +, and both keys repeat. There is no hint while disabled. | The value is an `i32`, and a step saturates. |
| [`SwitchState`, `CheckboxState`](../../kit/ui/controls.zig) | `value: bool = false`, `disabled: bool = false` | They answer `.changed`, `.used` while disabled, or `.ignored`. | `.toggle = .press(.enter, "Toggle")`. The hint is Ent Toggle, and Enter acts once for each press. There is no hint while disabled. | None |
| [`ChoiceState`](../../kit/ui/controls.zig) | `value: usize = 0`, `wrap: bool = true`, `disabled: bool = false`. The labels must last as long as the state. When there are fewer than before, the last one shows, and `label()` is empty when there are none. | It answers `.changed`, `.used` or `.ignored`. | `.group(.previous, .next, "Choose")`. The hint is Z/C Choose. There is no hint while disabled or with fewer than two choices. | None |
| [`TextField`](../../kit/text_field.zig) | `limit: usize = capacity`, `wrap: bool = false`. The field starts with English input. | It answers `pub const Outcome = enum { ignored, used, changed };`. | Characters and Space type, Backspace and Delete remove, Fn+Z and Fn+C move, Ctrl+Space switches to Pinyin and back, unless the field is from `initSecret`, for a password. Its hints replace the screen's while a word is spelled. | A field takes `pub const capacity = 256;` bytes, and a frame draws `pub const max_fields = 8;` fields ([paint.zig](../../kit/ui/paint.zig)). |
| [`Confirmation`](../../kit/ui/confirmation.zig) | `default_choice: Choice,` has no default, so each caller names it. The others are `order: Order = .cancel_first`, `escape: Choice = .cancel`, `confirm_disabled: bool = false`. | It answers `pub const Outcome = enum { pending, cancelled, confirmed };`. The app keeps it while it is open, and it takes every key. | `.group(.previous, .next, "Move")`, `.choose = .press(.enter, "Choose")`, `.escape = .press(.esc, "")`. The hints are Z/C Move, Ent Choose, and Esc with the escape answer, such as Esc Keep. Only a key pressed while it is open counts. | The hint of Esc shows up to `const max_hint = 16;` bytes of the answer. |
| [`Form`](../../kit/ui/form.zig) | The first field has the focus, and each field starts as declared. | It answers `pub const Event = union(enum) { ignored, used, changed: Name };`. The form keeps the controls, and the screen decides when to apply a change. | `.group(.previous, .next, "Field")`, `.tab = .press(.tab, "")`. The hints are F/X Field, then those of the focused control. Only the arrows move while a text field has the letters. | Fields are declared at compile time. Without one the build says `"a form needs a field"`. |
| [`Navigation`, `MenuApp`](../../kit/ui/navigation.zig) | `current: ?Id = null` means that the home, or the menu, has the screen. `screens: Screens = .{}` has one state for each page. | `handleKey` gives what is left of the open page's action, or null for the home's key. Back closes the page, from a key or a tick. `open` closes the page that is open first, also when it is the same one. | MenuApp uses `.relabel(.back, "Quit")` on the list's keys. The hints are F/X Select, Ent Open, Esc Quit. A closed page gets no time. | Pages are declared at compile time. |
| [`Bindings`](../../kit/ui/bindings.zig) | `repeats: bool = false`. A `.press` acts once for each press, and a `.repeatable` also while held. | `match` gives the action of the first binding a key acts on, or null. | `remap` moves a key and its hint, `relabel` and `group` change only the hint. | It gives up to `pub const max_hints = 8;` hints. |
| [`HeldKeys`](../../kit/held_keys.zig) | It follows no key. | `filter` gives a key, or null for one pressed before. `handOver` gives the releases of the keys still down. | It has none of its own. | It follows `pub const capacity = 8;` keys at once. With one more, the oldest goes. |

**Components.** They only draw and take no keys. Your app keeps what they show, such as a list state
or a `bool`. What is past a limit is left out, and [the log says so](08-layout.md#limits).

| Component | Defaults | What It Shows | Limits |
| --- | --- | --- | --- |
| [Every component](../../kit/ui/ui.zig) | The kit lays them out, in the roles of the theme. | They show what their arguments say. | A frame takes `pub const max_elements = 256;` elements and `pub const max_bytes = 8192;` bytes of text. |
| [`ui.list`, `ui.listWindow`, `ui.listRow`](../../kit/ui/components.zig) | `scroll_bar: bool = false`, `compact: bool = false`, `dense: bool = false`, `disabled: bool = false`. A row has `value: ?[]const u8 = null` and `icon: ?icons.Icon = null`. | They show the rows of a `ListState` that are in view. `listWindow` takes only those rows and the number of all. | Through the C interface, rows have the limit of `ListState`. |
| [`ui.tabs`](../../kit/ui/components.zig) | `style: TabStyle = .plain` | It shows the choice of a `TabsState`, with counts beside the labels. | Labels have the limit of `TabsState`. |
| [`ui.menu`](../../kit/ui/menu.zig) | None | It shows actions as compact rows. The focus of a `TabsState` is selected, and the menu is muted when `state.disabled`. | Labels have the limit of `TabsState`. |
| [`ui.select`](../../kit/ui/select.zig) | `open: ?*const keys.TabsState = null, disabled: bool = false` | It shows the saved choice, and while open a menu in a layer of its own. | Labels have the limit of `TabsState`. |
| [`ui.button`](../../kit/ui/components.zig) | `primary: bool = false, disabled: bool = false` | It shows a label. | None |
| [`ui.checkbox`](../../kit/ui/components.zig) | `checked: bool = false, mixed: bool = false, disabled: bool = false` | It shows the value of a checkbox state, or mixed. | None |
| [`ui.radio`](../../kit/ui/components.zig) | `chosen: bool = false, disabled: bool = false` | It shows one choice. A vertical `TabsState` keeps which. | None |
| [`ui.toggleSwitch`](../../kit/ui/components.zig) | `label: []const u8 = "", disabled: bool = false` | It shows the value of a switch state. | None |
| [`ui.slider`](../../kit/ui/components.zig) | `disabled: bool = false` | It shows a percentage, `@min(percent, 100)`, such as that of a slider state. | None |
| [`ui.progress`](../../kit/ui/components.zig) | `caption: []const u8 = "", muted: bool = false` | It shows a percentage of known work. | None |
| [`ui.spinner`](../../kit/ui/components.zig) | None | It shows that work is running, or stands still. The app turns its angle on its ticks. | None |
| [`ui.badge`](../../kit/ui/components.zig) | `dot: bool = false, disabled: bool = false` | It shows a count, and nothing at 0. | It shows `"99+"` above 99. |
| [`ui.keyBadge`](../../kit/ui/components.zig) | None | It shows a key as the hint bar does. | None |
| [`ui.emptyState`](../../kit/ui/components.zig) | `detail: []const u8 = ""` | It shows what an empty list says. | None |
| [`ui.input`](../../kit/ui/components.zig) | None | It shows a `TextField`. `ui.focus = field;` gives it the candidates and the hints of a word. | Fields have the limit of `TextField`. |
| [`ui.scrollBar`](../../kit/ui/components.zig) | None | It shows which part of a long list is in view, and nothing when every row shows. | The thumb is as much of the track as shows of the list, and at least 6 pixels high. |
| [`ui.tile`](../../kit/ui/components.zig) | None | It shows an icon and a name, as on Home. Its size is `.size(102, 62)`. | None |
| [`Marquee`](../../kit/marquee.zig) | `elapsed_ms: u32 = 0` | `offset(hidden)` says how far a line that is too long has moved, and `tickInterval(hidden)` is null when the line fits. | It rests 1 s at each end, and moves 30 pixels a second between. Use `restart` for another line. |
| [`ui.pair`, `ui.descriptionList`](../../kit/ui/components.zig) | `label_width: ?i32 = null, selected: bool = false`. A list has `selected: ?usize = null`. | They show labels and values in two columns. | Through the C interface, pairs have the limit of labels. |
| [`ui.selectable`, `ui.selectableTile`, `ui.selectedRole`](../../kit/ui/components.zig) | None | They give a box of the app's own the selected look, filled or framed as the theme says. | None |
| [`ui.accordion`](../../kit/ui/accordion.zig) | `selected: bool = false, disabled: bool = false` | It shows a header, and the body when open. | None |
| [`ui.alert`](../../kit/ui/alert.zig) | `failed: bool = false` | It shows a title and a message until the app dismisses it. | None |
| [`ui.chart`](../../kit/ui/chart.zig) | `cursor: ?usize = null`, `threshold: ?i32 = null`, `style: ChartStyle = .bars`, `gap: Space = .medium`, `guides: []const Guide = &.{}`, `unlit: Role = .main`, `disabled: bool = false` | It shows values between `low` and `high`. A missing sample leaves a gap. With `.gap = .tiny` 30 or more bars fit. A guide is a quiet dotted line at a value with a short label at its left. `unlit` colours the values that neither the cursor nor the threshold lights. | It takes `pub const max_values = 128;` values and `pub const max_guides = 4;` guides. |
| [`ui.table`](../../kit/ui/table.zig) | `selected: ?usize = null`, `compact: bool = false`, `disabled: bool = false` | It shows rows of cells under column titles. Columns that don't fit are left out from the end. | It takes `pub const max_columns = 16;` columns, and `QUBIX_MAX_TABLE_ROWS = 64` rows through the [C interface](../../kit/include/qubix.h). |
| [`ui.rating`](../../kit/ui/rating.zig) | `disabled: bool = false` | It shows how many of the most stars are lit. | None |
| [`ui.steps`](../../kit/ui/steps.zig) | `failed: ?usize = null, disabled: bool = false` | It shows the steps done, the current one and those to come. | Through the C interface, names have the limit of labels. |
| [`ui.skeleton`](../../kit/ui/skeleton.zig) | None | It shows a bar as wide as a number of characters, while text loads. | None |
| [`ui.splitView`](../../kit/ui/split_view.zig) | `share: u8 = 50`, `stacked: bool = false`, `disabled: bool = false` | It shows two panes that share the room. | None |
| [`ui.prompt`](../../kit/ui/prompt.zig) | `cursor: usize = 0` | It shows a shell line: what was typed and what comes next. | It takes ASCII, with one cell for each byte. |
| [`b.stepper`, `b.choice`](../../kit/ui/builder.zig) | None | They show the number of a `StepperState` between marks, or a `ChoiceState` as a segmented control. | None |

**Layers.** Your app names them, and the kit places them, in this order: sheets, popovers and open
menus, then a dialog, then a notification. A dialog always has its room.

| Layer | Where | Keys | Limits |
| --- | --- | --- | --- |
| [`ui.dialog`, `ui.confirmation`](../../kit/ui/ui.zig) | They are in the middle, alone between the bars. | They use the keys of their `Confirmation` or `TabsState`, whose hints replace the screen's. | They have a layer of their own, which is always kept. |
| [`ui.notification`](../../kit/ui/ui.zig) | It is along the top of the content, as high as a compact control, or higher for more lines. It waits while a dialog is open. | It takes no keys, and the focus stays where it was. | A long message wraps, and takes the small font when it has many lines. So 350 characters always show. Your app takes it away again: [`kit.readingMs`](../../kit/text.zig) says how long somebody needs to read it. |
| [`ui.sheet`, `ui.popover`, `ui.menuLayer`](../../kit/ui/ui.zig) | They are over the bottom of an element, beside it, or under or over a field where there is more room. | They use the keys of the screen's state. | A frame has `const max_overlays = 6;` layers, and one is kept for a dialog. |

## Layers in a Screen

The functions in the table above are for [the older form of a view](07-how-an-app-works.md#the-older-form-of-a-view).
A view that returns a `kit.Screen` gives each layer as a field, and null while it is closed:

| In the Older Form | In a Screen |
| --- | --- |
| `ui.confirmation(question)` | `.modal = b.dialog(question)` brings the hints of the question too. |
| `ui.dialog(message, answers, focus)` | `.modal = .{ .content = b.dialogBox(message, answers, focus), .hints = hints }` |
| `ui.notification(message)` | `.notification = message` |
| `ui.sheet(over, content)` | `.sheet = .{ .over = over, .content = content }` |
| `ui.popover(beside, content)` | `.popover = .{ .beside = beside, .content = content }` |
| `ui.menuLayer(under, content, shown)` | `b.select(labels, saved, .{ .open = menu })` opens its own menu. A screen has no field for another menu layer. |

This view has all of them. Each shows while its state says so:

<!-- from ../../kit/ui/tests.zig -->
```zig
pub fn view(self: *const Places, b: kit.Builder) kit.Screen {
    const rows = b.list(&self.rows, &names, .{});
    const unit = b.select(&units, self.unit, .{ .open = if (self.menu) |*menu| menu else null });
    return .{
        .title = "Places",
        .body = b.column(.{ rows, unit }).gap(.screen),
        .sheet = if (self.shows_details) .{ .over = rows, .content = b.text("12 km away") } else null,
        .popover = if (self.shows_help) .{ .beside = unit, .content = b.text("For distances") } else null,
        .notification = self.message,
        .modal = if (self.question) |*question| b.dialog(question) else null,
    };
}
```

**Next:** [Helper Reference](11-helper-reference.md) · **Back:** [Making Apps](README.md)

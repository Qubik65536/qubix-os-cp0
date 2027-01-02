# Components

This page has the parts that screens are built from, such as lists, buttons and dialogs. It also has the rules that make every screen look and behave alike.
Source: [kit/ui](../../../kit/ui) and [widgets.zig](../../../kit/widgets.zig).

This page is for changing the kit. To use it in an app, read [Screens](../../2-making-apps/03-screens.md) and the
[Component Reference](../../2-making-apps/10-component-reference.md).

## What It Does Now

### Layout and Components

The [Ui](../../../kit/ui/ui.zig) builds a screen from elements: rows, columns, text, icons and components. A `view` says what is on the screen, and the kit places it and paints it. Every built-in app
uses it, except the games and the two shows for the season, which draw every pixel of their scenes themselves. All 72 demos of the [catalogue](17-app-templates.md#catalogue-entries) use it in four languages.

| Kind | Components |
| --- | --- |
| Lists | There are lists, also dense or as a window of a long one, rows with a coloured value or an icon, tables, menus, selects, accordions and description lists. |
| Controls | There are buttons, checkboxes, radio buttons, switches, sliders, steppers, ratings, text fields and tabs with counts. |
| To Look At | There are badges, key badges, tiles, progress bars, spinners, charts, steps, alerts, skeletons, empty states and split views. |
| Layers | There are dialogs, sheets, popovers and notifications. |

The [C interface](../../../kit/include/qubix.h) has all of it, and the C++, Rust and OCaml bindings wrap it in their own style.

### Component Reference

The [Component Reference](../../2-making-apps/10-component-reference.md) gives each component its defaults, who keeps its state, what it answers, its keys and hints, and its limits. `dune test` in `scripts/qubix` checks it against the kit, so it
can't drift. The [catalogue](17-app-templates.md#catalogue-coverage) shows each at work.

### Input and Layers

- **Layers have an order.** The body is painted first, then sheets, popovers and open menus, then a dialog, then a notification, which waits while a dialog is open.
- **A dialog stands alone** between the bars. The body behind it is cleared, and the title bar and the dialog's hints stay. It takes every key.
- **A select** opens its menu in a layer of its own, under the field or over it where there is more room, scrolled to the selected choice.
- **Notifications** take no keys. A message that is too long for one line wraps, and one with many lines takes the small font. So nothing that an app says is cut. It stays for at least as long as somebody needs to read it: one second, and one more for each 15 characters.
- **A text field** in a clipped pane is cut with it, while the candidates of a word show past the pane. Under a dialog it shows no cursor or candidates.

Who gets a key, and what happens to one that is held, is in [How Apps Run](15-how-apps-run.md#one-owner-for-each-press).

### Default Keys for Controls

`kit.SliderState`, `kit.StepperState`, `kit.SwitchState`, `kit.CheckboxState`, `kit.ChoiceState`, text fields, lists and tabs bring their keys, their repeats and their hints. A screen passes them the events.

- For example, a slider takes Z, C and the left and right arrows, and both repeat while held. It answers `.changed` only when the value moves, `.used` at a limit, and `.ignored` for keys such as Esc, which the screen handles.
- A switch or a checkbox turns over once for each press of Enter.
- A disabled control takes its keys, changes nothing and offers no hint. The screen says why.
- An app can give a control other keys. The hint changes with the key.

### Pages That Turn as on Home

An app with pages can turn them as [Home](01-home-screen.md) does: with L and M, with Fn+L and Fn+M (Page Up and Page Down), and round. `pages` in the state of tabs turns it on. The demo Page Dots shows it.

## Decisions

### Rules for Every Screen

They make every screen line up with Home and Search, and keep the code of a screen free of numbers. Apps take the numbers from the kit, such as `kit.ui.row_height` in Zig and `QUBIX_ROW_HEIGHT` in C, and never copy them.

| Placed by Hand | Built from the Rules |
| --- | --- |
| ![The demo Checkbox has its parts placed by hand.](../../pictures/layout-checkbox-before.png) | ![The same demo is built from the rules.](../../pictures/layout-checkbox-after.png) |

| Rule | Why |
| --- | --- |
| **Line Box:** A line of text is a box. It holds the capitals, 2 pixels above them and 2 below the baseline. It is 13 pixels high in the system font, 12 in the small one, 23 in the clock font. | The baseline is always at the same place, so centring the box centres the text, in a row, a bar or a button. |
| **Spacing** has four steps. *Tiny* is 2 pixels, between a frame and what it holds. *Small* is 4, for the side margin. *Medium* is 8, from the edge of a box to its text. *Large* is 12, between groups and in dialogs. | Distances are the same everywhere. A drawing of an app's own may use others. |
| **The content box** is 312 by 130 pixels, at x 4 and y 22. Its parts are 3 pixels apart. | The tiles of Home have the same gap. |
| **Full width lines up.** A list, a table or a progress bar gets no inset. A narrower control sits in the middle. | It lines up with what is above it. |
| **Heights** are 26 for a list row, 18 for a compact control such as a tab, 16 for a dense row, 23 for a text field, and 102 by 62 for a tile. | A row is two line boxes, and a compact control is as high as the title bar. A dense row is for a short list that must show every item, such as the eight Quick Controls. |
| **Equal parts** share the width with 3 pixels between them. | Three line up with the columns of Home. |
| **A selected row or tab** looks like the selected tile: filled or framed, as the theme says. The chosen part of a segmented control and the focused button of a dialog are filled with the main colour. | Each meaning has one look, so it is learnt once. `selectable` and `selectableTile` give a box of your own the same. |
| **Cut, never overlap.** A title has 22 cells. A longer one ends in `~`. A path keeps its end after `...`. A list label ends in `...`, and its value stays whole. | Nothing reaches into its neighbour. `kit.fit` is the one function for all: characters stay whole, a Chinese one takes two cells. |
| **A disabled control** keeps its place, in the disabled role: dimmer than text, but at least 3 to 1 against a tile and the background. | You see that it is there. A key that it ignores says why, such as `It's disabled, so nothing changes.`. |
| **Work in progress** shows a spinner or a bar, and a key that would start it again does nothing. | The state is always on the screen. |
| **The kit draws the bars and layers.** An app only names its title, hints, page dots, dialog and notification. | Every screen agrees. |
| **Behaviour is apart from looks.** States such as `ListState` take the keys. Components only draw what the state says. | |
| **The keyboard comes first.** F, X, Z, C or the arrows, Enter and Esc move through lists and tabs. Where a text field has the letters, only the arrows move. | |
| **A fresh press** opens, accepts, cancels, toggles or starts work. Moving, editing and adjusting may repeat. | A key held across a change of screen can't press a second control. |

### Pages, Questions and Hints

| Choice | Why |
| --- | --- |
| Turning pages is an option of `TabsState`, and no new component. | Pages and tabs are the same: one of a few is chosen. |
| One option, `pages`, for the letters and for the held key. | They belong together on Home. Two options would allow half of it, and each app would feel different. |
| It is off by default. | L and M may have another job in an app. |
| A held key stops at the first and last page, and a new press goes round. | So does Home. Nobody runs past the end. Tabs without `pages` still go round while a key is held. |
| `typing` goes with it, as in lists. | Beside a text field the letters type. Then only the arrows, Page Up and Page Down turn, and the hints say `Fn+L/M`. |
| The hint `L/M Page` comes after `Z/C Switch`. | Both work. Fn+H lists both, also when the bar has no room for one. |
| C got a function for it, `qubix_tabs_key_with`, and the interface stayed at revision 4. | New fields in `qubix_tabs_state` would ask every app for a new revision, for an option that it may not use. |
| Home and All Apps take the keys from the same function, `kit.pageForward`. | L and M have one definition. |
| The App Switcher stays as it is. | It has no pages. |
| A question must name the answer that is selected first. | Nobody forgets it: leaving out `default_choice` is a compile error in Zig. |
| Esc gives the cancel answer, unless the caller names the other one. | |
| Hints come from the key bindings. | Changing a key changes its hint in the same place. |

## How It Works

### What a View Returns

A `view` takes a `kit.Builder` and returns a `kit.Screen`: the title, the body, the hints and any layers of one frame. Every frame is built anew from the state of the app.

- The builder copies text into the frame, so a view can print into it.
- Build a fresh element for each use, and reuse the function that makes it. Every place that takes children takes one element, an optional one, or a tuple, array or slice.
- A mistake, such as an element from an earlier frame or one with two parents, leaves that part out. A build with safety checks reports it once.
- An older form of `view` takes the `kit.Ui` itself and returns nothing. Most built-in apps have it, and the kit draws both alike. In C++, Rust and OCaml a view returns the binding's `Screen`.

### Starting an App

`kit.run` takes the **root** of an app: the value that keeps its state and gets the keys. Each binding registers one root and keeps it between calls.

| Language | A Counter Alone | Tools, with Counter Inside |
| --- | --- | --- |
| Zig | `try kit.run(init, &counter);` | `try kit.run(init, &tools);` |
| C++ | `QUBIX_APP(Counter)` | `QUBIX_APP(Tools)` |
| Rust | `qubix::app!(Counter);` | `qubix::app!(Tools);` |
| OCaml | `Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()` | The Same with `Tools` |

Only the root registers. Tools holds its counter, passes input to it and decides which work goes on when you leave that screen. A root that draws its own frames, as the catalogue does, registers with
`QUBIX_RENDER_APP`, `qubix::render_app!` or `Qubix.App.mount_render`.

### Sharing Language Bindings

An app in C++, Rust or OCaml is built with the binding, the C header and the runtime of one kit: the one that its `build.zig.zon` names. It has no copy of the binding. Changing the kit and building again picks up the matching one.

The C interface has a revision number, `QUBIX_INTERFACE`, now 5. An app's `build.zig` names the revision that it was written for. A build for another one, or one that names none, stops before linking and says what to do. **Raise the number when
a change breaks existing apps**, such as new fields in a struct. A new function doesn't.

### Forms and Changes

`kit.Form` takes its fields once, each a label and a control, and keeps the focus.

- F and X move the focus and stop at the ends. Tab goes round. Z and C reach only the focused control.
- The focused control gets every event first, releases too. In a text field plain letters type. While a word is spelled in Pinyin every key is the word's.
- The focus moves at once. When X and C arrive before the next frame, C already adjusts the new field.
- A change comes back as an event with the name of the field, such as `.{ .changed = .brightness }`. The screen decides what to apply or save. Moving the focus, or C at the highest value, isn't a change.
- A field that the screen rejects gets the focus and a frame in the highlight colour.

### Questions

`kit.Confirmation` keeps the question and answers `.pending`, `.cancelled` or `.confirmed`. Each answer keeps its meaning if the buttons change places. While it is open it takes every key. One that is held from before, such as the
Enter that opened it, gives nothing until it is pressed again. An answer that can't be given keeps its place in the disabled colour, and Enter on it keeps the question open.

### Navigation

Screens and apps return the same `kit.Action`. `.back` leaves one screen, and at the root the app. `.quit` ends the app from any screen.

`kit.MenuApp` is a menu of a fixed set of screens, and `kit.Navigation` the part below it, for an app with a home of its own. Each entry keeps its own state, also when two use the same type of screen. Only the open one gets keys, frames and time. Work that must
go on behind a screen belongs to the app.

### Layout and Control Refinements

- **Rows That Fit:** `kit.ui.rowsThatFit(kit.ui.roomLeft(&.{kit.ui.field_height}), row_height)` says how many whole rows fit under a field. `ListState.rows` takes the answer, so drawing, scrolling and paging agree.
- **Parts that need more height** than their box are reported in a development build. Let one grow and clip.
- **A list** scrolls so that the selection is on its last row, as on Home, or only as far as it must. Its state stops at the ends, starts at the top when a query changes, and stays in view when the list gets shorter.
- **A scroll bar** has a thumb of at least 6 pixels, so 4 rows of 1,000 still show where they are.
- **A chart** has bars 8, 4 or 2 pixels apart, and narrows the gap until each bar keeps a pixel. With more samples than columns, each column shows the lowest and highest of its samples. A missing sample leaves a gap. Values that reach a threshold light up, and up to
  four dotted guide lines have their labels in a column of their own.
- **A table** keeps at least six cells for its first column, and leaves out the last columns that don't fit. So put the columns in order of importance.
- **A read-only field** shows its text without a cursor, with its corners in the disabled colour.
- **A theme without the disabled role** uses its text colour.
- **The hint bar** without room for every hint keeps the last one, usually Esc, and leaves room for the page dots.

### Limits

| Limit | Value |
| --- | --- |
| Elements in a Frame | 256 |
| Text and Drawing Data in a Frame | 8192 Bytes |
| Hints on a Screen, More Keys in Its Help | 8, 16 |
| Layers in a Frame | 6, with the Last Kept for a Dialog |
| Columns of a Table | 16 |
| Values and Guide Lines of a Chart | 128, 4 |

[qubix.h](../../../kit/include/qubix.h) has a few more for the other languages. When a limit is reached, the frame draws what fits, and a development build writes one line in the log: which limit, its size, what to do and on which screen.

## Tested

- **Headless:** The components are tested in Zig, C++, Rust and OCaml. `./qubix compare` finds the same pixels in all four. The limits are tested just below, at and above each. Charts are tested with 1, 35, 36 and 128 samples, and tables with 312, 160, 100 and 40 pixels.
- **Revisions of the C Interface:** The tests cover Christmas Tree as it was, a new app in each language, and a revision that doesn't match.
- **On the Device:** The disabled colour reads clearly. The catalogue's demos as a whole weren't tried there.

**Next:** [App Templates](17-app-templates.md) · **Back:** [Changing Qubix OS](../README.md)

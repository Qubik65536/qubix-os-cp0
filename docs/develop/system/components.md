# Components

## Component reference

**Built.** Each control demo shows its states along the top, the control in the middle and the
result of the last key under it. Notification shows its states at the bottom instead, so that its
banner, which takes the top of the content, covers nothing. Its guide, `Fn+H`, picks the state with `Z/C` and shows the use
case, keys, expected result, kind and source path in the language of the app. The demo keeps
every key but Esc, as an app would: `F/X` move through menus, lists and tables, `Z/C` across,
and letters type into a field, where Fn with the arrows moves. Fn+H never types. Leaving the
guide returns to the same state and value.

For example, press `C` to raise the slider from 70% to 80%. In its guide, `C` picks Fine; back
in the demo the same key adds one point. In Disabled it does nothing and says so. The Zig guide
points to `src/demos/slider.zig` in the generated project. Tested headless in each language,
with `./qubix compare` picking a state in every guide; not yet on the device.

**The controls.** They use the Qubix keyboard and theme, and draw with the kit's components;
the kind of each says whether the kit or the demo does the work.

| Category | Examples | Try it |
| --- | --- | --- |
| Actions | Button, checkbox, switch, clipboard, rating, toolbar | Press Enter twice while a save runs. Check that only one starts. |
| Fields | Slider, number input, radio, select, time field, colour picker, date picker | Choose one unit. Cancel a selection. Cross midnight. |
| Navigation | Tabs, menu, accordion, command, steps, scroll view | Expand a section. Type a command that doesn't exist, then delete it. |
| Feedback | Alert, progress, spinner, notification, badge, skeleton, message | Dismiss a notice. Compare loading, empty and loaded rows. |
| Views | Dialog, sheet, popover, image, editor, split view | Move focus inside a dialog. Cancel and check where focus returns. |
| Data | Table, tree, chart, virtual list, diff, description list | Jump to row 1,000 and page back, with only the rows in view made. |

Keep one entry and one example module per control. Index alternative names
and behaviours as search terms. `Choices` finds Radio, `Toggle` finds the
pressed state of Button, and `Confirmation` and `Focus trap` find Dialog. A focus trap keeps keyboard
focus inside an open dialog. Keep separate demos when the behaviour differs.
A checkbox marks an item for inclusion. A switch changes a setting immediately.

## Layout and components

**Built.** The kit's [Ui](../../../kit/ui/ui.zig) builds a screen from elements: rows,
columns, text, icons and components. An app says what is on the screen in `view`,
and the kit lays it out and paints it. All 72 demos of the catalogue use it, in Zig,
C++, Rust and OCaml, and `./qubix compare` finds the same pixels in all four. So do the
catalogue's own screens and every built-in app except the three games, which draw every
pixel themselves.

Its components are lists (whole, as a window of a long list, or dense), list rows with
a coloured value or an icon read at run time, tabs with counts, buttons, checkboxes,
radio buttons, switches, sliders, progress bars, badges, key badges, spinners, text
fields, tiles, label and value pairs, description lists, empty states, menus, selects,
steps, ratings, skeletons, alerts, accordions, tables, charts and split views. A chart
leaves a gap where a sample is missing, and can light the values that reach a threshold,
such as a trigger level. Its bars stand 8, 4 or 2 pixels apart, unlit ones can have another
colour role, and up to four quiet dotted lines carry a short label at their left. The layers are dialogs, sheets, popovers and notifications. The [C interface](../../../kit/include/qubix.h)
has all of it, with the measures below, and the C++, Rust and OCaml templates wrap it
in their own style.

| Placed by hand | Built from the rules |
| --- | --- |
| ![Checkbox demo with its parts placed by hand](../../pictures/layout-checkbox-before.png) | ![The same demo built from the rules below](../../pictures/layout-checkbox-after.png) |

These rules make every screen line up with Home and Search, and keep the code of a
screen free of numbers.

- **Line box.** Each line of text is a box: the capitals with 2 pixels above them and
  2 below the baseline. In the system font it is 13 pixels high, in the small font 12
  and in the clock font 23. The baseline is always at the same place in the box, so
  centring the box centres the text, in a list row, a bar or a button alike. Wrapped
  lines are one box apart.
- **Spacing scale.** Gaps and padding are one of four steps: *tiny* 2 pixels, between
  a frame and what it holds; *small* 4, the side margin and small parts that belong
  together; *medium* 8, from the edge of a box to its text and between the lines of a
  group; *large* 12, between groups and inside dialogs. Home, Search and the widgets
  already use these distances. A drawing of an app's own may use other numbers.
- **Standard screen.** The title bar at the top, the hint bar at the bottom, the
  content between them. The content box is 312 by 130 pixels at x 4, y 22: 4 pixels
  from the sides, 3 below the title bar's line and 1 above the hint bar's line, as the
  bar's badges keep. Its parts stack 3 pixels apart, like the tiles of Home. Calculator
  fills it exactly: four rows of history, a gap and its prompt of 23 pixels.
- **Full width lines up.** Content that fills the width, such as a list, a table or a
  progress bar, lines up with what is above it, such as the state tabs of a control: it
  gets no inset of its own. A narrower control sits in the middle.
- **Rows and heights.** A list row is 26 pixels, two line boxes. A compact control,
  such as a tab, a part of a segmented control or a dialog's button, is 18, as high as
  the title bar. A dense row is 16, for a short fixed list that must show every item,
  such as the eight Quick Controls. A text field is 23 and a tile 102 by 62. Equal parts share the width
  with 3 pixels between them, so three line up with the columns of Home. A list
  scrolls so that the selection is on its last row, as on Home; it can also scroll only
  as far as it must. Apps take these numbers from the kit, such as `kit.ui.row_height`
  in Zig and `QUBIX_ROW_HEIGHT` in the C header, and never copy them.
- **Selection and focus.** The selected row or tab looks like the selected tile:
  filled in a theme that fills, framed in one that frames. The chosen part of a
  segmented control and the focused button of a dialog are filled with the main
  colour. One look for each meaning, so it is learnt once. A box of an app's own, such
  as a row with a bar in it or a tile of buttons, takes the same look from the kit
  (`selectable` for a row, `selectableTile` for a tile), and a part with a colour of its
  own, such as an icon, turns to the text-on-main colour on a filled selection.
- **Cut, never overlap.** A title has a fixed share of the bar, 22 cells, so a clear
  space stays before the device status. A longer one ends in `~`, as a name on a tile
  does. A path keeps its end after `...`, so a deep folder shows its last name, and a
  suffix such as the input language stays whole. A list label too long for its row ends
  in `...`, and its value stays whole. One fitting rule serves titles, tiles, labels and
  the names in apps: characters stay whole, a Chinese one takes two cells, and the mark of
  a cut shrinks to the room, so nothing reaches into its neighbour.
- **Disabled and busy.** A disabled control is drawn in the disabled role and keeps
  its place: dimmer than text, but at least 3 to 1 against a tile and the background.
  A theme without the role uses its text colour. A key it ignores says why on the result line,
  such as `Disabled: no change`. Work in progress shows a spinner or a progress bar,
  and a key that would start it again does nothing. The state is always on the
  screen.
- **Layers belong to the kit.** An app names its title, hints, page dots, dialog and
  notification; the kit draws them in their places and on top. A text field's
  candidates, and its hints while a word is spelled, take over by themselves. No app
  places a bar or a dialog by hand, so every screen agrees.
- **Behaviour apart from looks.** `ListState`, `TabsState` and the controls take the
  keys and say what happened. Components only draw what the state says, in the colour
  roles of the theme.
- **Keyboard first.** F/X/Z/C or the arrows, Enter and Esc move through lists and
  tabs. Where a text field has the letters, only the arrows move.

## Starting an app

**Built.** Zig apps give their root to `kit.run`. Each C++, Rust and OCaml
binding registers one root at the app's entry point. The binding keeps that
state between calls and connects input, drawing and optional timers to the
existing C interface. An app with no timer needs no timer code. Back or Quit
at the root ends the app. Tested headless in each language's tests.

| Language | Standalone Counter | Tools with Counter inside |
| --- | --- | --- |
| Zig | `try kit.run(init, &counter);` | `try kit.run(init, &tools);` |
| C++ | `QUBIX_APP(Counter)` | `QUBIX_APP(Tools)` |
| Rust | `qubix::app!(Counter);` | `qubix::app!(Tools);` |
| OCaml | `Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()` | the same with `Tools` |

A root that draws its own frames, as the catalogue does, registers with
`QUBIX_RENDER_APP`, `qubix::render_app!` or `Qubix.App.mount_render`.

For example, a standalone app registers Counter. If Tools opens Counter,
only Tools registers with the kit. Tools holds the counter, forwards input
and decides which work continues when the user leaves that screen.

## Sharing language bindings

**Built.** Each C++, Rust and OCaml app is built with the binding from the
same kit as its C header and runtime, the kit that its `build.zig.zon`
names. New apps have one kit dependency and no copy of the binding. The
executable carries what it needs to run. Changing the kit and rebuilding
picks up the matching binding.

The C interface has a revision number, `QUBIX_INTERFACE`, now 4. An app's
`build.zig` names the revision it was written for. A build for another
revision, or one that names none, as an app with copied bindings does,
stops before linking and says which revisions and what to do. Older apps
with copied bindings can keep their matching kit until migrated. A build
changes none of the app's files. Revision 3 lets a tick end the app and tells the
root when the app leaves the front and comes back, in every language. Revision 4
gives charts a gap, a colour for unlit bars and guide lines. Tested with
the Christmas tree as it was, a new app in each language, and a revision that
doesn't match.

## What a view returns

**Built.** A screen's `view` takes a `kit.Builder` and
returns a `kit.Screen` for the current frame. The result shows the title,
body, key hints and any layers together. The builder constructs elements.
The kit lays out and paints the returned screen. Search, Settings and the
[Counter and Tools examples](../../../kit/examples/tools) use it, and Search and
Settings draw the same pixels as before. Tested headless.

For example, a counter row returns an element. Counter puts that element
in its screen's body. An app that opens Counter can return the whole screen
unchanged. The app keeps the count between frames.

Existing views that use `ui.add` and return `void` can migrate gradually.
Both forms use the same layout and drawing code during the transition.
In C++, Rust and OCaml a view returns the binding's `Screen` in the same
way, and the binding gives it to the kit. The templates' catalogues still
draw their own frames.

Use the standard body spacing once. A screen can opt into edge-to-edge
layout. The builder exposes the current theme and status for reading. It
copies temporary text into the frame. Borrowing stable data is explicit.
Build a fresh element at each use. Reuse the state and the function that
creates the element. Every place that takes children takes one element,
an optional one, or a tuple, array or slice of them. A mistake, such as an
element from an earlier frame or one given a second parent, leaves that
part out and is reported once in a build with safety checks.

## Input and layers

**Built: one owner for each press.** The runtime gives an app a key's repeats and its
release only after its press. So the Enter that opened an app, or a key held while another
program was in front, acts there only when it is pressed again. Leaving the front forgets
every key. A screen change inside an app hands the held keys over with `kit.HeldKeys`:
their repeats and release are dropped, and the screen that had them can end what they
started. A fresh press always counts, even when a release was lost. Lists, tabs and the app
switcher move while a key repeats, and open, close or go back only on a fresh press. They
leave keys with Ctrl or Alt to the app. Tested headless.

**Built in Zig: layers in order.** The body is painted first, then sheets,
popovers and open menus, then a dialog, then a notification, which waits
while a dialog is open. A dialog stands alone between the bars: the body
behind it is cleared to the background, since rows cut off around it only
clutter it and its question names what it asks about. The title bar and
the dialog's hints stay. A select opens its menu in a layer of its own,
under the field or over it where there is more room, scrolled to the
selected choice, so nothing later on the screen covers it. A clip cuts an
element's own drawing too, and a text field in a clipped pane is cut with
it while the candidates of a word show past the pane. Under a dialog, a
field shows no cursor or candidates. Tested headless, pixels included.

**The rules**, built as above. Follow each press until release or cancellation.
After system shortcuts, give the top active layer and its focused control
first use of the event. The input method handles composition keys and
releases before screen shortcuts. Re-evaluate focus after each event.
Cancel held gestures on focus loss. A key held across a screen change
cannot activate a second control.

Use a fresh press to open, accept, cancel, toggle or start work. Movement,
editing and continuous adjustments may repeat. A modal blocks the screen
behind it and restores the previous focus when closed. Notifications take
no keys. Keep the field within its clip. Its candidates can appear above
it while that field owns focus.

## Keyboard hints

**Built.** The kit generates the hints on a screen from
the active key bindings by default. Search and the Counter and Tools
examples use them. Tested headless. A binding pairs a key with its action
and label. Changing the key updates the hint in the same place.

For example, Enter shows `start` when Stopwatch is paused and `pause` while
it is running. When a dialog takes input, its hints replace the screen's
until it closes. An app can override the presentation, for example to
combine two directions into `f/x select`. An override leaves the keys and
their actions unchanged. Search shows Page Up and Page Down as one
`fn+l/m page` hint in this way. Hints written by hand still work.

## Default keys for controls

**Built.** Interactive controls supply their standard keys, repeat
behaviour and hints: `kit.SliderState`, `kit.StepperState`,
`kit.SwitchState`, `kit.CheckboxState`, `kit.ChoiceState`, text fields,
and lists and tabs. The screen or form forwards input to the focused
control. An app can override its bindings. A binding change updates both
the key and its hint. A label override changes only the hint. Tested
headless.

For example, a slider handles Z/C and the left and right arrows, and both
repeat while held. It applies its step and stays within its limits. It
reports `.changed` only when the value moves, `.used` at a limit and
`.ignored` for keys such as Esc or Ctrl+C, which the screen handles. The
app decides when to apply or save the value. A switch or a checkbox turns
over once for each press of Enter. A disabled control takes its keys,
changes nothing and offers no hint; the screen says why. Counter and
Inventory adjust their counts with a stepper.

## Pages that turn as on Home

**Built on Dec 22, 2026; tested headless in Zig, C++, Rust and OCaml.** An app with pages can turn them
as [Home](home.md) does: with `L` and `M`, with Fn+L and Fn+M (Page Up and Page Down), and round. The
developer turns it on, with `pages` in the state of tabs. The demo Page dots shows it, and
[Making apps](../../make/screens.md#pages) how to use it.

| Decision | Why |
| --- | --- |
| An option of `TabsState`, no new component | Pages and tabs are the same: one of a few is chosen. The state already goes round, has `wrap` to stop that, and gives hints |
| One option, `pages`, for the letters and for the held key | They belong together on Home. Two options would allow half of it, and each app would feel different |
| Off by default | `L` and `M` may have another job in an app. Nothing changes for apps that don't ask |
| A held key stops at the first and the last page, `Z` and `C` too. A new press goes round | So does Home. Nobody runs past the end. Tabs without `pages` still go round while a key is held |
| A second option, `typing`, as lists have it | Beside a text field the letters type. Then only the arrows, Page Up and Page Down turn, and the hints say `fn+l/m` |
| The hint `l/m page` comes after `z/c switch` | Both work, and Fn+H lists both, also when the bar has no room for one |
| The C interface got a function, `qubix_tabs_key_with`, and stays at revision 4 | New fields would change the layout of `qubix_tabs_state`. Then every app in C++, Rust and OCaml would need another revision for an option that it may not use |
| Home and All apps take the keys from the same function, `kit.pageForward` | `L` and `M` have one definition. How Home moves its selected tile stays its own |
| The app switcher stays as it is | It has no pages. `Z` and `C` go round there, also while held |

## Focus in forms

**Built.** `kit.Form` declares its fields once, each a label and a
control, and keeps track of focus. With Volume and Brightness sliders, F/X
moves focus and Z/C adjusts only the focused slider. Focus stops at the
first and last field, and Tab goes round. The highlight and key hints
follow the same focus. If X and C arrive before the next redraw, C adjusts
Brightness immediately after X moves focus there. Two instances of a form
keep their own values and focus. Tested headless with the Preferences and
Contact examples.

The screen passes events to the form and handles any keys the form leaves
unused. The focused control gets every event first, releases too. In text
fields, plain letters still type and the arrows move focus. While a word
is spelled in Pinyin every key is the word's, so Esc drops the word and
only the next Esc is the screen's. Focus that moves drops a word half
spelled. Only the focused field shows its cursor and candidates. A field
the screen rejects gets focus and a frame in the highlight colour, and
the screen says why below the form. Custom screens, such as Inventory,
manage focus and route events themselves.

## Reporting changes

**Built.** Controls report changes by returning typed events. A
form updates the value and returns the identity of the field that changed.
For example, a change to Brightness returns `.{ .changed = .brightness }`.
The screen reads the new value and decides what to apply or save. Moving
focus or pressing C at the maximum produces no value change. The screen
still returns a `kit.Action` to its parent. Tested headless.

## Confirmation outcomes

**Built.** `kit.Confirmation` handles selection, activation and
cancellation. It returns `.pending` while the question is open,
`.cancelled` when the user cancels and `.confirmed` when the user
confirms. Each answer keeps its meaning if the buttons change places.
While open it takes every key, so nothing reaches the screen behind it. A
key held from before it opened, such as the Enter that opened it, gives
nothing until it is pressed again. Tested headless.

Each caller must name the initially selected answer. In Zig, the required
`default_choice` field takes `.cancel` or `.confirm`. Omitting it is a
compile error. The choice stays with the answer when the labels or their
order change. Esc gives the cancel answer, unless the caller names the
other one in `escape`; a held Esc from before the question still gives
nothing. The hints are `z/c move`, `ent choose` and Esc with the answer
it gives, such as `esc keep`.

For example, Counter keeps the question open while the user moves between
Keep and Reset. Counter sets `.default_choice = .cancel`, so Keep starts
selected. Keep or Esc closes the question without changing the count or
leaving Counter. Reset closes it and Counter sets the count to zero. The
screen owns that action. Existing apps keep their current initial selection
and key behaviour unless changed in a separate design decision. OS setup
uses it with Apply selected first. Files, Infrared, Tailscale, NFC, Store
and Recorder use it too, each with its earlier starting answer.

## Navigation within an app

**Built.** Screens and apps return the same `kit.Action`.
`.back` leaves one screen. A parent handles it by returning to the
previous screen. At the root it exits the app. An explicit `.quit` exits the
whole app from any screen. A dialog can take Esc to close itself and return
`.none`, keeping the screen open. Settings goes back with Esc, and Tools in
the examples returns to its menu. Tested headless.

The app decides which work continues when a screen closes. For example,
Stopwatch can pause on Back while an app keeps recording a GPS track.
The app schedules any work that must continue and releases its resources.
The existing rules for [switching apps](app-switcher.md) still apply.

**Built for a fixed menu.** A screen can run on its own or open from
a menu without changing the screen module. `kit.MenuApp` is a standard menu
built on `kit.Navigation`, and an app with a home of its own uses
`kit.Navigation` directly. Apps can still handle navigation themselves.
Tools in the examples is one declaration. Tested headless.

A menu opens one of a fixed set of screens. Back returns to the same menu
selection. Each entry keeps its own state, even when two entries use the
same screen type. Only the open screen gets keys, frames and time, so the
menu asks for no ticks. A key held across the change of screen gives the
new one nothing until it is pressed again.

Use the existing event loop, renderer and C callbacks. Keep deeper
history and background work in the app. If a helper would require
replacing those foundations, keep explicit routing for that case.

## Layout and control refinements

**Decided.** Keep the current spacing and theme conventions.
Use the same available area for list drawing, scrolling and page movement.
Reserve room for fixed controls, hints and page dots before filling the rest.
Fit text by display cells and keep clipped content inside its bounds.
Open menus towards the available space and scroll long menus.

**Built in Zig: rows that fit.** A screen asks how many rows fit with
`kit.ui.rowsThatFit(kit.ui.roomLeft(&.{kit.ui.field_height}), row_height)`:
the room the content box leaves under a field, a screen gap away, in whole
rows. The list's `ListState.rows` takes the answer in one place, so
drawing, scrolling and paging agree before the screen is drawn. A part that
takes the rest of the room grows, and a fixed part below it, such as
Calculator's prompt, stays one gap above the hint bar. Parts one under the
other that need more height than their box are reported in a development
build. Calculator keeps its prompt in place with none to five lines of
history, and Search fits three results of 34 pixels under its query.
Tested headless.

**Built in Zig: dense content.** A scroll bar's thumb keeps at least 6
pixels and reaches both ends of its track, so 4 rows of 1,000 still show
where they are. A chart narrows the gap between bars until each keeps a
pixel; with more samples than columns, each column shows the lowest and
highest of its samples, a column of missing samples stays empty, and the
threshold is checked against every sample. A gap of 2 pixels fits 30 bars
without narrowing. The labels of guide lines have a column of their own, so
no bar covers one. A table keeps at least six
cells for its first column, ends a long name in `...`, and leaves out the
last columns that don't fit its width, so columns go in order of
importance. Tested headless with 1, 35, 36 and 128 samples, and tables of
312, 160, 100 and 40 pixels.

Add a disabled foreground role. For older themes, fall back to the readable
text colour for the current surface. Keep the disabled cue and reason.
Show focus and selection separately when both matter. Use the same
control state for drawing, keys, hints and feedback.

Keep storage bounded. Report the affected component and limit during
development and in headless checks. If a question cannot be drawn, cancel
it safely. A hidden question cannot accept a key.

**Built in Zig: states that read.** The disabled role replaces the
wallpaper colour for disabled text, icons and lines. A read-only field
shows its text without a cursor, its corners in the disabled colour. A
question can show an answer that can't be given: it keeps its place in the
disabled colour, framed rather than filled when selected, and Enter on it
keeps the question open with no `ent` hint. The C interface and the other
languages have the role too. Tested headless in both
themes, and it reads clearly on the device's display.

**Built in Zig: shared behaviour.** What several apps did each in their
own way is in the kit, with a test for each part. `kit.fit` cuts text to
a number of cells, keeping its start or its end and a suffix, for titles
and the names in Files, Editor, SSH, Store, Tailscale and the lock screen;
those that cut bytes could split a Chinese character before. A list's
state moves by a page, stops at the ends, starts again at the top when a
query changes and stays in view when the list gets shorter: Store's lists
and searches and Calculator's tools use it.

**Built in Zig: limits that say so.** Each fixed buffer of the kit, from
the elements of a frame to the keys followed at once, writes one line in
the log of a development build when it is full: which limit, its size, what
to do and on which screen. The frame draws what fits. A dialog always keeps
a layer of its own. A hint bar without room for every hint keeps the last,
usually Esc, leaves room for the page dots and says so. Tested headless just
below, at and above each limit.

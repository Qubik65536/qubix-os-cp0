# Qubix OS UI kit review

**21 December 2026 · Independent design review · Source revision `bf398e5`**

This report covers the UI kit, the public programming interface, the native and
browser catalogues, the four app templates, and examples of kit use in bundled
apps. It is intended for the developer reviewing the next design iteration.
The assessment describes the reviewed revision. The [design](docs/design.md#app-templates)
and [plan](docs/plan.md#design-review) record the intended behavior.
The design round is complete. Implementation is pending.

**For the developer taking over.** Start with the
[implementation sequence and acceptance checks](#implementation-sequence-and-acceptance-checks).
The findings A1–F2 give evidence, decisions and checks for each group.
Reproduce each issue against the current tree before changing it. Line
references describe the reviewed revision and can move. The working
examples use that revision's API. The sketches illustrate the target
contracts and require implementation before they can run.

## Assessment

The goal is **partly met**. The kit gives apps a recognizable Qubix appearance
and covers most of the visual elements needed on the device. A developer who
already understands the runtime can assemble a screen quite economically. The
main difficulty for a new developer is predicting what a declaration does, who
owns an interaction, and which parts of a working demo they need to bring into
their own app.

| Goal | Assessment | Main reason |
| --- | --- | --- |
| Match Qubix visually | Largely met | Shared bars, spacing, type, roles, selection styles and layout work across substantially different apps. |
| Match the keyboard interaction model | Partly met | Input composition, key repeats, modal behavior and navigation depend on decisions made separately in each app. |
| Provide a comprehensive library | Strong visual coverage, uneven behavioral coverage | Lists, tabs and text fields have reusable state. Several other controls require application-specific interaction code. Some catalogue entries are recipes or simulations. |
| Make screens easy to learn and compose | Partly met | A single mutable object exposes building, screen configuration, focus, memory and rendering. A screen has no explicit return value. |
| Provide a useful catalogue | Strong for discovery, less complete for adoption | The examples are easy to browse. Their dependencies, exact public APIs and differences between native and browser implementations can be difficult to establish. |
| Support four languages coherently | Strong visual agreement, differing developer experience | Equivalent screens can produce the same pixels. The startup, ownership, failure and compatibility contracts vary. |

**Agreed direction, unbuilt.** A screen's `view` takes a `kit.Builder` and
returns a `kit.Screen`. Screens and apps share `kit.Action` for handler
results. The app manages work that continues after leaving a screen.
Interactive controls supply standard bindings, repeat behavior and hints.
A form helper tracks focus and routes events by default. Custom screens
can manage focus directly. Apps can remap a key or change just its hint.
When a form value changes, a typed event identifies the field. The screen
decides when to apply or save the new value. A confirmation helper reports
the user's answer by name. Each caller explicitly chooses the initial
answer and decides what to do with the result. In all four languages,
`./qubix new` will create a small working app with a test by default.
Its entry point selects the root. A separate screen module defines state,
input handling and `view`. Zig keeps `kit.run`. The C++, Rust and OCaml
bindings will ship with the selected kit and handle registration and
callbacks. Counter is the default example. The full catalogue will be
available with `--catalogue`.

The most immediate correctness work concerns key ownership. A single held key
can cross a screen boundary, and dropping a release can suppress the next
intentional press. These issues can be addressed independently of a larger API
revision.

**Assessment of the revised design.** On the same criteria, the new design
is likely to meet the goals for screen composition, keyboard behavior and
first use if the examples stay short in all four languages. The largest
gain is visible in the first edit. A developer changes the body returned
by `Counter.view`, adjusts the handler and tests it without touching startup,
layout or the catalogue. The catalogue and component coverage remain
partly met until the shared controls and entry-by-entry checks are complete.
Visual consistency is already a strength. Legibility and learning time
still require [direct evaluation](#three-tasks-to-measure-learnability).

The main implementation risks are frame storage, event ownership during
transitions and keeping four bindings in agreement. Use the [acceptance
checks](#implementation-sequence-and-acceptance-checks) to judge results
before extending a new abstraction to more screens.

### Reading guide

- [How a screen works today](#how-a-screen-works-today)
- [Developer experience and API design](#developer-experience-and-api-design)
  - [What a screen returns](#a1-give-the-screen-an-explicit-result)
  - [Starting a new app](#a4-provide-one-complete-route-from-a-new-project-to-an-app)
  - [Two-file Counter starter and test](#the-first-two-files)
  - [Back, Quit, background work and the cost of Navigation and MenuApp](#a5-share-navigation-between-custom-and-standard-menus)
- [Keyboard, focus and control behavior](#keyboard-focus-and-control-behavior)
  - [Generate hints from active bindings](#generate-hints-from-active-bindings)
  - [Focus and text input in forms](#b2-use-one-focus-and-text-input-contract)
  - [Default keys and application effects](#b3-give-interaction-state-the-same-reuse-model-as-rendering)
  - [Typed change events](#reporting-changes-to-the-screen)
  - [Confirmation outcomes and required initial choice](#b4-make-modal-behavior-an-explicit-policy)
- [Layout, visual design and limits](#layout-visual-design-and-limits)
- [Component coverage](#component-coverage)
- [Catalogue and demo programs](#catalogue-and-demo-programs)
- [Language bindings and compatibility](#language-bindings-and-compatibility)
  - [Registering an app in each language](#f1-give-each-language-an-idiomatic-way-to-run-the-same-app)
  - [Sharing and upgrading bindings](#f2-define-the-compatibility-boundary-for-c-and-copied-wrappers)
- [Worked examples for app authors](#worked-examples-for-app-authors)
  - [Runnable volume screen and test](#1-a-complete-screen-using-the-current-zig-api)
  - [The same screen returning `kit.Screen`](#2-the-same-screen-with-an-explicit-result)
  - [Volume and Brightness in one form](#two-sliders-in-one-form)
  - [Search, focus and automatic row counts](#3-search-with-a-count-and-a-list-that-fits)
  - [Confirmation and key ownership](#4-a-confirmation-with-one-owner)
- [Applications, screens and reusable components](#applications-screens-and-reusable-components)
  - [Run Counter directly](#5-running-counter-as-the-whole-application)
  - [Embed Counter in Tools](#6-embedding-counter-in-tools)
  - [Reuse two counters in Inventory](#7-reusing-two-counters-on-one-screen)
  - [Forward time to Stopwatch](#8-forwarding-time-to-the-active-screen)
  - [Trace one interaction across the modules](#9-following-one-interaction-through-the-modules)
- [Runnable Zig Counter and Tools examples](#runnable-counter-and-tools-examples)
- [Rust and OCaml examples](#rust-and-ocaml-examples)
  - [Run Counter and Tools in Rust](#rust-with-the-current-binding)
  - [Run Counter and Tools in OCaml](#ocaml-with-the-current-binding)
  - [Compare behavior across languages](#comparing-behavior-across-languages)
- [Proposed Rust and OCaml interfaces](#proposed-rust-and-ocaml-interfaces)
  - [Rust proposal](#rust-proposal)
  - [OCaml proposal](#ocaml-proposal)
- [Implementation sequence and acceptance checks](#implementation-sequence-and-acceptance-checks)
- [Evidence and limits of this review](#evidence-and-limits-of-this-review)

## How a screen works today

The most useful starting points are the [runtime](kit/app.zig#L170), the
[frame entry point](kit/ui/ui.zig#L439), the [Search example](kit/ui/example.zig#L29)
and the [catalogue's search handler](templates/zig/src/catalogue.zig#L189).

1. The application owns the state that survives between frames. A key, a timer
   or another runtime event may change that state. Several pending events can
   be processed before the next frame is drawn.
2. When a frame is due, the runtime clears the canvas, creates a temporary
   `Ui` and calls `view` with a read-only app reference and a mutable
   `ui: *kit.Ui`. The reviewed revision also drew dots. The
   [current design](docs/design.md#the-idea) uses a plain background.
3. The view creates elements and connects them. The first `ui.add` creates a
   standard root column if needed. Title, hints, page dots and overlays are
   recorded separately. The function returns `void`.
4. After the view returns, the kit calculates available space, resolves inherited
   styles, places elements and paints them. Text fields are drawn after the
   other elements in their tree. Bars and then overlays follow. The frame's
   elements and scratch data are reused for the next frame.

This is a short lifecycle. The difficulty is that several operations that look
similar in a view have different effects.

| Call or operation | What it means today | Consequence for a developer |
| --- | --- | --- |
| `ui.text`, `ui.list`, `ui.button` | Create unattached elements | Creating a control alone does not display it or handle its keys. |
| `child`, `children` | Attach children, mutate and return the parent | A chained call continues styling the parent. An element can have only one parent. |
| `ui.add` | Append to the implicit root column | A helper can add content outside the part its caller is building. |
| `ui.title`, `ui.pages`, `ui.hint` | Replace the title or page indicator, or append a hint | Some calls overwrite earlier values. Others accumulate. Bars affect the available body height. |
| `ui.input` | Create a field element and set the frame's focus pointer immediately | Even an unattached field can reserve footer space or change composition hints. The last field constructed wins. The app still decides where keys go. |
| `ui.dialog`, `ui.sheet`, `ui.popover`, `ui.notification` | Register overlays | Their placement and paint order are separate from the body. A dialog alone does not capture input. |
| `ui.useTheme` | Change the theme and redraw the background immediately | Selection styles may have been chosen under the previous theme. Settings calls it first. |
| `ui.paint` | Schedule drawing after layout | The rectangle is available in the callback. Its natural size is zero. Direct canvas access during the view acts earlier. |
| `ui.print`, `ui.textf`, `ui.keepBytes`, `ui.keep` | Format text, create formatted text elements or copy data into frame storage | Authors need to know the return type and how long the underlying data remains valid. |

### A concrete learning task

Consider adding a one-line result count under the query in catalogue Search.
With both bars, the standard body measures 312 × 130 logical pixels at (4, 22).
A 23-pixel field, a 3-pixel gap and four 26-pixel rows consume all 130 pixels.
A 13-pixel count and one more gap bring the total to 146 pixels.

The author has to discover that the row count is stored in `ListState`, change it
to three or select another density, keep selection and scrolling consistent,
and decide what happens to the count when the result set is empty. The screen
definition does not show this dependency. The same issue occurs when adding a
validation message below a form.

**Proposed outcome.** The author adds a count to the body. The standard list
uses the remaining height, keeps the selected item visible and reports that
three complete rows fit. A developer can still request a fixed row count when
it is part of the design. The inspector explains the resulting sizes.

## Developer experience and API design

### A1. Give the screen an explicit result

The [worked examples](#worked-examples-for-app-authors) show the same volume
control under the current and agreed contracts, followed by a Search screen.
The [module examples](#applications-screens-and-reusable-components) follow
a view from its application entry point down to an individual component.

[Ui](kit/ui/ui.zig#L98) exposes 29 public functions and 32 public aliases for
component and styling functions. The same type exposes the canvas, theme, device
status, counters, tree indices, focus and overlay storage. The number of names
matters less than their different scopes. A helper given this object to format
a label has enough access to change the title, clear the screen or end the frame.

**Agreed contract, unbuilt.** In Zig, a screen uses
`pub fn view(self: *const Counter, b: kit.Builder) kit.Screen`. The builder
constructs elements for this frame. The return value identifies the title,
body, key hints and optional layers. The runtime handles layout and painting.
The app owns state across frames.

In [Counter](#4-a-confirmation-with-one-owner), `self.parts.view(b)` returns
one row. Assigning it to `.body` places it on the screen. When Tools returns
`self.counter.view(b)`, the title, body, hints and dialog travel together.
[Active bindings supply the hints](#generate-hints-from-active-bindings).
Use `.focus = .field(&state)` for a focused text field. A standard form
derives that field from its own focus state. A confirmation uses
`.modal = b.dialog(question)` while open. It temporarily owns input.

| Responsibility | Proposed owner | Search example |
| --- | --- | --- |
| Persistent state | App or a reusable state object | Query, selected result, scroll position, active field and any open question |
| Input | App handler delegating to the active control | Typing edits the query. Navigation moves the selection. Confirm emits the selected item's identity. |
| Frame context | Read-only environment available through the builder | Effective theme, device status and logical dimensions |
| Composition | Builder and helpers returning an `Element` | A query field, result count and a list or empty state in a column |
| Screen structure | `Screen` returned by `view` | Title with input language, body, available actions, page indicator if needed, optional confirmation |
| Layout and drawing | Runtime with private frame storage | Measure bars and body, place elements, paint, then present |
| Custom graphics | A drawing callback with a bounded canvas, final rectangle and theme | A graph or preview can occupy a slot alongside standard components. |

A screen should use the standard Qubix body layout by default. An explicit
edge-to-edge mode serves custom screens. Apply the default once, so
returning a column does not double the standard padding. Resolve a theme
preview before constructing the tree. Keep status overrides local to
the screen that declares them.

A helper that describes part of Search returns an element. A helper that
describes a whole destination returns a screen. A reusable part can request
an action or a layer through an explicit result that its parent handles. It
should be possible to discover the title, body, available actions and layers
by reading the top-level view.

This approach can preserve the fixed buffers. The result can contain small handles
into the frame. The main cost is adapting existing views, language wrappers
and examples. A transitional adapter can collect legacy `ui.add` and bar calls
into the same internal screen representation. Keep one renderer during this
transition. C callers could submit a completed screen through the bridge.

**Check.** Extract the Search results into a helper, reuse it twice with
different data, and move it to a second screen. Neither use should change
the surrounding title, hints, focus or theme. An unattached input must have
no effect on the completed screen.

### A2. Make composition predictable from the type and method name

The [element interface](kit/ui/element.zig#L174) offers about thirty operations
on every element. For example, centering affects the children of a box.
Centering a text element does not align its own text. A box and a column both
start as an empty element with column layout. Attaching an element twice silently
leaves it at its first parent.

| Observed difficulty | Proposed change | Acceptance check |
| --- | --- | --- |
| `add`, `child` and `children` accept different combinations of individual, optional, tuple and slice values. | Use one set of accepted child forms for all containers, with errors that identify the rejected type and accepted forms. | A conditional child and a runtime list of children work at the root and in a nested row. |
| A caller can attach children to text or apply text overflow rules to a container. Some combinations are intentional, such as a badge over a tile. | Separate container placement, text alignment and decoration in the public interface. Provide an explicit way to overlay a decoration. Keep common modifiers shared. | Completion for a label makes text alignment obvious. A badge can still be placed over a tile. |
| `border` resets a previously chosen width. Top and bottom border calls replace each other. Combined wrapping and ellipsis can measure and paint differently. | Make independent styling properties compose. Represent text overflow as one choice. Explain precedence for shorthand padding and individual edges. | Reversing the order of independent modifiers preserves output. Measurement and painting use the same overflow policy. |
| Anonymous option types and overlapping flags allow ambiguous states such as `compact` plus `dense`, or `checked` plus `mixed`. | Publish named options with documented defaults. Use a single density and a three-state check value. Use a named pair type for description rows instead of parallel arrays that must have equal lengths. | An author can find options through completion and cannot accidentally request two densities or supply mismatched row arrays. |
| Core names are divided between `kit`, `kit.ui` and `kit.widgets`. Some types have aliases. A user encounters both `kit.ListState` and `kit.ui.ListState`. | Document one preferred import path per concept and one path to low-level drawing. Retain compatibility aliases during migration. | Searching a public name leads to its definition, usage, options and corresponding names in all bindings. |

**Public conventions.** Teach `kit` for types and state, the builder for
elements and `kit.widgets` for direct drawing. Accept an element, optional
element, tuple, array or slice in every child position. Ignore absent
children and preserve source order. A screen has one body element. Use a
column or row for siblings. Use explicit alignment for text and separate
alignment for children. Repeated writes to the same style property use
the last value. Expand padding shorthand to its edges at the point of the
call. Keep border width independent of color. Text has one overflow mode.

### A3. Make lifetimes and copying visible

[Frame storage](kit/ui/ui.zig#L85) is shared by one active frame. A Zig text
element borrows a byte slice until painting ends. Local formatting buffers can
expire before that point. A copy of a structure containing pointers still
refers to the original data. The [C bridge](kit/c_app.zig#L511) copies strings.
There are 41 explicit `ui.keepBytes` calls across 15 tracked Zig apps, including
[Files](apps/files/src/files.zig#L502) and [Settings](apps/settings/src/screen.zig#L342).
This is a routine responsibility for app authors.

**Decision.** Copy ordinary temporary text into the frame. Use `b.format`
for text such as a title, `b.textf` for an element and `b.borrowText` for
explicit borrowing through the end of painting. Reuse a frame-owned string
without a second copy. Consume child slices during the call. Copy list
descriptors and drawing parameters by value. References inside them and
borrowed bitmaps must stay valid through painting. Measure peak use on
Search, Tools and the catalogue against the shared 8 KiB budget. Prefer
formatting only visible rows before increasing a limit.

Document that reusable parts are functions creating fresh elements at each
position. Keep persistent state outside the frame. In development builds use
handles with a frame identifier and report stale handles, nested frames,
cycles, duplicate attachment and missing anchors at the offending call.
Keep tree indices and mutable layout internals out of the ordinary app API.

**Check.** Build several rows using one reused local buffer, return from the
helper, and verify distinct labels after painting. Reuse an element in a second
parent and then in a later frame. Both mistakes should produce a useful
diagnostic. Reusing the helper should succeed.

### A4. Provide one complete route from a new project to an app

The [starter command](README.md#your-own-app) currently provides a working catalogue.
The tracked template source trees contain 78 files for Zig, 82 for C++, 79 for
Rust and 81 for OCaml. A developer copying [Slider](templates/zig/src/demos/slider.zig)
also encounters [Control](templates/zig/src/control.zig), [Demo](templates/zig/src/demo.zig),
the demo index, guide metadata and a demo-specific `stay` or `leave` result.
The [introductory views](docs/how-it-works.md#how-an-app-works) compile, but
the displayed “open” hint is not accompanied there by the handler that opens an item.

**[Agreed starter behavior](docs/design.md#app-templates), unbuilt.** Give
Zig, C++, Rust and OCaml developers a small working app and a test by
default. Keep the full catalogue available on request. Existing projects
are unaffected by the generator change. Use a small Counter in each new
app, regardless of project name. Start at 7, adjust by one with Z/C or
Left/Right, clamp at 0 and 65,535, and leave with Esc. The first test
presses C and checks for 8. Add reset and the confirmation later in the
guide. The [full Counter](#4-a-confirmation-with-one-owner) illustrates
that later stage.

| Command | Reviewed version | Agreed behavior |
| --- | --- | --- |
| `./qubix new zig counter` | Creates the full catalogue | Creates a small app with a test |
| `./qubix new zig examples --catalogue` | Flag unsupported | Creates the full 72-demo catalogue |

**Agreed source layout, unbuilt.** Separate startup from the screen in
each small starter. For an example app that opens Counter, the entry point
selects Counter as the root and connects it to the runtime. To change the
title, find the screen's `view`. To change what a key does, edit the input
handler and its test. Neither change requires editing startup code.

The filenames below illustrate the split using each language's conventions.
The screen and its test can share a file where the language supports it.

| Language | Select the root | Define Counter and its view | Test the screen |
| --- | --- | --- | --- |
| Zig | `src/main.zig` | `src/counter.zig` | A `test` block in `counter.zig` |
| C++ | `src/main.cpp` | `src/counter.hpp` and `src/counter.cpp` | `test/counter.cpp` |
| Rust | `src/lib.rs` | `src/counter.rs` | A `#[cfg(test)]` module in `counter.rs` |
| OCaml | `src/app.ml` | `src/counter.ml` | `test/test_counter.ml` |

When the app grows into [Tools](#6-embedding-counter-in-tools), startup
selects Tools as the root. Tools owns a Counter instance and calls its
input handler and view while that screen is active. Counter keeps the
same code and test. The [worked Zig example](#5-running-counter-as-the-whole-application)
uses a `screens/` directory to group several screens. A single screen
can live directly under `src/`. The [language binding](#f1-give-each-language-an-idiomatic-way-to-run-the-same-app)
will supply the startup callbacks.

**Migration.** The [argument parser](scripts/qubix/bin/main.ml) currently
accepts a language and a project name. The [generator](scripts/qubix/lib/commands.ml#L56)
copies the language's template tree. After the change, scripts that expect
the demo index could create a project successfully and fail later when
reading the missing file. Update those scripts and the setup guides with
the flag when the new command ships. Share build settings and bindings
between both modes where possible. Give the small app a test that exercises
its own behavior independently of the catalogue's key sequence.

**First lesson.** Create the app with `./qubix new zig counter`, then
show `./qubix test counter` and `./qubix run counter`. Point to the code
that sets the title, fills the body and handles Esc. Change one visible
result and its test together.
Then add a selectable list, Search, a reusable row, an empty state and a
confirmation in stages. Give each stage a runnable entry point and expected
key sequence. Show how leaving a demo maps to returning to a screen or
quitting an app. Separate demo variant selection from the example a developer copies.

The [runtime](kit/app.zig#L170) discovers callbacks by name and prefers `view`
when both `view` and `render` exist. Several apps also define a thin `render`
wrapper for snapshots. Document one normal entry point, provide a shared
snapshot entry point, and validate optional hook signatures and the timer pair
at build time. Explain startup, focus loss, resume, hidden ticks and raw
rendering in a separate lifecycle reference.

**Check.** Generate and test both modes in fresh directories for each of
the four languages. The default project builds without demo files. The
catalogue project retains all 72 entries and passes the existing cross-language
comparison. Test the screen directly without running the event loop.
Use it unchanged as the root and as a child of Tools. Verify that only
the root starts the app. A developer can run, modify and test the first
screen without learning catalogue registration or the C calling convention.
An incomplete timer pair produces a diagnostic naming the missing hook.

#### The first two files

**Zig starter sketch, unbuilt.** These are the two files an author edits
in a new project. The generator also supplies the manifest, build files
and icon. For a runnable version of the larger example with the reviewed
API, see [Counter and Tools](#runnable-counter-and-tools-examples).

**`src/counter.zig`** defines one screen and its test.

```zig
//! Count items and show the available keys.
const std = @import("std");
const kit = @import("kit");

pub const Counter = struct {
    value: u16 = 7,

    const keys = kit.Bindings(enum { less, more, back }).init(.{
        .less = .repeatable(.left, "less"),
        .more = .repeatable(.right, "more"),
        .back = .press(.esc, "back"),
    });

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        switch (keys.match(event) orelse return .none) {
            .less => self.value -|= 1,
            .more => self.value +|= 1,
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
        return .{
            .title = "counter",
            .body = b.textf("Count {d}", .{self.value}),
            .hints = keys.hints(),
        };
    }
};

test "C increases the count by one" {
    var counter: Counter = .{};
    _ = counter.handleKey(.{ .key = .{ .character = 'c' }, .down = true });
    try std.testing.expectEqual(@as(u16, 8), counter.value);
}
```

**`src/main.zig`** keeps one instance alive for the run.

```zig
//! Open the counter as the root screen.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("counter.zig").Counter;

test {
    _ = @import("counter.zig");
}

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

The test import makes the screen's test discoverable when Zig tests the
root module. The binding for Right includes C on a navigation screen.
On a fresh press, `handleKey` changes 7 to 8. The next call to `view`
returns a body that reads `Count 8`. To change the label to `Parts`, edit
one string in `view`. To change the initial count, edit `value` and adjust
the test. To open a menu instead, change the root in `main` and give the
menu a Counter instance.

### A5. Share navigation between custom and standard menus

**Agreed design, unbuilt.** Screens and applications share one `kit.Action`
type. Add `.back` alongside `.none`, `.quit`, `.open` and `.end`. A screen
can move between standalone and embedded use without changing its handler
signature. The parent decides where Back leads. The runtime handles Back
that reaches the root by exiting the application.

| Event in Counter | Handler result | Effect |
| --- | --- | --- |
| Esc while the reset question is open | `.none` after closing the dialog | Counter stays visible. The count is unchanged. |
| Esc while embedded in Tools | `.back` | Tools returns to its menu and consumes the action. |
| Esc while running alone | `.back` | The runtime exits Counter. |
| An explicit command to quit the app | `.quit` | Every parent forwards the action. Tools exits even when Counter is open. |

**Background work is explicit.** The app owns the lifetime of any work that
continues after a screen closes. For example, Stopwatch can pause on Back
while a GPS recorder owned by the app keeps collecting samples. If both
need timed updates, the app requests the next due update and passes elapsed
time to the appropriate owners. Returning to a menu does not implicitly
start, pause or cancel a job. The existing [OS focus behavior](kit/app.zig#L39)
continues to apply independently.

**Migration.** Adding a case changes what an exhaustive Zig switch must
handle. Update the [runtime action handler](kit/app.zig#L150), the
[Files test](apps/files/src/files.zig#L1158) and other exhaustive callers.
Document how to replace a child's use of `.quit` for local navigation with
`.back`. Keep genuine quit commands intact. A parent that handles Back
should forward all other actions unchanged, including the payloads of
`.open` and `.end`.

**Decision for the first version.** The [Tools example](#6-embedding-counter-in-tools)
repeats the route selection in the key, view and timer methods. Adding
Stopwatch to that app requires knowing which methods to update. Provide
one fixed set of destinations through `Navigation` and a standard
`MenuApp` built on it. Allow a custom home screen and keep manual routing
available. Exclude arbitrary navigation stacks and automatic background tasks.

**API sketch, unbuilt.** With the imports from example 6, the following
declaration would replace its hand-written `App` type. Its `main` could
continue to create an `App` and pass its address to `kit.run`.

```zig
pub const App = kit.MenuApp("tools", .{
    .counter = kit.page("Counter", Counter),
    .inventory = kit.page("Inventory", Inventory),
    .stopwatch = kit.page("Stopwatch", Stopwatch),
});
```

| Part | What already exists | Work for a first version |
| --- | --- | --- |
| Navigation | The [catalogue](templates/zig/src/catalogue.zig#L226) forwards input, drawing and optional timer callbacks to one demo. | Keep an active destination and one state instance per entry in each app. A custom home screen can open an entry by its identifier. |
| MenuApp | [ListState](kit/ui/keys.zig#L46) handles selection, scrolling, confirmation and cancellation. [List](kit/ui/components.zig#L133) renders it. | Derive labels and destinations from the same declaration. Keep the selection when returning. Apply the press policy in B1. |
| Screen reuse | The [Zig demo adapter](templates/zig/src/demo.zig#L95) discovers optional timers. The [Rust trait](templates/rust/src/demo.rs#L101) and [OCaml record](templates/ocaml/src/demo.ml#L54) serve similar purposes. | Give each entry its own state. The catalogue's static instance would couple callers of the same registration. Validate optional timer pairs and identify the offending entry in errors. |
| Back and Quit | The [Rust and OCaml examples](#rust-and-ocaml-examples) handle Back before converting the root result to a boolean. | Expose the same action type to screens and roots within each binding. Translate at the runtime boundary. |

**Cost assessment.** One menu and a fixed set of destinations are a moderate
addition in Zig. A single active entry covers the walkthrough. No general
history stack, new renderer or C callback is needed for those cases. It is
possible to test navigation with today's `view(self, ui) void` during the
transition to `kit.Screen`. Each additional language still needs its own
adapter, examples and tests.

The main costs are handling held keys across transitions and keeping the
right state alive. Retaining all entries costs roughly the sum of their
state sizes. Compare memory use with the hand-written Tools app before
applying that policy to large editors or device resources.

**Scope check.** The fixed menu needs no built-in history of screens created
at runtime, such as an open-ended path through folders. Apps can implement
their own history. Use explicit routing for any case that would require a
new event loop, renderer, C callback or migration of every existing app.

**Acceptance checks for a future implementation**

1. Run Counter alone. Register it twice in Tools. Increase the first from
   7 to 8 and reopen both. The second still shows 7.
2. Hold Enter to open Counter. Its reset question stays closed until a fresh
   Enter. Esc cancels the question, a second Esc returns to the selected
   menu row, and a third exits.
3. Add Stopwatch through one declaration. Start it, advance 350 ms, return
   to the menu and advance another 500 ms. The menu requests no ticks.
   Reopening Stopwatch shows 350 ms and offers Start.
4. Return `.quit` from an embedded screen. Check that the app exits without
   returning to the menu. Repeat with `.back` and check that the menu returns.
5. Run an app-owned recording task while using Stopwatch. Leave Stopwatch
   and advance the manual clock. Recording continues on the app's schedule
   while the displayed stopwatch time stays fixed.

The [three-language comparison](#comparing-behavior-across-languages)
verified the manually routed examples. These checks for the proposed
containers remain outstanding.

## Keyboard, focus and control behavior

### Generate hints from active bindings

**Agreed design, unbuilt.** A binding supplies the key, the action and its
label. The handler uses the binding to recognize the key. The screen uses
the same binding to generate its hint. In the [Counter sketch](#4-a-confirmation-with-one-owner),
`.reset = .press(.enter, "reset")` supplies both. The view's
`.hints = keys.hints()` asks for the generated hints without restating any
keys. The exact method names are provisional.

An app may override how hints appear, for example by shortening a label or
grouping two directions. The override only affects presentation. For a
grouped hint, derive the key badges from the referenced actions so a later
key change still appears in the bar.

| Case | Expected hint behavior | Input check |
| --- | --- | --- |
| Rebind Counter's Reset from Enter to Space | The badge changes to Space without editing the view. | Space opens the question. Enter no longer opens it. |
| Start [Stopwatch](#8-forwarding-time-to-the-active-screen) | Enter changes from Start to Pause. | The next fresh Enter pauses the timer. |
| Open Counter's reset question | The question shows its choices and cancellation keys. Reset is hidden. | Esc closes the question and restores Counter's hints. |
| Group Inventory's Up and Down bindings | The app can display one compact `f/x select` hint. | Both directions still work. |

The [current kit](kit/ui/ui.zig#L298) accepts manually supplied hints.
The [existing fitting logic](kit/ui/ui.zig#L351) already substitutes hints
while a text field is composing a word. Preserve that behavior. A screen
should derive hints from the same state that handles the next key, even
when several input events arrive before a redraw.

### B1. Define who owns each press, repeat and release

The low-level [navigation helper](kit/ui/keys.zig#L28) intentionally maps
letters and arrows regardless of modifiers or key phase. Apps must apply their
own policy first. The [template](templates/zig/src/ui.zig#L9) also implements
direction mapping. Each caller has to distinguish typing, shortcuts,
navigation, a fresh press and a repeat.

These cases were observed with headless input. The last column describes the
proposed behavior and can serve as a regression test.

| Reproduction | Observed result | Proposed result |
| --- | --- | --- |
| Press Ctrl+C in Slider. | The value changes as if C had been pressed. | Only an explicitly bound shortcut responds. The value stays fixed. |
| Hold Enter long enough to repeat on Checkbox. | A second toggle can undo the first. | One toggle per physical press. |
| Open Button from its list with Enter and continue holding it. | The repeat can invoke Save in the new demo. | Opening the demo consumes the press through its release. |
| Select a different network in the Tailscale simulation, then send Enter followed by a repeat. | The first event opens the question. The repeat accepts Switch. | A fresh confirmation is required. The simulated network stays unchanged while Enter is held. |
| In Hold Key, press Enter, open help, release Enter and close help. | Help can intercept the release and leave the demo tracking a held key. | The original owner receives a release or cancellation. Its timer stops. |

**Decision.** Retain raw events for applications that need them. Provide a
standard dispatcher that distinguishes initial presses, repeats, releases and
cancellation. Route system-reserved keys first. Within the app, route to the
top active layer, then its focused control, then that scope's shortcuts and
navigation. A modal layer consumes unhandled keys that would otherwise reach
the obscured screen. Deliver releases to the original owner. If it has
closed, cancel its gesture and consume repeats and the release until the
next press. Apply this rule to help, variant changes and navigation.

Allow movement, adjustment and text editing to repeat by policy. Require a fresh
press for opening, accepting, dismissing, toggling and starting work. Track
ownership across changes of screen and help. Cancel outstanding gestures on
loss of application focus. Match modifiers explicitly while preserving the
device's named arrows produced by Fn+F/X/Z/C.

Use the current application state to route events. The runtime can process
multiple events between frames, so a routing table derived only from the last
painted tree can target an obsolete screen.

Sources include [Tailscale](apps/tailscale/src/screen.zig#L435),
[catalogue help](templates/zig/src/catalogue.zig#L216),
[Hold Key](templates/zig/src/demos/hold_key.zig#L14) and
[demo controls](templates/zig/src/control.zig#L50).

### B2. Use one focus and text input contract

The kit's [input method](kit/input_method.zig#L131) keeps a key that changed
language or ended a composition until its release. The
[text field](kit/text_field.zig#L118) can consume an event without changing the
text. Filtering releases before dispatching to a field breaks this contract.

**Reproduced in Calculator.** Starting in English, two complete Ctrl+Space
press-and-release cycles leave the same framebuffer as one cycle. In catalogue
Search, the same two cycles restore the original English frame. In Calculator,
an intervening Home press also allows the second toggle to work. After entering
Pinyin spelling `ni`, the first Enter commits the letters and a second distinct
Enter leaves the same frame. [Calculator](apps/calculator/src/calculator.zig#L206)
returns early on all releases. [Files](apps/files/src/files.zig#L383) and
[catalogue Search](templates/zig/src/catalogue.zig#L189) demonstrate the
field-first pattern.

Focus has a second meaning in [the input constructor](kit/ui/components.zig#L295).
It sets the field used for hints, while app logic independently selects the
recipient of keys. [Infrared](apps/infrared/src/screen.zig#L632),
[Keyboard](apps/keyboard/src/draw.zig#L317) and the
[Form demo](templates/zig/src/demos/form.zig#L21) each draw an inactive field
in a different way.

**Agreed design, unbuilt.** A standard form keeps track of the focused
control and routes input to it. The same focus determines the visible
selection, cursor and hints. Custom screens can manage these explicitly.
The [two-slider example](#two-sliders-in-one-form) shows what the developer
delegates and what stays in the application.

Focus must survive redraws and update as each event is handled. The
[runtime](kit/app.zig#L200) can deliver several events before drawing.
Building a field should leave focus unchanged. Two instances of the same
form need independent focus, just as they need independent values.

**Text fields.** Use the focused field to select
the language label and composition candidates.
Support inactive, read-only, disabled and invalid fields, with separate
validation feedback. Pass every relevant event, including releases, to the
active input method before app-level Enter, Esc or navigation. On focus change,
end composition according to the existing field policy and clear held-key
ownership safely. A hidden or inactive field must never supply candidates.

**Check.** Repeat the Calculator cases. In a two-field form switch languages,
compose a word, cancel it with Esc, then move focus. Verify that the next Esc
has the screen's meaning, that no spelling leaks, and that exactly one cursor
and one set of hints are active. Include a focus-off and focus-on cycle.

### B3. Give interaction state the same reuse model as rendering

The current separation of behavior and drawing is useful. The difficulty is
that the separation varies by control. [ListState](kit/ui/keys.zig#L46) can
select, confirm or cancel. At a boundary a null result can also mean a key was
unrelated. Tabs have a disabled outcome. Text fields distinguish ignored, used
and changed. A disabled list is a drawing option, and a [slider](kit/ui/components.zig#L239)
accepts a percentage while its range and adjustment logic live elsewhere.

**Agreed design, unbuilt.** A focused control supplies its standard keys,
repeat behavior and hints. A form or custom screen forwards events to
the control. The app can override the defaults. The control applies its
own rules and reports what happened. The application chooses the effect.
For example, the same slider can update a live preview in one app and
edit a draft in another.

The [volume sketch](#2-the-same-screen-with-an-explicit-result) uses the
[text field's existing outcomes](kit/text_field.zig#L51) as the
convention for sliders. A standalone slider can return `.changed` because
its caller already knows which control received the key.

| Event on the focused slider | Control outcome | Screen responsibility |
| --- | --- | --- |
| C at 70 with a step of 10 | `.changed`, now 80 | Apply the change or mark it for saving. |
| C at the maximum | `.used`, value unchanged | Keep the event local. Avoid a redundant save. |
| Ctrl+C | `.ignored` | Handle the shortcut if the app defines one. |
| Esc | `.ignored` | Return `.back` when the screen's Back binding matches. |

#### Reporting changes to the screen

**Agreed design, unbuilt.** A control updates its state and returns a typed
event to the caller. A form identifies the field that changed using one of
its declared field names. The [two-slider sketch](#two-sliders-in-one-form)
uses `.volume` and `.brightness`. A translated label or a different row order
leaves those identities intact.

The screen handles the result in its key handler. It can read the new value
immediately, apply it, queue a save or leave it as a draft. No per-field
callback registration is needed. In Zig, an exhaustive switch over the
fields also shows where the app needs to handle a newly added field.

The form's result and the screen's `kit.Action` answer different questions.
The form reports what changed locally. The screen tells its parent whether
to navigate or perform an application action. A Brightness adjustment can
therefore return `.{ .changed = .brightness }` from the form and `.none`
from the screen.

**Control results.** Preserve control-specific results such as a selected
item or a requested action. Return `.used` for a consumed key at a limit
and `.ignored` only when a parent may handle the key. A blocked action
reports its reason without changing the value.

Derive appearance, enabled state, hints and help from the same action
definitions. Separate keyboard focus, current selection, primary emphasis,
pressed state and work in progress. Use immediate changes for sliders,
switches and checkboxes. A Select edits a draft while open. Enter commits
and Esc restores the saved value. Forms may keep a draft until Save.
Share the policy across the app and the demo.

**Check.** Put a non-wrapping list inside another navigable view. Reaching its
last row must not inadvertently move the parent. A disabled control must leave
its value unchanged, provide an accurate explanation and advertise no
unavailable action. A busy action must start at most one operation.

### B4. Make modal behavior an explicit policy

[Dialog rendering](kit/ui/ui.zig#L321) takes a question, labels and a
`TabsState`. Focus capture, cancellation, choice of default, result handling
and restoration of the invoking control remain with the app.

[Files](docs/design.md#files) initially focuses Delete.
[Tailscale](apps/tailscale/src/screen.zig#L435) initially focuses Switch.
[Infrared](docs/design.md#editing-remotes) initially focuses Cancel.
[Recorder](apps/recorder/src/recorder.zig#L402) initially focuses Keep and
uses a second Esc to discard. These are existing product choices. The held-key
issue in B1 can be fixed while keeping them.

**Agreed design, unbuilt.** For a two-answer confirmation, the kit handles
selection, activation and cancellation. The screen passes each event to the
open question and handles the named result. Reordering or translating the
buttons preserves the meaning of each answer.

| Input in [Counter](#4-a-confirmation-with-one-owner) | Helper result | Screen response |
| --- | --- | --- |
| Move between Keep and Reset | `.pending` | Keep the question open and the count unchanged. |
| Choose Keep or press Esc | `.cancelled` | Dismiss the question and stay in Counter. |
| Choose Reset | `.confirmed` | Set the count to zero once and dismiss the question. |

These are local outcomes. Counter returns `.none` to its parent in all
three cases. The Esc that cancels the question cannot also take the
user back to Tools. Only a later Esc on the screen requests `.back`.

**Required initial choice, agreed and unbuilt.** Each caller must specify
which answer starts selected. Omitting the choice must fail at compile time.
The initial choice controls what a fresh Enter will do. It has no effect
on which answer represents cancellation or which button appears first.

| Language | Required choice in the Counter sketch | Initial answer |
| --- | --- | --- |
| Zig | `.default_choice = .cancel` | Keep |
| Rust | `Choice::Cancel` passed to `Confirmation::new` | Keep |
| OCaml | `~default:Cancel` passed to `Confirmation.make` | Keep |

An explicit argument adds a small amount of code at each call site. It
lets a reviewer see what Enter will do without consulting the kit's source.
When migrating Files, choose Confirm to preserve Delete. When migrating
Infrared, choose Cancel to preserve its current behavior. Review changes
to those product decisions separately.

**Checks for the new helper.** Remove the choice from each example and
verify that compilation fails at the constructor. Test both initial choices
with both button orders. Enter should activate the named choice in each
case. Also try a held opening key, Esc, a disabled answer and help. Verify
that the underlying screen receives no unintended action and focus returns
to the initiating item.

## Layout, visual design and limits

The visual foundation is a strength. [Settings](docs/pictures/settings-display.png),
[Search](docs/pictures/search.png) and [Files](docs/pictures/files-delete.png)
share recognizable alignment, line heights, bars and selection treatments.
The two themes preserve the same structure while using different selection
styles. Retain the spacing scale, logical pixels, theme roles, compact
typography and keyboard-first design.

### C1. Make the available space predictable

The [layout engine](kit/ui/layout.zig#L121) stretches children across the
parent by default. Along its direction, a fill size participates in growth.
Growing children generally keep their natural minimum size unless clipping
or ellipsis allows them to shrink. A zero-height spacer still counts as a
child for the gaps on either side. These rules interact with the implicit
screen padding and the manually supplied number of visible list rows.

**Reproduced in Calculator.** The [row calculation](apps/calculator/src/calculator.zig#L19)
allows one gap between history and the prompt. The [view](apps/calculator/src/calculator.zig#L264)
adds a spacer between them, producing two gaps. Four rows, two gaps and the
field consume 104 + 6 + 23 = 133 pixels in a 130-pixel body. In the headless
frame the top of the prompt moves from y = 129 with three entries to y = 132
with four. Its final two rows fall under the hint bar starting at y = 153.

![Existing Calculator snapshot with four history rows and the bottom edge of the prompt meeting the hint bar](docs/pictures/calculator.png)

The image is the existing [Calculator snapshot case](system/snapshots.zig#L216).
The coordinates above are logical pixels.

**Decision.** Let the history region take the available space and pin the
prompt below it with one gap. Reuse this arrangement for lists with headers,
footers and validation messages. Provide a viewport calculation shared by
list drawing, scrolling and page movement. A viewport is the part of a list
currently visible. Allow an explicit fixed row count when required. Use the
same layout inputs in event handling so page movement works before a redraw.

Document how content size, fill, growth, shrinkage, percentage sizes, gaps and
anchoring interact. Distinguish centering children from positioning the current
element. Report content that exceeds its allotted area in development builds.

**Check.** Show zero through five history entries. The prompt retains its
position and bottom edge. Add the count to Search and verify three normal rows,
correct movement through the last result and no overlap with either bar.

### C2. Handle narrow, long and dense content consistently

The following cases are derived from the implementation. They identify useful
boundary tests even where no bundled app currently supplies the extreme value.

| Area and evidence | Proposed change | Acceptance check |
| --- | --- | --- |
| [List rows](kit/ui/components.zig#L76) shorten a label only when a trailing value exists. A very long value can consume the whole row. [Files](apps/files/src/files.zig#L502) calculates spare width itself. | Centralize label, icon, gap and trailing-value measurement. Preserve a fitting value, define a fallback when the value alone exceeds the row, and offer a detail view for hidden text. | Long labels with and without icons or values stay within the row. A value wider than the screen has a defined result. |
| [Text paint](kit/ui/paint.zig#L15) can emit three dots when fewer than three cells fit. [Tile fitting](kit/widgets.zig#L126) cuts bytes, while titles count display cells. | Use one UTF-8-aware fitting operation for titles, tiles, labels, tabs and table cells. Support start, end and preserved suffixes. Fit the truncation marker itself. | Test zero to three cells, mixed English and Chinese, long paths and input-language suffixes. No partial character or marker extends into a neighbor. |
| [Hints](kit/ui/ui.zig#L351) are fitted against the screen width. [Page dots](kit/widgets.zig#L100) occupy part of that width later. | Reserve the dots and margins during the same measurement pass. Rank essential actions first. Put additional actions in contextual help. Apply the rule to composition hints too. | With long hints and several pages, no badge overlaps a dot. Every omitted action is discoverable. |
| The [scrollbar](kit/ui/components.zig#L302) rounds a 104-pixel track showing 4 of 1,000 items down to a zero-pixel thumb. | Give the thumb a minimum of one logical pixel and map the first and last scroll offsets to the ends of the remaining track. | For 4 of 1,000 rows, the thumb is visible at the top, middle and bottom. It disappears when everything fits. |
| The [chart](kit/ui/chart.zig#L53) reserves an 8-pixel gap. With 36 samples at 312 pixels wide, the slot is 8 pixels and bar width becomes zero. The API accepts up to 128 samples. | Reduce the gap as density increases. Aggregate samples when there are more samples than drawable columns. Define how missing samples, extrema, the cursor and thresholds survive aggregation. | Check 1, 35, 36 and 128 samples, narrow panes, missing data and a flat range. Valid nonzero bars remain visible. |
| [Tables](kit/ui/table.zig#L39) allocate natural widths to later columns and give the first column what remains. Many wide numeric columns can exhaust the available width. | Give columns a minimum and an overflow policy. Allow the caller to prioritize fields or show secondary details separately. | Test a narrow table with long names, large numbers, translated headers and no rows. Essential values remain distinguishable. |

**Overflow rules.** Reserve the icon and gap only when present. If a value
cannot fit alone, show a fitted value and make the full row available in
details. Keep the first identifying column of a table and move lower-priority
columns to row details before any columns overlap. For charts, reduce
spacing to zero before grouping samples. Group by pixel column, retain
the minimum and maximum, and leave empty groups blank. Do not join across
a missing sample. Keep cursor readouts tied to the original sample and
test thresholds against the original extrema.

### C3. Coordinate layers and clipping

[Select](kit/ui/select.zig#L19) places its open menu as an anchored ordinary
child. Later siblings can paint over it. Its [test](kit/ui/control_tests.zig#L57)
checks positions but does not verify which pixels remain visible.
[Clipping](kit/ui/paint.zig#L66) takes effect after an element's own content
is painted. Deferred fields are drawn after the ancestor clip has been restored.
This makes a clipped field or a custom drawing behave differently from a
clipped child.

**Decision.** Give Select an anchored layer. Open below if it fits, otherwise
use the larger available side and scroll if necessary. A clip bounds both
the element and its descendants, including custom drawing. Paint the body
first, then the active sheet and its menus, then any modal. Within the
top active scope, paint composition candidates above their clipped field.
Hide the lower scope's candidates until focus returns. Notifications take
no input and wait while a modal is open. Match input order to the top
interactive layer. Esc dismisses one layer at a time.

**Check.** Open a Select above an opaque later sibling and near each screen
edge. Put an input in a clipped split pane, start composing and open a modal.
Check the actual pixels as well as the rectangles and the recipient of each key.

### C4. Keep states legible in both themes

[Muted text](kit/ui/element.zig#L34) uses the wallpaper color. Calculated from
the [default](kit/assets/themes/default.theme) and [orange](kit/assets/themes/orange.theme)
source colors, the approximate contrast against a tile is 1.58 to 1 and 1.61
to 1 respectively. Against the selected orange-theme tile it is 1.32 to 1.
These calculations use source colors before display conversion. Physical
display measurements remain open. Disabled labels can be difficult to read.
Muting inherited text and outlines also leaves some backgrounds and custom
drawings unchanged.

**Decision.** The [reviewed design](docs/design.md#layout-and-components)
assigned disabled elements the wallpaper role. Add an optional disabled
foreground role, using the surface's readable text role as the fallback
for older themes. Include an unavailable cue and a short reason when a
blocked key is pressed. Use an outline for focus and a check mark or label
for a saved choice when both states coexist. Preserve the filled and framed
theme conventions and the current plain background. Verify on the actual
display before claiming that readability has improved.

**Check.** Compare normal, focused, selected, pressed, mixed, disabled, busy and
error states in both themes at device resolution. Verify that the selected
value and reason for a disabled action remain readable without depending on hue.

### C5. Make resource limits diagnosable

The [frame](kit/ui/ui.zig#L80) allows 256 elements, 8,192 bytes of shared
scratch storage, eight hints and four overlays. The [deferred drawing list](kit/ui/paint.zig#L55)
holds eight fields per painted tree. The [C interface](kit/include/qubix.h#L19)
allows sixteen open field handles, which is a different limit. Element or
scratch exhaustion can produce a small square. Other limits can omit content
without a specific explanation.

**Decision.** Keep bounded storage. Publish each limit with its scope, failure
behavior and recovery path. Expose a development diagnostic naming the
component, requested amount and remaining room. Distinguish deliberate fitting
from exhausted storage. A failed modal must not leave an invisible active
confirmation. Cancel it, consume the triggering key and show a short error
using reserved space. Start with a development-only text dump of the tree,
measured and final rectangles, inherited styles, clips, focus, key routing
and peak storage use. Use it in headless tests. Defer a graphical inspector.

**Check.** Exercise each limit just below, at and just above capacity. Verify a
specific diagnostic, a usable frame, safe input handling and recovery in the
next frame.

## Component coverage

### D1. Distinguish public components from examples of composition

The catalogue has 34 foundation examples and recipes plus 38 entries in the
component categories. In the [Zig demos](templates/zig/src/demos), 24 of the 38
directly use a corresponding high-level component or layer. The remaining 14
combine other elements, use lower-level drawing or simulate an interaction.
This classification describes what a developer can call. A direct rendering
API does not imply that the kit supplies its keyboard behavior.

| Category | Corresponding component or layer | Composed example or simulation |
| --- | --- | --- |
| Actions | Button, Checkbox, Switch, Rating | Clipboard, Toolbar |
| Fields | Slider, Radio, Select | Number input, Time field, Colour picker, Date picker |
| Navigation | Tabs, Menu, Accordion, Steps | Command, Scroll view |
| Feedback | Alert, Progress, Spinner, Notification, Badge, Skeleton | Message |
| Views | Dialog, Sheet, Popover, Split view | Image, Editor |
| Data | Table, Chart, Description list | Tree, Virtual list, Diff |

The distinction is important for reuse. For example, [Number input](templates/zig/src/demos/number_input.zig)
renders a button and implements stepping in the demo. [Virtual list](templates/zig/src/demos/virtual_list.zig)
constructs visible rows itself even though the kit has `listWindow`.
[Image](templates/zig/src/demos/image.zig) demonstrates custom drawing.
All three are useful lessons if the catalogue explains what they provide.

**Decision.** Classify each entry as a component, behavior helper, recipe,
simulation or design sketch. Record the public functions it actually exercises
and the code a caller must supply. Keep recipes for specialized presentations
such as Diff and Tree until repeated use establishes a shared contract.

**Check.** From every entry, a developer can identify the available public
operation, what they would need to copy, and whether the displayed behavior
is implemented in the kit, in the demo or only in the preview.

### D2. Prioritize reusable behavior found in multiple apps

| Need | Proposed reusable unit | First applications and check |
| --- | --- | --- |
| Forms and search | Field focus order, labels, validation, composition, result reset and an empty state. Let the app supply matching and ranking. | Infrared rename, Keyboard macros, Calculator tools and catalogue Search. A query change resets both selection and scroll. |
| Selection and navigation | A selection model with explicit orientation, wrapping, disabled items, draft and committed choices. Add grid navigation for partial pages. | Menu, Radio, Select, Tabs and Tiles. Cancel restores the saved choice. Moving through a partial page never selects a missing item. |
| Numeric adjustment | A bounded value with step, fine step, clamping, formatting and a change event. Let controls render a percentage, a number or a time. | Settings, Slider, Number input, Rating and Split view. Verify both ends and a change of step. Keep calendar and unit rules explicit. |
| Actions | Button behavior with independent emphasis, pressed, busy and disabled properties. Distinguish an immediate switch from a checkbox for membership, including a mixed group. | Save, Pin and grouped choices. A repeated activation neither duplicates work nor reverses a toggle. |
| Lists and data | Reusable rows with leading icon, title, optional subtitle and trailing content. Share selection styling, stable item identity, window calculation and scrolling with tables and logs. | Files, Recorder, Store and the listener. Reordering data preserves the intended item. Formatting work stays proportional to visible rows. |
| Editing | Reusable cursor, selection, input method, multiline movement and clipboard operations. Leave document storage and application commands with the app. | Editor and Terminal. Test mixed-language selection, paste and cancellation without sending an unintended command. |
| Charts and meters | A density-aware plot area with missing samples, guide labels, a threshold and a distinct unlit state. Preserve custom drawing for specialized plots. | Listener and Scope. Verify that a missing reading, zero and an unlit bar have distinguishable meanings. |

The [project plan](docs/plan.md#L55) already records decisions for shared
clipboard support, contextual help, chart options and keeping a title suffix
or end. Their implementation was pending in the reviewed tree. Start with
forms, selection, adjustment and actions. Extract a shared helper when two
real uses agree on the behavior. For the other rows, keep a working recipe
and tests until a second use establishes which part should be public.

## Catalogue and demo programs

### E1. Make each entry useful for learning and adoption

Keep the native grid, retained selection, search, short guides and one example
module per entry. These fit the device well. The [coverage and reference sections](docs/design.md#catalogue-coverage)
still use “planned” and “proposed” for examples whose current status varies.
The [search ranking](templates/zig/src/catalogue.zig#L108) uses names and
handwritten terms. A name such as `drawTile` can be found while `ListState`
and `listWindow` are difficult to discover directly.

**Decision.** Use one catalogue index for stable entry identifiers, names,
status, categories, aliases, source paths by language, public symbols and
expected interactions. Support qualified names, differing case and underscores.
Keep use, keys and expected result on the device. In the browser or reference
guide add the signature, defaults, state owner, emitted events, focus and
repeat policy, layout requirements, limits, a minimal example and an app that
uses it. Provide separate links to the example and the implementation.

**Check.** Search for `ListState`, `listWindow`, `list_window`, `drawTile`,
“confirmation” and “focus trap”. Open the correct example in each language.
Verify that every documented public feature has an example or a recorded reason
for exclusion, such as a system-only operation.

### E2. Keep the browser and native experience comparable

The [browser](catalogue/preview.js#L1185) uses a mixture of shared drawing and
[JavaScript component sketches](catalogue/components.js#L1). Parts counter
uses R to reset a single row in the browser and Backspace to reset all counts
in the [native example](templates/zig/src/demos/parts_counter.zig#L16).
Tabs teaches different key choices, the Slider layout differs, and Tiles uses
different launcher content. A path inferred from the display name also misses
exceptions such as OCaml's `list_screen.ml`. Some source links open a general
guide regardless of the selected language.

**Decision.** Run shared demo state transitions and drawing through the
existing WebAssembly bridge. Where a simulation remains useful,
label it in place and explain the difference. Generate displayed filenames
and links from the catalogue index. Provide a stable link to each demo and
variant, and a reset action for a reproducible starting state.

**Check.** Replay the same keys and timer events on each shared native and
browser example. Compare state changes as well as pixels. Verify each language
link against a real source file. Keep intentionally different sketches in a
separate set of checks.

### E3. Correct individual lessons

F/X currently changes the variant in many control demos. This takes the usual
vertical movement keys away from menus and lists, and can also conflict with
typing. Let the example retain the keys used in an actual app. Move variant
selection into the guide or a separate catalogue control. Keep Z/C for
horizontal movement and use the named arrows while a field owns the letters.

The following changes apply to equivalent examples in all four templates.
Links point to the Zig sources as starting points.

| Example | Observation | Proposed correction and check |
| --- | --- | --- |
| [Text entry](templates/zig/src/demos/text_entry.zig) | Esc and Enter are handled before composition. The byte count is labeled as characters. | Dispatch to the field first. State the byte limit accurately or count the intended units separately. `A你好B` occupies 8 UTF-8 bytes, 4 Unicode code points and 6 display cells. |
| [Form](templates/zig/src/demos/form.zig), [List](templates/zig/src/demos/list.zig), [Search](templates/zig/src/demos/search.zig) | Each restricts the field's event stream differently. Form excludes ordinary Space and Ctrl+Space. List omits the language shortcut. | Use the catalogue Search routing pattern. Exercise spaces, switching languages twice, composing, deleting, moving focus, an empty query and recovery from no results. |
| [Command](templates/zig/src/demos/command.zig) | The displayed query is preset. The empty state suggests Backspace, which does not edit it. | Use a real editable query and filter. Verify that Backspace restores matches and Enter runs only the selected command. |
| [Modifiers](templates/zig/src/demos/modifiers.zig), [Key events](templates/zig/src/demos/key_events.zig) | The guide says Shift has no flag. Event displays omit several available flags. | Show actual Shift, Sym, Fn where delivered, Ctrl, Alt, repeat and release alongside the resulting key. Test Shift with a non-letter and a held key. |
| [App lifecycle](templates/zig/src/demos/app_lifecycle.zig) | The text promises a frame after every event. The runtime can combine events. | Show event and frame counts separately, explain idle ticks and replay a burst followed by a single presentation. |
| [Button](templates/zig/src/demos/button.zig) | Busy is a selectable state that reports a save in progress. It does not run a timed save. Primary styling also represents a pressed toggle. | Demonstrate one timed operation, reject repeated activation, show completion and count starts. Display pressed state separately from emphasis. |
| [Clipboard](templates/zig/src/demos/clipboard.zig), [Editor](templates/zig/src/demos/editor.zig) | Clipboard changes a local flag. Editor inserts a fixed “a” on Enter. | Label both simulations. When shared functionality exists, demonstrate copying and pasting changed text, multiline typing, read-only movement and selection. |
| [Virtual list](templates/zig/src/demos/virtual_list.zig), [Scroll view](templates/zig/src/demos/scroll_view.zig) | The examples implement their own visible ranges. | Teach the supported window or binding equivalent and shared viewport behavior. Jump to row 1,000, page back and verify the visible range and thumb. |
| [Menu](templates/zig/src/demos/menu.zig), [Select](templates/zig/src/demos/select.zig), [Accordion](templates/zig/src/demos/accordion.zig) | The demo controls and the component share navigation. Some hints stay fixed after state changes. | Give vertical choices vertical keys. Update the hint when expanded or open. Verify that Esc closes a choice without changing its saved value. |
| [Dialog](templates/zig/src/demos/dialog.zig), [Notification](templates/zig/src/demos/notification.zig) | The cancellation result is cut off. The banner can cover the variant selector. | Shorten or wrap the result within a measured area. Keep demo controls outside the overlay's area. Show actual focus restoration and verify that a notice preserves list movement. |
| [Battery](templates/zig/src/demos/battery.zig), [Stopwatch](templates/zig/src/demos/stopwatch.zig), [Fonts](templates/zig/src/demos/fonts.zig) | The [clock font](kit/font.zig#L224) covers digits and colon. The examples request a percent sign, decimal point or letters. | Use a supported face for the extra glyphs or extend the font at every scale. Show the supported character set in Fonts. Verify that no fallback boxes appear. |

## Language bindings and compatibility

### F1. Give each language an idiomatic way to run the same app

The [C bridge](kit/c_app.zig#L1174) shares rendering with the Zig kit.
[C++](templates/cpp/src/qubix.hpp#L652) ties a frame to object lifetime.
[Rust](templates/rust/src/qubix.rs#L1255) uses a frame lifetime for elements.
[OCaml](templates/ocaml/src/qubix.ml#L450) allows functions to be chained with
the pipeline operator. These are useful language-specific choices.

The first program a developer sees also exposes integration details. The
[Rust starter](templates/rust/src/lib.rs) contains thread-local state, raw
canvas pointers and exported callbacks. The [C++ starter](templates/cpp/src/main.cpp)
also implements all five callbacks. The introductory reference demonstrates
registering a view, while the Rust catalogue opens a frame from
[its render callback](templates/rust/src/catalogue.rs#L289). A developer must
determine which setup to keep.

The [runnable Rust and OCaml examples](#rust-and-ocaml-examples) use
`use_view` with a small adapter in each application. They show how much of
the setup can already be isolated and which details still appear at startup.
The [interface sketches](#proposed-rust-and-ocaml-interfaces) show the
same Counter screen with registration handled by the binding.

**[Agreed startup contract](docs/design.md#starting-an-app), unbuilt.**
Register one root at the app entry point. The C++, Rust and OCaml bindings
will retain the root state and connect it to the kit. The app author
provides the screen, input handling and any requested timer behavior.
The binding supplies the callback names, signatures and default behavior
for unused hooks. Zig keeps its existing entry point.

Use these registration forms when Counter becomes a screen in Tools.
The Zig calls work today. The others are the target API, shown as sketches.
Keep macros limited to exporting the required symbols. Ordinary functions
handle state and events and can be tested directly.

| Language | Standalone Counter | Tools with Counter inside |
| --- | --- | --- |
| Zig | `try kit.run(init, &counter);` | `try kit.run(init, &tools);` |
| C++ | `QUBIX_APP(Counter)` | `QUBIX_APP(Tools)` |
| Rust | `qubix::app!(Counter);` | `qubix::app!(Tools);` |
| OCaml | `Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()` | `Qubix.App.mount ~init:Tools.init ~update:Tools.update ~view:Tools.view ()` |

**What happens after registration.** The [C interface](kit/include/qubix.h#L175)
has five callbacks. The [runtime](kit/c_app.zig#L1174) calls startup once,
passes a key to the root, draws through a registered view or a render
callback, asks for the next timer interval and delivers elapsed time.
The [OCaml stubs](templates/ocaml/src/qubix_stubs.c#L43) already supply
the C functions. The OCaml helper can register closures for those stubs.
The C++ and Rust helpers must supply the exported functions once per app.

- **Input.** Tools handles a child's Back locally. At the root the binding
  converts Back or Quit to the C key callback's exit flag. A handled child
  Back leaves Tools open.
- **Drawing.** Keep the root state for the next frame. Release references
  to the current frame when drawing ends. A second Counter gets its own
  state and uses the same registration.
- **Time.** With no timer, the binding reports `-1` to the kit. For Stopwatch,
  Tools chooses when to request ticks and where to forward them. Registering
  the root creates no background task.

**Scope.** This registration change fits the existing C callbacks. It
does not add a focus callback or let the current `void` tick callback
return an action. Handle cancellation on focus loss as a separate interface
change, following the [revision rules](#f2-define-the-compatibility-boundary-for-c-and-copied-wrappers).
Leave timer-driven app exits outside this change.

**Binding requirements.** Keep raw interoperation available in an advanced
interface. Publish a language capability table. Include app focus
callbacks, actions, device builds, text editing and custom paint. For example,
the reviewed C callback returns a quit flag, Zig supports additional actions
and a focus callback, and [OCaml has no device build yet](docs/how-it-works.md#L617).
Expose focus loss to every binding that must cancel a gesture or composition.

Document binding-specific limits next to the operation. Rust's
[formatted text](templates/rust/src/qubix.rs#L1497) has a 128-byte local
capacity. Its [paint capture](templates/rust/src/qubix.rs#L2035) has a separate
1,024-byte budget and an alignment limit. Oversized captures can produce an
empty box. Return or report truncation and unsupported captures. Offer a
windowed list interface in each language that can construct the visible data
without first materializing the full collection.

**Check.** Start each small app without handwritten bridge callbacks or
timer stubs. Verify that Counter retains changes across frames, that two
Counters in Tools remain independent and that closing one leaves Tools
open. Compare timer requests with and without a running Stopwatch.
Starting from each small template, implement the same Search,
confirmation and custom drawing cases. Compare actions, displayed state and
failure messages. Exercise a 129-byte formatted value, a large drawing
capture, field exhaustion and a long list. Document intentional differences.

### F2. Define the compatibility boundary for C and copied wrappers

The [interface description](docs/how-it-works.md#L570) suggests that appending
fields preserves compatibility for older apps. The [header](kit/include/qubix.h#L108)
and [callback](kit/include/qubix.h#L176) pass `qubix_key` by value. Before
commit `cb5650c` its fields occupied 8 bytes under the usual Windows x64
layout. Adding the modifier and repeat fields increased the size to 12 bytes.
Under the [Microsoft x64 calling convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention?view=msvc-170#parameter-passing),
an 8-byte aggregate can be passed directly and a 12-byte aggregate is passed
indirectly. Keeping the original field offsets alone cannot guarantee binary
compatibility.

This is a build and versioning risk when declarations from different revisions
are linked together. Existing self-contained binaries carrying their own kit
are a different case. The review did not reproduce a mixed-version failure.
The templates copy wrappers into applications, as illustrated by the two
Rust files in [the template](templates/rust/src/qubix.rs) and
[Christmas tree](apps/christmas-tree/src/qubix.rs).

**[Decision](docs/design.md#sharing-language-bindings), unbuilt.** Keep one
source for each binding in the kit. Use the kit dependency selected by
the app's [manifest](templates/rust/build.zig.zon) for the runtime, C header
and language binding. No separate runtime package is required on the device.
Build offline from the selected checkout with the existing toolchains.

| Language | What the kit supplies | What the project supplies |
| --- | --- | --- |
| Zig | The existing `kit` module | The root value and `kit.run` call |
| C++ | The binding header and registration helper through the kit include path | An entry point, screen and test |
| Rust | A local `qubix` crate with the registration macro | A library crate that registers its root |
| OCaml | The `Qubix` module and C stubs built together | App modules and an entry point that mounts the root |

Resolve paths relative to the project, including projects outside
`apps/`. Check that Cargo uses the selected kit path. For Dune, stage
binding sources from that kit in the build directory if needed. Keep
generated files out of the app's editable source tree.

**Revision check.** Give incompatible C interface layouts distinct integer
revisions. Bump the revision when a by-value layout, calling convention,
enum representation or callback signature changes. Compare the header,
bridge and binding revisions before linking. Also test sizes, alignment,
offsets, enum values and callback signatures on supported targets. A
version check alone cannot detect a declaration that drifted by mistake.
Keep source migration notes for changes to the public language APIs.

**Migration.** Leave existing standalone executables intact. Identify
legacy projects with copied bindings and document how to keep their old
kit or migrate. Show which imports and build files need to change. Report
local edits for manual merging. Building must never overwrite app sources.
For an unrecognized or mismatched binding, stop before linking and give
an actionable message. An example with illustrative revision numbers follows.

```text
Cannot build counter. The copied binding src/qubix.rs uses interface 1.
The selected kit uses interface 2. Use its shared qubix crate or
select the matching older kit. Local files have been left unchanged.
```

**Check.** Build fresh and migrated projects outside the repository, with
a kit path containing spaces. Upgrade the kit and rebuild without copying
source files. Test an intentionally stale wrapper and verify that the
diagnostic identifies the path, revisions and remedy. Exercise key callbacks
on each supported target, especially Windows x64. Independent upgrades of
dynamically loaded binaries are outside the current source-build model.

## Worked examples for app authors

Example 1 and the [runnable Counter and Tools examples](#runnable-counter-and-tools-examples)
target the current kit. Examples 2–9 illustrate the agreed screen, action,
hint and control behavior, including typed form events and named confirmation
outcomes. The initial answer is required. The precise binding and dialog
constructor syntax remains illustrative.
These sketches are unbuilt. Keep the two sets of modules separate when
evaluating them.
In the sketches, a screen returns `.back` to leave its destination. At the
root this exits the app. [Example 6](#6-embedding-counter-in-tools) shows
how a parent handles the same request inside an app.

| Question an app author might ask | Current volume example | Volume screen sketch |
| --- | --- | --- |
| Where does this row appear? | Follow `ui.add` to the implicit root. | Read `Screen.body`. |
| What can a helper change? | It receives the entire mutable `Ui`. | It builds an `Element` using a limited builder. |
| Which keys work? | Compare the key handler with the separately written hints. | The slider provides adjustment keys and hints. The screen adds Back. |
| Where are the bounds and step? | Inspect both branches of the handler. | Read the slider state initializer. |

### 1. A complete screen using the current Zig API

This is a standalone app source file for a project that imports `kit`. It
adjusts an in-memory volume value. It does not change hardware settings.
Start at 70%, press C to reach 80%, then press Ctrl+C. The value should remain
at 80%. A fresh Esc exits.

```zig
//! A one-screen volume control. The value lives until the app quits.
const std = @import("std");
const kit = @import("kit");

fn levelRow(ui: *kit.Ui, label: []const u8, value: u8) *kit.ui.Element {
    return ui.row().alignment(.center).gap(.medium).children(.{
        ui.text(label).color(.name),
        ui.slider(value, .{}),
        ui.textf("{d}%", .{value}).width(kit.mono.measure("100%")),
    });
}

const Sound = struct {
    volume: u8 = 70,

    pub fn handleKey(self: *Sound, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt or event.shift or
            event.sym or event.function) return .none;

        switch (kit.nav(event) orelse return .none) {
            .left => self.volume -|= 10,
            .right => self.volume = @min(100, self.volume +| 10),
            .back => if (!event.repeat) return .quit,
            else => {},
        }
        return .none;
    }

    pub fn view(self: *const Sound, ui: *kit.Ui) void {
        ui.title("sound");
        ui.hint("z", "less");
        ui.hint("c", "more");
        ui.hint("esc", "back");
        ui.add(levelRow(ui, "Volume", self.volume));
    }
};

pub fn main(init: std.process.Init) !void {
    var sound: Sound = .{};
    try kit.run(init, &sound);
}
```

Read `Sound` from the state outward. The `volume` field survives redraws.
`handleKey` changes it. `levelRow` builds one fresh row for this frame.
`ui.add` places that row in the implicit body. Removing `ui.add` would leave
the bars but no row. The formatted percentage uses frame storage so its
text survives the return from `levelRow`. Reserving room for “100%” keeps
the track still when the number changes.

The test below belongs in the same file. It checks behavior without creating
a canvas, opening the catalogue or inspecting the element tree. The last
assertions simulate receiving a repeat from the preceding screen, followed
by an independent press.

```zig
test "C raises volume, Ctrl+C leaves it alone, held Esc cannot quit" {
    var sound: Sound = .{};
    const c: kit.KeyEvent = .{ .key = .{ .character = 'c' }, .down = true };
    _ = sound.handleKey(c);
    try std.testing.expectEqual(@as(u8, 80), sound.volume);

    var shortcut = c;
    shortcut.ctrl = true;
    _ = sound.handleKey(shortcut);
    try std.testing.expectEqual(@as(u8, 80), sound.volume);

    var back: kit.KeyEvent = .{ .key = .{ .named = .esc }, .down = true };
    back.repeat = true;
    try std.testing.expect(sound.handleKey(back) == .none);
    back.repeat = false;
    try std.testing.expect(sound.handleKey(back) == .quit);
}
```

### 2. The same screen with an explicit result

**API sketch, unbuilt.** The following would replace the helper and `Sound`
in the first example. Keep the `std` import and `main` from that example. The
important distinction is in the two return types. A component returns one
element. A view returns a whole screen.

```zig
const kit = @import("kit");

fn levelRow(b: kit.Builder, label: []const u8, level: *const kit.SliderState) kit.Element {
    return b.row(.{
        b.text(label).color(.name),
        b.slider(level, .{ .readout = .percent }),
    }).alignment(.center).gap(.medium);
}

const Sound = struct {
    volume: kit.SliderState = .init(.{
        .min = 0,
        .max = 100,
        .step = 10,
        .value = 70,
    }),

    dirty: bool = false,

    const keys = kit.Bindings(enum { back }).init(.{
        .back = .press(.esc, "back"),
    });

    pub fn handleKey(self: *Sound, event: kit.KeyEvent) kit.Action {
        switch (self.volume.handleKey(event)) {
            .changed => {
                self.dirty = true;
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        switch (keys.match(event) orelse return .none) {
            .back => return .back,
        }
    }

    pub fn view(self: *const Sound, b: kit.Builder) kit.Screen {
        return .{
            .title = "sound",
            .body = levelRow(b, "Volume", &self.volume),
            .hints = self.volume.hints().concat(keys.hints()),
        };
    }
};
```

In this sketch, `Builder` is a small handle to the current frame. It constructs
elements and formats their values. It has no methods for changing screen
bars, setting global focus, drawing directly to the canvas or ending the
frame. The runtime takes ownership of the returned screen for layout and
painting. A single row is a valid body.

The slider supplies Z/C and the corresponding arrows, handles repeats and
applies the step within its bounds. The screen adds Back. The hint bar
combines both sets of active bindings. `dirty` marks a pending change in
memory. The app can save immediately or wait for confirmation. This sketch
performs no hardware or file writes.

**Overriding the default keys.** On a screen where F/X are free, the
following optional field in the slider initializer would replace the two
adjustment bindings. The handler and view stay unchanged.

```zig
.bindings = .{
    .less = .repeatable(.up, "less"),
    .more = .repeatable(.down, "more"),
},
```

With this override, X increases the value and C no longer adjusts it.
The hints follow F/X. To shorten a label while keeping Z/C, use the
[presentation override](#generate-hints-from-active-bindings) instead.

A second screen can call `levelRow(b, "Alerts", &self.alert_volume)` with
independent state. It supplies its own actions and title. When a form uses
F/X to move focus, keep the slider's standard Z/C adjustment keys.

**Trade-off.** The developer needs a convenient way to discover the default
keys. Show them next to the slider initializer in the catalogue, followed
by the override and the expected result. The app can reuse the control
without duplicating its adjustment logic.
To adapt the original test, read `sound.volume.value` and expect `.back` on
a fresh Esc. A separate runtime test should verify that Back at the root
exits the app.

#### Two sliders in one form

**API sketch, unbuilt.** The form routes adjustments to the focused slider
and returns a typed change event. The screen records the latest pending
value for each setting and handles Back. This example performs no device
or file writes. The names of the helper methods are illustrative.

```zig
//! A preferences screen with two independently adjustable sliders.
const kit = @import("kit");

const Controls = kit.Form(.{
    .volume = kit.field("Volume", kit.SliderState.init(.{
        .min = 0,
        .max = 100,
        .step = 10,
        .value = 70,
    })),
    .brightness = kit.field("Brightness", kit.SliderState.init(.{
        .min = 0,
        .max = 100,
        .step = 5,
        .value = 40,
    })),
});

pub const Preferences = struct {
    controls: Controls = .{},
    pending_volume: ?u8 = null,
    pending_brightness: ?u8 = null,

    const keys = kit.Bindings(enum { back }).init(.{
        .back = .press(.esc, "back"),
    });

    pub fn handleKey(self: *Preferences, event: kit.KeyEvent) kit.Action {
        switch (self.controls.handleKey(event)) {
            .changed => |field| {
                switch (field) {
                    .volume => self.pending_volume = self.controls.value(.volume),
                    .brightness => self.pending_brightness = self.controls.value(.brightness),
                }
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        if (keys.match(event) != null) return .back;
        return .none;
    }

    pub fn view(self: *const Preferences, b: kit.Builder) kit.Screen {
        return .{
            .title = "preferences",
            .body = b.form(&self.controls),
            .hints = self.controls.hints().concat(keys.hints()),
        };
    }
};
```

`Controls` declares the fields once. Each `Preferences` instance owns its
values and focus. The call to `b.form` builds the visible rows for one
frame. The form can handle the next key before another call to `view`.
The switch on `field` handles the effect of an adjustment. The form still
owns selection and key routing.

| Input in sequence | Focus | Volume | Brightness | Form result | Pending values |
| --- | --- | --- | --- | --- | --- |
| Initial frame | Volume | 70 | 40 | No input | None |
| X | Brightness | 70 | 40 | `.used` | None |
| C before the next frame | Brightness | 70 | 45 | `.{ .changed = .brightness }` | Brightness 45 |
| F | Volume | 70 | 45 | `.used` | Brightness 45 |
| Z | Volume | 60 | 45 | `.{ .changed = .volume }` | Brightness 45, Volume 60 |
| Ctrl+C | Volume | 60 | 45 | `.ignored` | Brightness 45, Volume 60 |

**Boundary check.** Start with Brightness at 95 and press C twice. The
first press should report one change to Brightness and expose the new
value of 100. The second should return `.used`. Count the events as well
as checking the final value, since two writes of 100 would look identical.

The highlighted row and its hints should agree after every redraw. To
check that the hints really follow focus, shorten the increase label for
Brightness only and switch between the rows. For an example with custom
focus handling, see [Inventory](#7-reusing-two-counters-on-one-screen).

### 3. Search with a count and a list that fits

**API sketch, unbuilt.** This answers the earlier [result-count task](#a-concrete-learning-task).
Read `view` first. Each return describes one destination. The three children
of the Search column appear in display order. The detail screen displays the
selected identifier so the full round trip can be tested without launching
another program.

```zig
const kit = @import("kit");
const AppId = enum { files, gps, settings, ssh, terminal };

const Search = struct {
    const Results = kit.SearchState(AppId);
    const items = [_]Results.Item{
        .{ .id = .files, .label = "Files" },
        .{ .id = .gps, .label = "GPS" },
        .{ .id = .settings, .label = "Settings" },
        .{ .id = .ssh, .label = "SSH" },
        .{ .id = .terminal, .label = "Terminal" },
    };
    const detail_keys = kit.Bindings(enum { back }).init(.{
        .back = .press(.esc, "back"),
    });

    search: Results = .init(.{
        .items = &items,
        .max_query_bytes = 24,
        .ranking = .prefix_first,
    }),
    opened: ?AppId = null,

    pub fn handleKey(self: *Search, event: kit.KeyEvent) kit.Action {
        if (self.opened != null) {
            if (detail_keys.match(event) != null) self.opened = null;
            return .none;
        }

        switch (self.search.handleKey(event)) {
            .confirm => |id| self.opened = id,
            .cancel => return .back,
            .changed, .consumed, .ignored => {},
        }
        return .none;
    }

    pub fn view(self: *const Search, b: kit.Builder) kit.Screen {
        if (self.opened) |id| return .{
            .title = "details",
            .body = b.text(@tagName(id)),
            .hints = detail_keys.hints(),
        };

        const results = self.search.results();
        return .{
            .title = b.format("find {s}", .{self.search.query.language().label()}),
            .focus = .field(&self.search.query),
            .body = b.column(.{
                b.input(&self.search.query, .{ .prompt = "~$" }),
                b.textf("Matches {d}", .{results.count()}),
                if (results.count() == 0)
                    b.emptyState("No matches", .{ .detail = "Try a shorter name." })
                else
                    b.list(results, .{ .rows = .fit, .scroll_bar = true }),
            }).gap(.screen),
            .hints = self.search.hints(),
        };
    }
};
```

This design depends on four specific guarantees.

- **Events.** `SearchState` offers each event to its field, including releases,
  before interpreting navigation. It handles composition before Enter or Esc
  can open a detail or leave the screen. A changed query resets the selection
  and scroll range. Confirmation returns a stable `AppId`.
- **Focus.** `focus` identifies a field in persistent state. It selects the
  visible cursor and composition layer. Constructing `b.input` has no side
  effect on another field. The detail screen has no focused field.
- **Layout.** `results()` supplies a read-only view of the matched items and
  selection. With `.rows = .fit`, layout allocates complete rows in the
  remaining space before building visible row elements. The `.screen` gap
  uses the standard three pixels. The count leaves room for three rows.
  Removing the count makes room for four without touching the key handler.
- **Storage.** `items` is static, `search` persists and `results` is a local
  descriptor. The builder must copy the descriptor or consume it immediately.
  It cannot retain a pointer to the local variable. `b.format` produces
  frame-owned text for the title. `b.textf` produces an element for the body.

**Try the interaction.** With case-insensitive matching and prefixes first,
typing S gives Settings, SSH, Files and GPS. Move down three times with
Fn+X, press Enter and return with Esc. GPS should still be selected. Clear
the query and type Q. The empty state should appear and the Open hint should
disappear. The input method must retain the same behavior in both cases.

### 4. A confirmation with one owner

**API sketch, unbuilt.** The optional question determines both whether the
dialog appears and where input goes. The helper returns the
[agreed outcomes](#b4-make-modal-behavior-an-explicit-policy). Counter
clears the question after either final answer and owns the reset itself.

This module supplies the screen for both entry points in examples 5 and 6.
It imports the reusable row in example 7. The agreed `.back` action asks
the parent to leave this screen. At the application root it exits.

**`src/screens/counter.zig`**

```zig
//! A screen that works on its own or inside Tools.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Counter = struct {
    parts: CounterRow = .{ .label = "Parts", .value = 7 },
    question: ?kit.Confirmation = null,

    const keys = kit.Bindings(enum { less, more, reset, back }).init(.{
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .reset = .press(.enter, "reset"),
        .back = .press(.esc, "back"),
    });

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        if (self.question) |*dialog| {
            switch (dialog.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => self.parts.value = 0,
            }
            self.question = null;
            return .none;
        }

        switch (keys.match(event) orelse return .none) {
            .less => self.parts.decrement(),
            .more => self.parts.increment(),
            .reset => self.question = .init(.{
                .message = "Reset the count?",
                .confirm_label = "Reset",
                .cancel_label = "Keep",
                .default_choice = .cancel,
            }),
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
        return .{
            .title = "parts",
            .body = self.parts.view(b),
            .hints = keys.hints(),
            .modal = if (self.question) |*q| b.dialog(q) else null,
        };
    }
};
```

The proposed `modal` slot gives its contents temporary focus and displays
the dialog's hints in place of the screen hints. The handler returns from
the modal branch even after cancellation, preventing the same Esc from
also quitting the app. A dialog ignores activation repeats and returns a
named outcome. Changing the order of its buttons cannot change what resets
the count.

| Input | Expected state after handling |
| --- | --- |
| Press Enter, then receive an Enter repeat before the next draw | The question is open, Keep has focus, count is 7. |
| Release Enter and press Esc | The question is closed, count is 7, the counter remains open. |
| Release Esc, open again, release Enter, move to Reset and press Enter | The question is closed and count is 0. |

The required `default_choice` names the cancel action. Counter labels that
action Keep, so Keep starts selected even if its button moves. Changing the
field to `.confirm` would select Reset. Omitting the field would be an error.

## Applications, screens and reusable components

### 5. Running Counter as the whole application

**API sketch with a shared entry point.** The runtime needs one root value.
For a single screen, that value can be the `Counter` itself. The following
entry point also works with the current API version of Counter in the
[runnable appendix](#runnable-counter-and-tools-examples).

**`src/counter_main.zig`**

```zig
//! Opens the counter directly.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

For the standard Zig template, use this file as `src/main.zig` when building
only Counter. The alternate filename lets the two entry points coexist in
this report. The example imports the public type in
[the confirmation example](#4-a-confirmation-with-one-owner). That file
imports the row from [example 7](#7-reusing-two-counters-on-one-screen).

`@import` makes the module's declarations available. It creates no screen.
`var counter` creates the one state instance that survives all redraws.
`kit.run` receives a pointer to it. The runtime calls `counter.handleKey`
when input arrives and `counter.view` when a frame is due. The developer
does not need a separate `App` wrapper for this case.

| Responsibility | Application | Screen | Component |
| --- | --- | --- | --- |
| Example | Tools | Counter | CounterRow |
| Lifetime | From startup until exit | Chosen by the parent, often as long as the app | State lives with its owner. The element lasts one frame. |
| Input | Routes events and handles app actions | Handles actions for this destination and its modal | Exposes operations or handles delegated events |
| Navigation | Owns the active route | Can request Back | Reports a local change or request |
| Visual scope | Chooses the active screen | Declares title, body, hints and layers | Describes one part of the body |
| View result in the sketch | `kit.Screen` | `kit.Screen` | `kit.Element` |
| Invoked by | `kit.run` | Its parent or directly by `kit.run` | The enclosing view |

The distinction is about ownership. A type can serve as both a screen and
the root application. A counter row can be placed in several screens because
it makes no decisions about the rest of the display.

### 6. Embedding Counter in Tools

**API sketch, unbuilt.** Tools has three destinations. The menu and the
screens each keep their own state. This is the complete module layout for
the proposed version. Pick one entry point for a build.

```text
src/
├── main.zig                     Tools entry point
├── counter_main.zig             Standalone entry point
├── app.zig                      Menu, routing and timer forwarding
├── components/
│   └── counter_row.zig          Reusable quantity
└── screens/
    ├── counter.zig              Single counter and reset question
    ├── inventory.zig            Two separately adjustable quantities
    └── stopwatch.zig            Start, pause and elapsed time
```

**`src/main.zig`**

```zig
//! Opens Tools with its own menu.
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;

pub fn main(init: std.process.Init) !void {
    var app: App = .{};
    try kit.run(init, &app);
}
```

The public `Counter` from example 4 is used unchanged. In Tools, the root
value is `App`. It chooses the active screen in the same way for input and
drawing. Its `view` returns the selected screen directly. No second title bar,
root column or layer is added.

**`src/app.zig`**

```zig
//! Tools selects a screen for each input event and each view.
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;
const Inventory = @import("screens/inventory.zig").Inventory;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;

pub const App = struct {
    const Route = enum { home, counter, inventory, stopwatch };
    const tools = [_]Route{ .counter, .inventory, .stopwatch };
    const keys = kit.Bindings(enum { up, down, open, quit }).init(.{
        .up = .repeatable(.up, "up"),
        .down = .repeatable(.down, "down"),
        .open = .press(.enter, "open"),
        .quit = .press(.esc, "quit"),
    });

    route: Route = .home,
    selected: usize = 0,
    counter: Counter = .{},
    inventory: Inventory = .{},
    stopwatch: Stopwatch = .{},

    fn homeKey(self: *App, event: kit.KeyEvent) kit.Action {
        switch (keys.match(event) orelse return .none) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, tools.len - 1),
            .open => self.route = tools[self.selected],
            .quit => return .quit,
        }
        return .none;
    }

    pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action {
        const action = switch (self.route) {
            .home => return self.homeKey(event),
            .counter => self.counter.handleKey(event),
            .inventory => self.inventory.handleKey(event),
            .stopwatch => self.stopwatch.handleKey(event),
        };
        if (action != .back) return action;
        self.route = .home;
        return .none;
    }

    pub fn tickInterval(self: *const App) ?u32 {
        return if (self.route == .stopwatch) self.stopwatch.tickInterval() else null;
    }

    pub fn tick(self: *App, elapsed_ms: u32) void {
        if (self.route == .stopwatch) self.stopwatch.tick(elapsed_ms);
    }

    fn homeView(self: *const App, b: kit.Builder) kit.Screen {
        var rows: [tools.len]kit.Element = undefined;
        for (tools, 0..) |tool, i| {
            rows[i] = b.text(@tagName(tool)).padding(.small).selected(self.selected == i);
        }
        return .{
            .title = "tools",
            .body = b.column(&rows).gap(.screen),
            .hints = keys.hints(),
        };
    }

    pub fn view(self: *const App, b: kit.Builder) kit.Screen {
        return switch (self.route) {
            .home => self.homeView(b),
            .counter => self.counter.view(b),
            .inventory => self.inventory.view(b),
            .stopwatch => self.stopwatch.view(b),
        };
    }
};
```

The menu creates a local array of element handles. Under the proposed
contract, `b.column(&rows)` consumes the handles during the call. It cannot
retain the address of this local array. The element data itself lives in the
frame. For these three fixed rows the menu uses a simple selection index.
For a scrolling menu the list state in the runnable example is more suitable.

**Agreed navigation contract, unbuilt.** The example uses the shared
`kit.Action` described in [A5](#a5-share-navigation-between-custom-and-standard-menus).
Tools handles only `.back` locally. An explicit `.quit` passes through to
the runtime. The reviewed [Action](kit/app.zig#L62) has no `.back` case yet.

| Where Esc is pressed | Who consumes it | Result |
| --- | --- | --- |
| Counter's reset question | Confirmation | Cancel the question. Keep the count. |
| Counter opened inside Tools | Counter returns Back, Tools consumes it | Show the Tools menu with Counter still selected. |
| Standalone Counter | Counter returns Back, runtime consumes it | End the app and return to the launcher. |
| Tools menu | Tools returns Quit | End the app and return to the launcher. |

Each event reaches one active destination. Opening Counter cannot immediately
activate Reset with the same event. The proposed press policy also rejects
a subsequent Enter repeat. Keeping `counter`, `inventory` and `stopwatch`
in `App` retains their state when switching destinations. For large screens,
measure the memory cost and choose explicitly which state to retain.

### 7. Reusing two counters on one screen

**API sketch, unbuilt.** The screen is called `Counter` and the reusable
component is called `CounterRow`. Both have a `view` method. Their result
types explain where the returned value can be used.

**`src/components/counter_row.zig`**

```zig
//! One labeled counter. Its parent owns selection and key bindings.
const kit = @import("kit");

pub const CounterRow = struct {
    label: []const u8,
    value: u16 = 0,

    pub fn increment(self: *CounterRow) void {
        self.value +|= 1;
    }

    pub fn decrement(self: *CounterRow) void {
        self.value -|= 1;
    }

    pub fn view(self: *const CounterRow, b: kit.Builder) kit.Element {
        return b.row(.{
            b.text(self.label).grow().ellipsis(),
            b.textf("{d}", .{self.value}),
        }).alignment(.center).gap(.medium).padding(.medium);
    }
};
```

The row exposes adjustment methods and returns a fresh element. Saturating
arithmetic keeps a quantity at zero or at the largest `u16` when adjusted
past either limit. A business rule imposing a smaller maximum would belong
in the quantity state. The label can shorten to leave room for the value.

**`src/screens/inventory.zig`**

```zig
//! One selection determines which quantity receives adjustments.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Inventory = struct {
    rows: [2]CounterRow = .{
        .{ .label = "Screws", .value = 12 },
        .{ .label = "Washers", .value = 7 },
    },
    selected: usize = 0,

    const keys = kit.Bindings(enum { up, down, less, more, back }).init(.{
        .up = .repeatable(.up, "up"),
        .down = .repeatable(.down, "down"),
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .back = .press(.esc, "back"),
    });

    pub fn handleKey(self: *Inventory, event: kit.KeyEvent) kit.Action {
        switch (keys.match(event) orelse return .none) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, self.rows.len - 1),
            .less => self.rows[self.selected].decrement(),
            .more => self.rows[self.selected].increment(),
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Inventory, b: kit.Builder) kit.Screen {
        return .{
            .title = "inventory",
            .body = b.column(.{
                self.rows[0].view(b).selected(self.selected == 0),
                self.rows[1].view(b).selected(self.selected == 1),
            }).gap(.screen),
            .hints = keys.hints(),
        };
    }
};
```

Inventory owns selection. Each row owns one value. The parent applies the
theme's selection treatment to the returned element. The same row in Counter
can omit this treatment. Changing which row receives a key has no effect on
the stored quantities.

**Layout sketch, unbuilt.** The marker identifies the selected row in this
diagram. The kit would use the theme's filled or framed selection style.

```text
inventory                        status
───────────────────────────────────────
▸ Screws                             12
  Washers                             7

───────────────────────────────────────
f up   x down   z -   c +   esc back
```

Starting with Screws selected, press C, X and Z. Screws becomes 13, focus
moves to Washers and Washers becomes 6. The separate Counter screen still
shows 7. Reusing the same component type shares its behavior. Sharing a
value as well would require both views to read the same state owned by their
parent.

### 8. Forwarding time to the active screen

**API sketch, unbuilt.** Stopwatch demonstrates an optional lifecycle
feature. The root is the only object registered with the runtime, so Tools
explicitly forwards the timer callbacks shown in example 6.

**`src/screens/stopwatch.zig`**

```zig
//! Time is accumulated only while the stopwatch runs.
const kit = @import("kit");

pub const Stopwatch = struct {
    elapsed_ms: u64 = 0,
    running: bool = false,

    const Keys = kit.Bindings(enum { toggle, back });

    fn bindings(self: *const Stopwatch) Keys {
        return .init(.{
            .toggle = .press(.enter, if (self.running) "pause" else "start"),
            .back = .press(.esc, "back"),
        });
    }

    pub fn handleKey(self: *Stopwatch, event: kit.KeyEvent) kit.Action {
        switch (self.bindings().match(event) orelse return .none) {
            .toggle => self.running = !self.running,
            .back => {
                self.running = false;
                return .back;
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const Stopwatch) ?u32 {
        return if (self.running) 100 else null;
    }

    pub fn tick(self: *Stopwatch, elapsed_ms: u32) void {
        if (self.running) self.elapsed_ms +|= elapsed_ms;
    }

    pub fn view(self: *const Stopwatch, b: kit.Builder) kit.Screen {
        return .{
            .title = "stopwatch",
            .body = b.textf("{d} ms", .{self.elapsed_ms}),
            .hints = self.bindings().hints(),
        };
    }
};
```

This example chooses to pause when the user leaves Stopwatch. Reopening it
restores the elapsed time. Start requests an update every 100 ms. The actual
elapsed time comes from `tick`, so a delayed update of 350 ms adds 350 ms.
Pause returns the interval to `null`. The changing hint comes from the same
binding that handles Enter. Here `hints()` must return a value safe to keep
through painting, since the local binding description is temporary.

The timer policy concerns navigation inside Tools. Whether a program should
keep working when another application comes to the foreground is a separate
application lifecycle decision.

### 9. Following one interaction through the modules

**How does pressing C change the visible number?** Suppose Tools has opened
Counter, the count is 7 and the reset question is closed.

1. The runtime passes the key to `App.handleKey`. The active route is
   `.counter`, so Tools delegates to its existing `self.counter`.
2. `Counter.handleKey` matches C to the increase action and calls
   `self.parts.increment()`. The stored value is now 8. No drawing occurs
   in either handler.
3. When the next frame is due, the runtime calls `App.view`. Tools delegates
   to `self.counter.view`. The counter calls `self.parts.view` to format
   the current value and construct a row.
4. In the current kit, `ui.add` places the row in the root column. In the
   sketch, `Counter.view` assigns the row to `Screen.body` and `App.view`
   returns that screen. In both cases the kit lays out and paints the frame.

Running Counter directly removes the two calls through `App`. The same
counter handles the key and builds the row. If two C presses arrive before
the next frame, that frame shows 9. A view can run more or less often than
the key handler, so incrementing inside `view` would give incorrect results.

**End-to-end walkthrough**

From a fresh Tools launch, use the following sequence. Each row continues
from the previous one. Release each key before the next press except where a
hold is specified.

| Input | State change | Next visible result |
| --- | --- | --- |
| Hold Enter on Counter, then release | Tools changes its route. Counter ignores activation repeats. | Parts shows 7 with no question open. |
| C, Ctrl+C | The row increments once. The modified shortcut is ignored. | Parts shows 8. |
| Enter, Esc | The dialog opens, then consumes Esc. | Parts still shows 8. |
| Esc, Enter | Tools returns to the menu, then reuses its Counter instance. | Parts still shows 8. |
| Enter, C, Enter | Move the dialog from Keep to Reset, then confirm. | Parts shows 0. |
| Esc, X, Enter | Tools opens Inventory. | Screws 12 and Washers 7 appear. |
| C, X, Z, Esc, Enter | Change each quantity and reopen Inventory. | Screws 13, Washers 6, Washers selected. |
| Esc, X, Enter, Enter | Open Stopwatch and start it. | Pause is available and ticks are requested. |
| Advance 350 ms, Esc, Enter | Accumulate the elapsed time, leave and reopen. | Stopwatch shows 350 ms and offers Start. |
| Esc, Esc | Return to the menu, then quit. | Control returns to the launcher. |

The [runnable examples](#runnable-counter-and-tools-examples) below implement
this interaction with the current kit. The proposed forms above illustrate
where the responsibilities could move. The difference is visible at the
call site in the result types, input policy, modal handling and hint generation.

## Runnable Counter and Tools examples

**Current API, tested with Zig 0.17.0.** This appendix contains a separate,
complete version of the same example for the existing kit. It uses
`view(self, ui) void`, `ui.add`, `kit.ListState`, `kit.TabsState` and the
current action types. It needs no changes to the kit or the catalogue.
Each expandable section contains one complete source file.

### Building either example

Use the build files from the [Zig template](templates/zig/build.zig) in a
fresh example project. Its build starts at `src/main.zig` and supplies the
`kit` module. The following file sets are alternatives. The original catalogue
sources are unnecessary for either build.

| Build | Entry point to use as `src/main.zig` | Additional source files from this appendix |
| --- | --- | --- |
| Standalone Counter | Contents of `counter_main.zig` | `navigation.zig`, `components/counter_row.zig`, `screens/counter.zig` |
| Tools | Contents of `main.zig` | `app.zig`, `navigation.zig`, `components/counter_row.zig`, all three files in `screens/`, and `examples_test.zig` |

With the reviewed CLI, run `./qubix new zig tools-demo` at the repository
root. After the [starter change](#a4-provide-one-complete-route-from-a-new-project-to-an-app)
ships, append `--catalogue` to reproduce the template used for these checks.
In `apps/tools-demo/src/`, replace the generated `main.zig` with the Tools
entry point and add the files in its row. Keep the generated build files.
Then run the following commands from the repository root.

```sh
cd apps/tools-demo
zig build
zig build test
cd ../..
./qubix run tools-demo
```

The template smoke test checks that the program runs and exits. The four
behavior tests check specific state transitions. The last command opens the
app in the emulator for the [walkthrough](#9-following-one-interaction-through-the-modules).
For standalone Counter, use the first row of the table in a separate project.
Its entry point only needs the template smoke test.

### Entry points and shared policy

Both entry points pass one persistent state instance to `kit.run`.
In Tools the test import is local to a test block. Production builds have no
dependency on the test harness.

<details>
<summary><code>src/counter_main.zig</code> · Open Counter directly</summary>

```zig
//! Opens the counter directly.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

</details>

<details>
<summary><code>src/main.zig</code> · Open Tools and register its tests</summary>

```zig
//! Opens Tools with its own menu.
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;

test {
    _ = @import("examples_test.zig");
}

pub fn main(init: std.process.Init) !void {
    var app: App = .{};
    try kit.run(init, &app);
}
```

</details>

The following helper applies to these screens, where letters are navigation
keys. It ignores unrelated shortcuts and prevents repeats of Enter and Esc.
It allows directional repeats. A text field must receive the raw events,
including releases, before a screen applies this filter. See B2.

<details>
<summary><code>src/navigation.zig</code> · Match unmodified navigation and fresh activation</summary>

```zig
//! Shared direction and activation policy for screens without text entry.
const kit = @import("kit");

pub fn navigation(event: kit.KeyEvent) ?kit.Nav {
    if (!event.down or event.ctrl or event.alt or event.shift or
        event.sym or event.function) return null;
    const key = kit.nav(event) orelse return null;
    if (event.repeat and (key == .enter or key == .back)) return null;
    return key;
}
```

</details>

### The component and its callers

The component returns an element. Each caller chooses the selected state.
The current list row already supplies theme-aware selection, a trailing
value and label fitting. The row formats its value into the frame before
returning. The caller owns the title, hints and final attachment.

<details>
<summary><code>src/components/counter_row.zig</code> · The reusable component</summary>

```zig
//! A labeled quantity that can appear in any screen.
const kit = @import("kit");

pub const CounterRow = struct {
    label: []const u8,
    value: u16 = 0,

    pub fn increment(self: *CounterRow) void {
        self.value +|= 1;
    }

    pub fn decrement(self: *CounterRow) void {
        self.value -|= 1;
    }

    pub fn view(self: *const CounterRow, ui: *kit.Ui, selected: bool) *kit.ui.Element {
        return ui.listRow(.{
            .label = self.label,
            .value = ui.print("{d}", .{self.value}),
        }, selected);
    }
};
```

</details>

Counter keeps its question in an optional tabs state. While it exists,
the question has exclusive use of the screen's keys. The order of
`answers` must agree with the check for index 1. The [new contract](#4-a-confirmation-with-one-owner)
removes that dependency. The code below retains it so the example works
with the reviewed kit.

<details>
<summary><code>src/screens/counter.zig</code> · Counter as a standalone or embedded screen</summary>

```zig
//! A single quantity with a reset confirmation.
const kit = @import("kit");
const navigation = @import("../navigation.zig").navigation;
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Counter = struct {
    parts: CounterRow = .{ .label = "Parts", .value = 7 },
    question: ?kit.TabsState = null,

    const answers = [_][]const u8{ "Keep", "Reset" };

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        const key = navigation(event) orelse return .none;
        if (self.question) |*choice| {
            switch (key) {
                .enter => {
                    if (choice.selected == 1) self.parts.value = 0;
                    self.question = null;
                },
                .back => self.question = null,
                else => _ = choice.handleKey(event, answers.len),
            }
            return .none;
        }

        switch (key) {
            .left => self.parts.decrement(),
            .right => self.parts.increment(),
            .enter => self.question = .{},
            .back => return .quit,
            else => {},
        }
        return .none;
    }

    pub fn view(self: *const Counter, ui: *kit.Ui) void {
        ui.title("parts");
        ui.add(self.parts.view(ui, false));
        if (self.question) |*choice| {
            ui.dialog("Reset the count?", &answers, choice);
            ui.hint("z/c", "move");
            ui.hint("ent", "choose");
            ui.hint("esc", "keep");
        } else {
            ui.hint("z/c", "-/+");
            ui.hint("ent", "reset");
            ui.hint("esc", "back");
        }
    }
};
```

</details>

Inventory stores two values in an array. It selects a row using F/X, delegates
Z/C to that row, and constructs fresh elements for both on every frame.

<details>
<summary><code>src/screens/inventory.zig</code> · Two rows with independent state</summary>

```zig
//! Two independent quantities, with one selected row.
const kit = @import("kit");
const navigation = @import("../navigation.zig").navigation;
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Inventory = struct {
    rows: [2]CounterRow = .{
        .{ .label = "Screws", .value = 12 },
        .{ .label = "Washers", .value = 7 },
    },
    selected: usize = 0,

    pub fn handleKey(self: *Inventory, event: kit.KeyEvent) kit.Action {
        switch (navigation(event) orelse return .none) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, self.rows.len - 1),
            .left => self.rows[self.selected].decrement(),
            .right => self.rows[self.selected].increment(),
            .back => return .quit,
            .enter => {},
        }
        return .none;
    }

    pub fn view(self: *const Inventory, ui: *kit.Ui) void {
        ui.title("inventory");
        ui.hint("f/x", "select");
        ui.hint("z/c", "-/+");
        ui.hint("esc", "back");
        for (&self.rows, 0..) |*row, index| {
            ui.add(row.view(ui, index == self.selected));
        }
    }
};
```

</details>

<details>
<summary><code>src/screens/stopwatch.zig</code> · A timed screen with no ticks while paused</summary>

```zig
//! A stopwatch that pauses when its screen closes.
const kit = @import("kit");
const navigation = @import("../navigation.zig").navigation;

pub const Stopwatch = struct {
    elapsed_ms: u64 = 0,
    running: bool = false,

    pub fn handleKey(self: *Stopwatch, event: kit.KeyEvent) kit.Action {
        switch (navigation(event) orelse return .none) {
            .enter => self.running = !self.running,
            .back => {
                self.running = false;
                return .quit;
            },
            else => {},
        }
        return .none;
    }

    pub fn tickInterval(self: *const Stopwatch) ?u32 {
        return if (self.running) 100 else null;
    }

    pub fn tick(self: *Stopwatch, elapsed_ms: u32) void {
        if (self.running) self.elapsed_ms +|= elapsed_ms;
    }

    pub fn view(self: *const Stopwatch, ui: *kit.Ui) void {
        ui.title("stopwatch");
        ui.hint("ent", if (self.running) "pause" else "start");
        ui.hint("esc", "back");
        ui.add(ui.textf("{d} ms", .{self.elapsed_ms}));
    }
};
```

</details>

### The parent application

In the current API each of these three children uses `.quit` to mean leaving
its screen. Tools translates this to a menu return. That convention would
be ambiguous for a child that needs to end the entire app. Example 6 shows
the agreed change to the shared action type. This runnable version keeps
the original convention so it builds against the reviewed kit.

<details>
<summary><code>src/app.zig</code> · Menu, event routing, drawing and timers</summary>

```zig
//! Tools owns the menu, destinations and timer forwarding.
const kit = @import("kit");
const navigation = @import("navigation.zig").navigation;
const Counter = @import("screens/counter.zig").Counter;
const Inventory = @import("screens/inventory.zig").Inventory;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;

pub const App = struct {
    const Route = enum { home, counter, inventory, stopwatch };
    const tools = [_]Route{ .counter, .inventory, .stopwatch };

    route: Route = .home,
    menu: kit.ListState = .{},
    counter: Counter = .{},
    inventory: Inventory = .{},
    stopwatch: Stopwatch = .{},

    fn homeKey(self: *App, event: kit.KeyEvent) kit.Action {
        _ = navigation(event) orelse return .none;
        switch (self.menu.handleKey(event, tools.len) orelse return .none) {
            .select => {},
            .confirm => |index| self.route = tools[index],
            .cancel => return .quit,
        }
        return .none;
    }

    pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action {
        const action = switch (self.route) {
            .home => return self.homeKey(event),
            .counter => self.counter.handleKey(event),
            .inventory => self.inventory.handleKey(event),
            .stopwatch => self.stopwatch.handleKey(event),
        };
        // These three tools use quit to mean leaving their own screen.
        if (action != .quit) return action;
        self.route = .home;
        return .none;
    }

    pub fn tickInterval(self: *const App) ?u32 {
        return if (self.route == .stopwatch) self.stopwatch.tickInterval() else null;
    }

    pub fn tick(self: *App, elapsed_ms: u32) void {
        if (self.route == .stopwatch) self.stopwatch.tick(elapsed_ms);
    }

    pub fn view(self: *const App, ui: *kit.Ui) void {
        switch (self.route) {
            .home => {
                var labels: [tools.len][]const u8 = undefined;
                for (tools, 0..) |tool, i| labels[i] = @tagName(tool);
                ui.title("tools");
                ui.hint("f/x", "select");
                ui.hint("ent", "open");
                ui.hint("esc", "quit");
                ui.add(ui.list(&self.menu, &labels, .{}));
            },
            .counter => self.counter.view(ui),
            .inventory => self.inventory.view(ui),
            .stopwatch => self.stopwatch.view(ui),
        }
    }
};
```

</details>

### Behavior tests

The tests use the kit's event parser. Ordinary taps include a release, and
the repeat tests send a second event before release. These checks require no
display or previous call to `view`. They cover the distinction between exiting
and returning, protection against repeats, independence of the rows, and
the stop and resume policy.

<details>
<summary><code>src/examples_test.zig</code> · Four checks for the current implementation</summary>

```zig
//! Behavior checks that do not depend on a frame between key events.
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;
const Counter = @import("screens/counter.zig").Counter;
const expect = std.testing.expect;

fn send(app: anytype, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return app.handleKey(event.key);
}

fn tap(app: anytype, comptime key: []const u8) !void {
    try expect(try send(app, "key down " ++ key) == .none);
    try expect(try send(app, "key up " ++ key) == .none);
}

test "the standalone counter quits on a fresh Esc" {
    var counter: Counter = .{};
    try tap(&counter, "c");
    try expect(counter.parts.value == 8);
    try expect(try send(&counter, "key down esc") == .quit);
}

test "a repeat cannot cross a screen or confirmation boundary" {
    var app: App = .{};
    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(app.route == .counter and app.counter.question == null);

    try tap(&app, "c");
    try tap(&app, "ctrl+c");
    try expect(app.counter.parts.value == 8);
    try tap(&app, "enter");
    try tap(&app, "esc");
    try expect(app.route == .counter and app.counter.question == null);
    try tap(&app, "esc");
    try expect(app.route == .home);
    try tap(&app, "enter");
    try expect(app.counter.parts.value == 8);

    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(app.counter.question != null and app.counter.parts.value == 8);
    try tap(&app, "c");
    try tap(&app, "enter");
    try expect(app.counter.question == null and app.counter.parts.value == 0);
}

test "two rows and the menu retain their own selections" {
    var app: App = .{};
    try tap(&app, "x");
    try tap(&app, "enter");
    try tap(&app, "c");
    try tap(&app, "x");
    try tap(&app, "z");
    try tap(&app, "esc");
    try expect(app.menu.selected == 1);
    try tap(&app, "enter");
    try expect(app.route == .inventory and app.inventory.selected == 1);
    try expect(app.inventory.rows[0].value == 13);
    try expect(app.inventory.rows[1].value == 6);
    try expect(app.counter.parts.value == 7);
}

test "the stopwatch pauses on leaving and retains its elapsed time" {
    var app: App = .{};
    try tap(&app, "x");
    try tap(&app, "x");
    try tap(&app, "enter");
    try tap(&app, "enter");
    try expect(app.tickInterval() == 100);
    app.tick(350);
    try tap(&app, "esc");
    try expect(app.tickInterval() == null);
    app.tick(500);
    try tap(&app, "enter");
    try expect(!app.stopwatch.running and app.stopwatch.elapsed_ms == 350);
    try tap(&app, "esc");
    try expect(try send(&app, "key down esc") == .quit);
}
```

</details>

### Comparison for the design review

| Decision | Current working example | Proposed examples 4–9 |
| --- | --- | --- |
| Run a single screen | Pass `&counter` directly to `kit.run`. | Preserve this entry point. |
| Return to the previous screen | Tools interprets a child's `.quit` by convention. | A child can return `.back` and reserve `.quit` for the whole application. |
| Decide where a row appears | The screen calls `ui.add` with the element. | The element appears explicitly in `Screen.body`. |
| Keep hints accurate | Each screen separately declares hints and handles keys. | Active bindings generate hints by default. An app can override how they appear. |
| Protect a reset | The app filters repeats, tracks an answer index and switches hints. | The confirmation owns activation policy, modal hints and named outcomes. |
| Share a counter value | Its parent owns a state instance and passes it to the view. | Preserve explicit state ownership and one-frame element lifetimes. |

The runnable implementation is a baseline for evaluating the proposal.
A useful design test is whether a developer can reproduce the same behavior
with fewer implicit conventions and explain each state transition.

## Rust and OCaml examples

**Current bindings, tested on the host.** Both versions run the
[Counter and Tools walkthrough](#9-following-one-interaction-through-the-modules).
Each has one startup module, a reusable Counter screen and a parent that
can embed it. The parent keeps Inventory and Stopwatch inline to show how
a small app can mix local views with an imported screen. The
[proposed APIs](#proposed-rust-and-ocaml-interfaces) follow the runnable code.

| Question | Rust | OCaml |
| --- | --- | --- |
| What does the app start with? | A `Root` type with a default value | A call to `Page.mount` with one page |
| Where is the persistent state? | Fields on a struct owned by the root | A record captured by the page's functions |
| How does Tools reuse Counter? | `self.counter.view(ui)` | `state.counter.view ()` |
| How does Inventory reuse a row? | `ui.add(row.view(ui, i == self.selected))` | `add (Counter.Row.view ~selected:(i = state.selected) row)` |
| How is the frame lifetime expressed? | `Element<'f>` is tied to the frame | Calls use the current frame implicitly. Keep elements inside the view. |
| How does a child leave? | `Reply::Back` | `Page.Back` |

**What belongs to the examples.** The Rust trait, OCaml page record and
three replies are small adapters defined in these listings. Both bindings
already support `use_view`. The [C bridge](kit/c_app.zig#L1174) still
receives a boolean from the root key handler. A parent has to consume a
child's Back before that conversion. This lets a child request either Back
or Quit with the current bridge. These local adapters illustrate the
current bindings. The [agreed design](#a5-share-navigation-between-custom-and-standard-menus)
gives screens and roots a shared action type. The conversion to the bridge's
boolean will move into the [binding's registration helper](#f1-give-each-language-an-idiomatic-way-to-run-the-same-app).

**How to try them with the reviewed CLI.** Start with fresh template projects. Use the file lists
below to replace each entry point and add the modules. Keep the generated
binding files and build configuration. The expandable sections contain
complete files except for the explicitly marked OCaml test addition.

```sh
./qubix new rust rust-tools
./qubix new ocaml ml-tools
```

After the [starter change](#a4-provide-one-complete-route-from-a-new-project-to-an-app)
ships, append `--catalogue` to both creation commands to reproduce this
setup. The OCaml test addition uses `key`, `typed` and `check` from
[`test/test_catalogue.ml`](templates/ocaml/test/test_catalogue.ml#L13).

After copying the examples, run the following from the repository root.
The first two lines build and test the host programs. The last two commands
open the examples in the emulator, one at a time.

```sh
(cd apps/rust-tools && zig build && zig build test)
(cd apps/ml-tools && zig build && zig build test)
./qubix run rust-tools
./qubix run ml-tools
```

### Rust with the current binding

**Start with the root selection in `src/lib.rs`.** For Tools, use the three
files below as written. For standalone Counter, use `lib.rs` and
`counter.rs`, omit `mod tools;` and replace `use tools::Tools as Root;`
with the following import.

```rust
use counter::Counter as Root;
```

The [Rust template](templates/rust/Cargo.toml) produces a static library.
The kit supplies the executable entry point. The `Page` trait gives the
root and an embedded screen the same operations. Only the startup module
needs to know how Rust state is stored between calls from C. Its default
timer methods let Counter omit both timer callbacks.

<details>
<summary><code>src/lib.rs</code> · Replace the template entry point and select the root</summary>

```rust
//! Connect the chosen root to the five callbacks expected by Qubix.
mod counter;
pub mod qubix;
mod tools;

use qubix::{Context, Key, Nav, RawCanvas, Ui};
use std::cell::RefCell;
use tools::Tools as Root;

#[derive(Debug, PartialEq, Eq)]
pub enum Reply {
    Stay,
    Back,
    Quit,
}

trait Page {
    fn handle_key(&mut self, key: &Key) -> Reply;
    fn view(&self, ui: &Ui<'_>);
    fn tick_interval(&self) -> Option<u16> {
        None
    }
    fn tick(&mut self, _ms: u32) {}
}

// Only screens without text input opt into this policy.
fn navigation(key: &Key) -> Option<Nav> {
    if !key.down || key.ctrl || key.alt || key.shift || key.function || key.sym {
        return None;
    }
    match qubix::nav(key)? {
        Nav::Enter | Nav::Back if key.repeat => None,
        direction => Some(direction),
    }
}

thread_local! {
    static APP: RefCell<Root> = RefCell::new(Root::default());
}

#[no_mangle]
pub extern "C" fn qubix_app_start() {
    qubix::use_view(|ui| APP.with_borrow(|app| app.view(ui)));
}

#[no_mangle]
pub extern "C" fn qubix_app_handle_key(key: Key) -> bool {
    APP.with_borrow_mut(|app| matches!(app.handle_key(&key), Reply::Back | Reply::Quit))
}

// The bridge links this symbol even when use_view supplies every frame.
#[no_mangle]
pub extern "C" fn qubix_app_render(_: *mut RawCanvas, _: *const Context) {}

#[no_mangle]
pub extern "C" fn qubix_app_tick_interval() -> i32 {
    APP.with_borrow(|app| app.tick_interval().map_or(-1, i32::from))
}

#[no_mangle]
pub extern "C" fn qubix_app_tick(ms: u32) {
    APP.with_borrow_mut(|app| app.tick(ms));
}
```

</details>

**Read the two view signatures together.** `Counter::view` is responsible
for the title, hints, row and optional question. `Row::view` returns
`Element<'f>`. The lifetime `'f` tells the compiler which frame can use that
element. The formatted number can be local because the bridge copies the
text during [row creation](kit/c_app.zig#L899). The borrow of `self`
does not need to last as long as the frame.

<details>
<summary><code>src/counter.rs</code> · Add the reusable row, Counter and a confirmation test</summary>

```rust
//! A reusable quantity and a screen that can confirm a reset.
use crate::qubix::{Element, Key, ListItem, Nav, TabsState, Ui};
use crate::{navigation, Page, Reply};

pub struct Row {
    label: &'static str,
    pub value: u16,
}

impl Row {
    pub fn new(label: &'static str, value: u16) -> Self {
        Self { label, value }
    }

    pub fn adjust(&mut self, nav: Nav) {
        match nav {
            Nav::Left => self.value = self.value.saturating_sub(1),
            Nav::Right => self.value = self.value.saturating_add(1),
            _ => {}
        }
    }

    pub fn view<'f>(&self, ui: &Ui<'f>, selected: bool) -> Element<'f> {
        let value = ui.print(format_args!("{}", self.value));
        let item = ListItem { label: self.label, value: Some(value.as_str()), ..ListItem::default() };
        ui.list_row(item, selected)
    }
}

pub struct Counter {
    parts: Row,
    question: Option<TabsState>,
}

impl Default for Counter {
    fn default() -> Self {
        Self { parts: Row::new("Parts", 7), question: None }
    }
}

const ANSWERS: [&str; 2] = ["Keep", "Reset"];

impl Page for Counter {
    fn handle_key(&mut self, key: &Key) -> Reply {
        let Some(nav) = navigation(key) else { return Reply::Stay };
        if let Some(choice) = &mut self.question {
            match nav {
                Nav::Enter => {
                    if choice.selected == 1 {
                        self.parts.value = 0;
                    }
                    self.question = None;
                }
                Nav::Back => self.question = None,
                _ => {
                    choice.handle_key(key, ANSWERS.len());
                }
            }
            return Reply::Stay;
        }
        match nav {
            Nav::Back => return Reply::Back,
            Nav::Enter => self.question = Some(TabsState::new()),
            _ => self.parts.adjust(nav),
        }
        Reply::Stay
    }

    fn view(&self, ui: &Ui<'_>) {
        ui.title("parts");
        ui.add(self.parts.view(ui, false));
        if let Some(choice) = &self.question {
            ui.dialog("Reset the count?", &ANSWERS, choice);
            ui.hint("z/c", "move");
            ui.hint("ent", "choose");
            ui.hint("esc", "keep");
        } else {
            ui.hint("z/c", "-/+");
            ui.hint("ent", "reset");
            ui.hint("esc", "back");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::qubix::key;

    #[test]
    fn cancel_keeps_the_count_and_confirm_resets_it() {
        let mut screen = Counter::default();
        let enter = Key::named(key::ENTER);
        let esc = Key::named(key::ESC);
        let c = Key::typed('c');
        screen.handle_key(&c);
        screen.handle_key(&Key { ctrl: true, ..c });
        screen.handle_key(&enter);
        screen.handle_key(&Key { repeat: true, ..enter });
        assert_eq!(screen.handle_key(&esc), Reply::Stay);
        assert_eq!(screen.parts.value, 8);
        for key in [enter, c, enter] {
            screen.handle_key(&key);
        }
        assert_eq!(screen.parts.value, 0);
        assert_eq!(screen.handle_key(&esc), Reply::Back);
    }
}
```

</details>

**Follow a Back request.** While a question is open, Counter dismisses it
and returns `Stay`. A second Esc returns `Back`. Tools restores its menu and
returns `Stay`. The same `Back` from a standalone Counter reaches the root
callback and exits. The tests exercise these transitions without drawing.

<details>
<summary><code>src/tools.rs</code> · Add the menu, Inventory, Stopwatch and a routing test</summary>

```rust
//! A menu that retains the three destinations between visits.
use crate::counter::{Counter, Row};
use crate::qubix::{Key, ListEvent, ListOptions, ListState, Nav, Ui};
use crate::{navigation, Page, Reply};

#[derive(Clone, Copy, PartialEq)]
enum Route {
    Home,
    Counter,
    Inventory,
    Stopwatch,
}

const DESTINATIONS: [(Route, &str); 3] =
    [(Route::Counter, "counter"), (Route::Inventory, "inventory"), (Route::Stopwatch, "stopwatch")];

pub struct Tools {
    route: Route,
    menu: ListState,
    counter: Counter,
    rows: [Row; 2],
    selected: usize,
    running: bool,
    elapsed_ms: u64,
}

impl Default for Tools {
    fn default() -> Self {
        Self {
            route: Route::Home,
            menu: ListState::new(),
            counter: Counter::default(),
            rows: [Row::new("Screws", 12), Row::new("Washers", 7)],
            selected: 0,
            running: false,
            elapsed_ms: 0,
        }
    }
}

impl Page for Tools {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if self.route == Route::Counter {
            return match self.counter.handle_key(key) {
                Reply::Back => {
                    self.route = Route::Home;
                    Reply::Stay
                }
                other => other,
            };
        }
        let Some(nav) = navigation(key) else { return Reply::Stay };
        match (self.route, nav) {
            (Route::Home, _) => match self.menu.handle_key(key, DESTINATIONS.len()) {
                Some(ListEvent::Confirm(i)) => self.route = DESTINATIONS[i].0,
                Some(ListEvent::Cancel) => return Reply::Quit,
                _ => {}
            },
            (_, Nav::Back) => {
                self.running = false;
                self.route = Route::Home;
            }
            (Route::Inventory, Nav::Up) => self.selected = self.selected.saturating_sub(1),
            (Route::Inventory, Nav::Down) => self.selected = (self.selected + 1).min(self.rows.len() - 1),
            (Route::Inventory, _) => self.rows[self.selected].adjust(nav),
            (Route::Stopwatch, Nav::Enter) => self.running = !self.running,
            _ => {}
        }
        Reply::Stay
    }

    fn tick_interval(&self) -> Option<u16> {
        (self.route == Route::Stopwatch && self.running).then_some(100)
    }

    fn tick(&mut self, ms: u32) {
        if self.tick_interval().is_some() {
            self.elapsed_ms = self.elapsed_ms.saturating_add(u64::from(ms));
        }
    }

    fn view(&self, ui: &Ui<'_>) {
        match self.route {
            Route::Home => {
                ui.title("tools");
                ui.hint("f/x", "select");
                ui.hint("ent", "open");
                ui.hint("esc", "quit");
                ui.add(ui.list(&self.menu, &DESTINATIONS.map(|(_, label)| label), ListOptions::default()));
            }
            Route::Counter => self.counter.view(ui),
            Route::Inventory => {
                ui.title("inventory");
                ui.hint("f/x", "select");
                ui.hint("z/c", "-/+");
                ui.hint("esc", "back");
                for (i, row) in self.rows.iter().enumerate() {
                    ui.add(row.view(ui, i == self.selected));
                }
            }
            Route::Stopwatch => {
                ui.title("stopwatch");
                ui.hint("ent", if self.running { "pause" } else { "start" });
                ui.hint("esc", "back");
                ui.add(ui.textf(format_args!("{} ms", self.elapsed_ms)));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::qubix::key;

    #[test]
    fn returning_keeps_selection_and_stops_the_timer() {
        let mut app = Tools::default();
        let enter = Key::named(key::ENTER);
        let esc = Key::named(key::ESC);
        let down = Key::typed('x');
        for k in [enter, Key { repeat: true, ..enter }, esc, down, enter, Key::typed('c'), down, Key::typed('z'), esc] {
            assert_eq!(app.handle_key(&k), Reply::Stay);
        }
        assert_eq!((app.menu.selected, app.selected, app.rows[0].value, app.rows[1].value), (1, 1, 13, 6));
        for k in [down, enter, enter] {
            app.handle_key(&k);
        }
        assert_eq!(app.tick_interval(), Some(100));
        app.tick(350);
        app.handle_key(&esc);
        app.tick(500);
        app.handle_key(&enter);
        assert_eq!((app.tick_interval(), app.elapsed_ms), (None, 350));
        assert_eq!(app.handle_key(&esc), Reply::Stay);
        assert_eq!(app.handle_key(&esc), Reply::Quit);
    }
}
```

</details>

**What this still costs.** The registered [Rust view](templates/rust/src/qubix.rs#L1885)
is a function pointer. It cannot capture a local variable. The example
stores the root in thread-local storage, borrows it during each callback and
exports a render symbol required by the linker. That empty fallback only
works here because the startup callback always registers a view. The Rust
binding will own this setup. If it retains this storage strategy, document
that callbacks must run on the same thread without calling back into the
borrowed app. The example uses `u16` for timer intervals so conversion to
the bridge's signed integer is lossless. A public adapter should support
the full valid range and check conversions.

### OCaml with the current binding

**Start with `src/app.ml`.** For Tools, use the four source files below and
append the test block. For standalone Counter, keep `page.ml` and
`counter.ml` and use the following as `src/app.ml`. Omit the Tools file and
its combined test block in that case.

```ocaml
(* Register Counter as the application root. *)
open Catalogue_app

let () = Page.mount (Counter.page (Counter.create ()))
```

`Catalogue_app` is the [Dune library name](templates/ocaml/src/dune).
The [C stubs](templates/ocaml/src/qubix_stubs.c#L43) start OCaml and invoke
the registered functions. `Counter.create ()` allocates a fresh model.
`Counter.page` returns functions that close over that model. Calling
`create` twice yields independent counters, even in the same application.

<details>
<summary><code>src/app.ml</code> · Replace the template entry point to open Tools</summary>

```ocaml
(* Register Tools as the application root. *)
open Catalogue_app

let () = Page.mount (Tools.page (Tools.create ()))
```

</details>

<details>
<summary><code>src/page.ml</code> · Add the page contract and register the root callbacks</summary>

```ocaml
(* A page supplies its behavior and leaves registration to the root. *)
type reply = Stay | Back | Quit

type t = {
  handle_key : Qubix.key -> reply;
  view : unit -> unit;
  tick_interval : unit -> int option;
  tick : int -> unit;
}

let make ?(tick_interval = fun () -> None) ?(tick = fun _ -> ()) ~handle_key ~view () =
  { handle_key; view; tick_interval; tick }

(* Only screens without text entry use letters for navigation. *)
let navigation (key : Qubix.key) =
  if not key.down || key.ctrl || key.alt || key.shift || key.fn || key.sym then None
  else
    match Qubix.nav key with
    | Some (Enter | Back) when key.repeat -> None
    | nav -> nav

let mount page =
  Qubix.Ui.use_view page.view;
  Callback.register "qubix_handle_key" (fun key ->
      match page.handle_key key with Stay -> false | Back | Quit -> true);
  Callback.register "qubix_tick_interval" (fun () ->
      Option.value (page.tick_interval ()) ~default:(-1));
  Callback.register "qubix_tick" page.tick
```

</details>

**Keep the state name unambiguous.** In the row helper, a local
`let open Qubix.Ui in` brought the kit's `row` constructor into scope and
hid the function's `row` argument. The compiler reported that `row` had type
`unit -> element` where a record was expected. Qualifying `Qubix.Ui.item`
and `Qubix.Ui.list_row` keeps the argument visible. The larger screen can
still use a local open where the names are distinct.

<details>
<summary><code>src/counter.ml</code> · Add the quantity module, its model and the Counter page</summary>

```ocaml
(* A reusable quantity and a screen that confirms a reset. *)
module Row = struct
  type t = { label : string; mutable value : int }

  let make label value = { label; value }

  let adjust row = function
    | Qubix.Left -> row.value <- max 0 (row.value - 1)
    | Qubix.Right -> row.value <- min 65535 (row.value + 1)
    | _ -> ()

  let view ?(selected = false) row =
    Qubix.Ui.item row.label ~value:(string_of_int row.value)
    |> Qubix.Ui.list_row ~selected
end

type t = { parts : Row.t; mutable question : Qubix.Tabs_state.t option }

let create () = { parts = Row.make "Parts" 7; question = None }
let answers = [| "Keep"; "Reset" |]

let handle_key state key : Page.reply =
  match (state.question, Page.navigation key) with
  | _, None -> Stay
  | Some choice, Some Enter ->
      if choice.selected = 1 then state.parts.value <- 0;
      state.question <- None;
      Stay
  | Some _, Some Back ->
      state.question <- None;
      Stay
  | Some choice, Some _ ->
      ignore (Qubix.Tabs_state.handle_key choice key (Array.length answers));
      Stay
  | None, Some Back -> Back
  | None, Some Enter ->
      state.question <- Some (Qubix.Tabs_state.make ());
      Stay
  | None, Some nav ->
      Row.adjust state.parts nav;
      Stay

let view state () =
  let open Qubix.Ui in
  title "parts";
  add (Row.view state.parts);
  match state.question with
  | Some choice ->
      dialog "Reset the count?" answers choice;
      hints [ ("z/c", "move"); ("ent", "choose"); ("esc", "keep") ]
  | None -> hints [ ("z/c", "-/+"); ("ent", "reset"); ("esc", "back") ]

let page state = Page.make ~handle_key:(handle_key state) ~view:(view state) ()
```

</details>

**Follow the lifetime of the child.** Tools calls `Counter.create ()` in
its own constructor. Reopening Counter invokes the same page's functions.
Moving that allocation inside `view` would reset the count on every frame.
Inventory uses two row records and applies selection when building the view.

<details>
<summary><code>src/tools.ml</code> · Add the menu, Inventory and the pausing stopwatch</summary>

```ocaml
(* A menu that keeps a counter, two inventory rows and a stopwatch. *)
type route = Home | Parts | Inventory | Stopwatch

let destinations =
  [| (Parts, "counter"); (Inventory, "inventory"); (Stopwatch, "stopwatch") |]

let labels = Array.map snd destinations

type t = {
  mutable route : route;
  menu : Qubix.List_state.t;
  counter : Page.t;
  rows : Counter.Row.t array;
  mutable selected : int;
  mutable running : bool;
  mutable elapsed_ms : int;
}

let create () =
  {
    route = Home;
    menu = Qubix.List_state.make ();
    counter = Counter.page (Counter.create ());
    rows = [| Counter.Row.make "Screws" 12; Counter.Row.make "Washers" 7 |];
    selected = 0;
    running = false;
    elapsed_ms = 0;
  }

let handle_key state key : Page.reply =
  match state.route with
  | Parts ->
      (match state.counter.handle_key key with
      | Back ->
          state.route <- Home;
          Stay
      | reply -> reply)
  | route ->
      match (route, Page.navigation key) with
      | _, None -> Stay
      | Home, Some _ ->
          (match Qubix.List_state.handle_key state.menu key (Array.length destinations) with
          | Some (Confirm index) ->
              state.route <- fst destinations.(index);
              Stay
          | Some Cancel -> Quit
          | _ -> Stay)
      | _, Some Back ->
          state.running <- false;
          state.route <- Home;
          Stay
      | Inventory, Some nav ->
          (match nav with
          | Up -> state.selected <- max 0 (state.selected - 1)
          | Down -> state.selected <- min (Array.length state.rows - 1) (state.selected + 1)
          | _ -> Counter.Row.adjust state.rows.(state.selected) nav);
          Stay
      | Stopwatch, Some Enter ->
          state.running <- not state.running;
          Stay
      | _ -> Stay

let tick_interval state () =
  if state.route = Stopwatch && state.running then Some 100 else None

let tick state ms =
  if Option.is_some (tick_interval state ()) then
    state.elapsed_ms <- state.elapsed_ms + min ms (max_int - state.elapsed_ms)

let view state () =
  let open Qubix.Ui in
  match state.route with
  | Home ->
      title "tools";
      hints [ ("f/x", "select"); ("ent", "open"); ("esc", "quit") ];
      add (list state.menu labels)
  | Parts -> state.counter.view ()
  | Inventory ->
      title "inventory";
      hints [ ("f/x", "select"); ("z/c", "-/+"); ("esc", "back") ];
      Array.iteri
        (fun i row -> add (Counter.Row.view ~selected:(i = state.selected) row))
        state.rows
  | Stopwatch ->
      title "stopwatch";
      hints [ ("ent", if state.running then "pause" else "start"); ("esc", "back") ];
      add (text (Printf.sprintf "%d ms" state.elapsed_ms))

let page state =
  Page.make ~handle_key:(handle_key state) ~view:(view state)
    ~tick_interval:(tick_interval state) ~tick:(tick state) ()
```

</details>

The following block uses `key`, `typed` and `check` from the
[existing template tests](templates/ocaml/test/test_catalogue.ml#L13).
Append it at the end so the original checks continue to run. The Dune
test uses stand-ins for the kit. The headless comparison below also runs
the linked programs through the actual bridge.

<details>
<summary><code>test/test_catalogue.ml</code> · Append this block for Tools only</summary>

```ocaml
(* Screen-level checks using this template's key, typed and check helpers. *)
let () =
  let enter = key Qubix.Key.enter and esc = key Qubix.Key.esc in
  let c = typed 'c' and x = typed 'x' in
  let state = Counter.create () in
  let counter = Counter.page state in
  let send key = check "counter stays open" (counter.handle_key key = Stay) in
  List.iter send [ c; { c with ctrl = true }; enter; { enter with repeat = true }; esc ];
  check "cancel preserves the count" (state.parts.value = 8 && state.question = None);
  List.iter send [ enter; c; enter ];
  check "confirmed reset" (state.parts.value = 0 && counter.handle_key esc = Back);
  let tools = Tools.create () in
  let app = Tools.page tools in
  let send key = check "app stays open" (app.handle_key key = Stay) in
  List.iter send [ enter; { enter with repeat = true }; esc; x; enter; c; x; typed 'z'; esc ];
  check "retained selection" (tools.menu.selected = 1 && tools.selected = 1);
  check "independent rows" (tools.rows.(0).value = 13 && tools.rows.(1).value = 6);
  List.iter send [ x; enter; enter ];
  check "timer active" (app.tick_interval () = Some 100);
  app.tick 350;
  send esc;
  app.tick 500;
  send enter;
  check "timer paused" (app.tick_interval () = None && tools.elapsed_ms = 350);
  send esc;
  check "quit from menu" (app.handle_key esc = Quit)
```

</details>

**What this still costs.** The page record keeps callback names out of each
screen. Registration still depends on strings that must match the C stubs.
The [binding](templates/ocaml/src/qubix.ml#L450) also exposes frame operations
through a shared module. An OCaml function returning `unit` gives little
indication of whether it adds a child, changes the title or opens a dialog.
The agreed change moves registration into the OCaml binding and makes
the screen result explicit.

### Comparing behavior across languages

The same inputs were sent to the linked Zig, Rust and OCaml programs with
a manual clock. For each case, the comparison checked every framebuffer
byte and the requested timer interval. All three programs agreed for 28
input sequences in both themes at 1×, 2×, 3× and 4×, giving 224 comparisons
of the three programs. The following cases are useful for manual review.

| Start | Input | Observable result |
| --- | --- | --- |
| Standalone Counter | C, Ctrl+C, Enter, Esc | Count is 8. The question closes and the screen stays open. |
| Tools menu | Hold Enter on Counter, release, then press Enter | The first press opens Counter. The fresh press opens the question with Keep selected. |
| Inventory | C, X, Z, Esc, Enter | Screws shows 13. Washers shows 6 and remains selected. |
| Stopwatch | Enter, advance 350 ms, Esc, advance 500 ms, Enter | The elapsed time is 350 ms and no new tick is requested. |

These comparisons measure agreement for the tested interactions. The
state assertions separately check what the actions mean. For example, two
programs could show the same paused frame while only one continues to
request ticks.

## Proposed Rust and OCaml interfaces

**API sketches, unbuilt.** Both sketches keep the same Counter behavior.
They illustrate the [agreed split between startup and screen code](#a4-provide-one-complete-route-from-a-new-project-to-an-app).
Use the [shared binding](#f2-define-the-compatibility-boundary-for-c-and-copied-wrappers)
from the chosen kit. The Rust example imports the `qubix` dependency.
The OCaml example uses its `Qubix` module. Treat these signatures as the
target when implementing and testing the examples.

### Rust proposal

The [current Rust example](#rust-with-the-current-binding) already separates
a row from a screen. A binding-owned `Page` trait could also express the
difference in their return types. The visible structure of Counter would
then fit in a single method.

```rust
fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
    Screen::new("parts", self.parts.view(b))
        .hints(KEYS.hints())
        .modal(self.question.as_ref().map(|dialog| b.dialog(dialog)))
}
```

The proposed `qubix::app!(Counter)` macro would generate the five exported
callbacks once in the root library. A Tools app would import Counter, store
an instance and use `qubix::app!(Tools)` in its place. The parent returns
`self.counter.view(b)` for that route. The macro belongs at the app entry
point. Putting it inside a reusable screen module would export duplicate
symbols when composing screens.

**`src/lib.rs`** selects the root.

```rust
//! Register the root screen with the runtime.
mod counter;

use counter::Counter;

qubix::app!(Counter);
```

<details>
<summary><code>src/counter.rs</code> · Rust screen sketch with bindings and named dialog outcomes</summary>

```rust
//! Counter state, input handling and screen content.
use qubix::{
    Action, Binding, Bindings, Builder, Choice, Confirmation, Element, Key, Nav, Outcome, Page,
    Screen,
};

struct Row {
    label: &'static str,
    value: u16,
}

impl Row {
    fn view<'f>(&self, b: &Builder<'f>) -> Element<'f> {
        b.list_row(self.label, format_args!("{}", self.value))
    }
}

pub(crate) struct Counter {
    parts: Row,
    question: Option<Confirmation>,
}

impl Default for Counter {
    fn default() -> Self {
        Self {
            parts: Row {
                label: "Parts",
                value: 7,
            },
            question: None,
        }
    }
}

#[derive(Clone, Copy)]
enum Command {
    Less,
    More,
    Reset,
    Back,
}

const KEYS: Bindings<Command, 4> = Bindings::new([
    Binding::repeatable(Command::Less, Nav::Left, "-"),
    Binding::repeatable(Command::More, Nav::Right, "+"),
    Binding::press(Command::Reset, Nav::Enter, "reset"),
    Binding::press(Command::Back, Nav::Back, "back"),
]);

impl Page for Counter {
    fn handle_key(&mut self, key: &Key) -> Action {
        if let Some(dialog) = &mut self.question {
            match dialog.handle_key(key) {
                Outcome::Pending => return Action::Stay,
                Outcome::Confirmed => self.parts.value = 0,
                Outcome::Cancelled => {}
            }
            self.question = None;
            return Action::Stay;
        }
        match KEYS.match_key(key) {
            Some(Command::Less) => self.parts.value = self.parts.value.saturating_sub(1),
            Some(Command::More) => self.parts.value = self.parts.value.saturating_add(1),
            Some(Command::Reset) => {
                self.question = Some(Confirmation::new(
                    "Reset the count?",
                    "Keep",
                    "Reset",
                    Choice::Cancel,
                ));
            }
            Some(Command::Back) => return Action::Back,
            None => {}
        }
        Action::Stay
    }

    fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
        Screen::new("parts", self.parts.view(b))
            .hints(KEYS.hints())
            .modal(self.question.as_ref().map(|dialog| b.dialog(dialog)))
    }
}
```

</details>

**Implementation considerations.** A macro keeps the current static-library
build. It adds generated code that can make diagnostics harder to follow.
Keep it limited to registration and put behavior in ordinary functions that
can be tested directly. Check the root's trait bounds where the macro is
invoked. The builder must copy formatted values and dialog data into the
frame before returning handles. A compile-fail test should reject storing
an element in the next frame's application state.

### OCaml proposal

The [current OCaml example](#ocaml-with-the-current-binding) captures a
mutable model in a page record. Use an explicit update function that
returns the next model and an action in the new starter. For example, the
following test can check the result of a press while retaining the original
state for comparison.

```ocaml
let () =
  let before = Counter.init () in
  let after, action = Counter.update before (typed 'c') in
  assert (before.parts.value = 7);
  assert (after.parts.value = 8 && action = Qubix.Action.Stay)
```

This test assumes `open Catalogue_app` and the `typed` helper from the
runnable example. A small starter would include its own helper. In this
sketch the binding retains the latest model at the root. An embedded
Counter exports `init`, `update` and `view`. Tools stores the child model,
calls `Counter.update` for that route, stores the returned model even when
handling Back, and returns `Counter.view b model.counter` for the frame.
Only the application entry point calls `App.mount`.

**`src/app.ml`** selects the root. This sketch keeps the Dune library
name from the [existing template](templates/ocaml/src/dune).

```ocaml
(* Register the root screen with the runtime. *)
open Catalogue_app

let () =
  Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()
```

<details>
<summary><code>src/counter.ml</code> · OCaml screen sketch with an explicit model, update function and screen result</summary>

```ocaml
(* Counter state, input handling and screen content. *)
open Qubix

type row = { label : string; value : int }
type model = { parts : row; question : Confirmation.t option }
type command = Less | More | Reset | Leave

let init () = { parts = { label = "Parts"; value = 7 }; question = None }

let keys =
  Bindings.make
    [ Binding.repeatable Less Left "-";
      Binding.repeatable More Right "+";
      Binding.press Reset Enter "reset";
      Binding.press Leave Back "back" ]

let update model key =
  let set value = { model with parts = { model.parts with value } }, Action.Stay in
  match model.question with
  | Some dialog ->
      (match Confirmation.update dialog key with
       | Pending next -> { model with question = Some next }, Action.Stay
       | Cancelled -> { model with question = None }, Action.Stay
       | Confirmed ->
           { parts = { model.parts with value = 0 }; question = None }, Action.Stay)
  | None ->
      match Bindings.match_key keys key with
      | Some Less -> set (max 0 (model.parts.value - 1))
      | Some More -> set (min 65535 (model.parts.value + 1))
      | Some Reset ->
          let dialog =
            Confirmation.make ~message:"Reset the count?" ~cancel:"Keep"
              ~confirm:"Reset" ~default:Cancel ()
          in
          { model with question = Some dialog }, Action.Stay
      | Some Leave -> model, Action.Back
      | None -> model, Action.Stay

let row_view b row =
  Builder.list_row b row.label ~value:(string_of_int row.value)

let view b model =
  Screen.make ~title:"parts" ~body:(row_view b model.parts)
    ~hints:(Bindings.hints keys)
    ?modal:(Option.map (Builder.dialog b) model.question) ()
```

</details>

**Implementation considerations.** An immutable model makes transitions
easy to test. Copying large buffers on every edit would be expensive. Keep
large text fields and device resources in dedicated state objects where
needed. The builder should reject an element from a previous frame with a
clear diagnostic, since ordinary OCaml element types do not express the
Rust lifetime check.

**Check the migration.** The same [walkthrough](#9-following-one-interaction-through-the-modules)
should pass after replacing each local adapter with the binding helper.
Count the files a developer must edit to switch from standalone Counter
to Tools. Check whether a second Counter can be added without shared
state or a second registration.

## Implementation sequence and acceptance checks

Work in this order. Each row can span several small, tested commits.
Track the finding IDs in the [plan](docs/plan.md#design-review). For each
finding record the reproduction, change, regression check and any remaining
hardware verification. When a newer revision already resolves a finding,
cite the change and verify the behavior before marking it complete.
The [evidence section](#evidence-and-limits-of-this-review) describes the
baseline. These acceptance checks apply to the future implementation.

| Order | Scope | Evidence of completion |
| --- | --- | --- |
| 1. Correct input handling | B1–B2 and the affected examples in E3 | Holding Enter cannot accept a second action. Two Ctrl+Space taps restore English. Help, composition and focus changes leave no stuck gestures. |
| 2. Establish screen and control contracts | A1–A3, A5, B2–B4 and hint generation | Search, Settings and a two-field form demonstrate explicit composition and one focus owner. Remapping updates hints. Confirmation defaults are explicit and preserved during migration. Two Counters in Tools remain independent. |
| 3. Fix layout, limits and shared controls | C1–C5 and D2 | Calculator stays inside its body. Extreme list, chart, text, clipping and overlay cases pass in both themes. Limits produce actionable diagnostics. Two real screens exercise each new public helper. |
| 4. Share bindings and register roots | F1–F2 | C++, Rust and OCaml build from the selected kit, register one root and match Zig's behavior. Incompatible interface revisions fail before linking. Verify both clean builds and migrations. |
| 5. Deliver the starter and catalogue | A4, D1 and E1–E3 | In all four languages the default Counter runs and tests without demo files. With `--catalogue`, all 72 entries have accurate status, source links, keys and expected outcomes. Check each correction in E3. |

**First change.** Add failing tests for the two Calculator language
toggles and Enter held across the transition into a demo. Capture key-down,
repeat and release as separate events. Fix dispatch and verify both with
the linked runtime. Continue through the B1 and B2 cases before migrating
views. Keep the working examples executable during migration.

**Compatibility and scope.** Correct the compatibility documentation before
shipping any interface change. Measure frame storage and compare the first
migrated screens before extending the approach. Keep a single renderer.
Preserve existing app behavior unless a finding explicitly changes it.
Review each snapshot difference before accepting it. Preserve newer design
changes, including the plain background and centered keyboard lessons.
Move the starter, guide and examples together as the API becomes available.

**Completion.** Apply the checks for each finding along with the project
checks in [AGENTS.md](AGENTS.md) and [the plan](docs/plan.md#now).
Update the public reference, templates and examples with the implementation.
Keep unresolved device and learnability checks visible. A successful
cross-build alone gives no evidence about on-device timing or legibility.

### Automated verification

Keep the current [layout tests](kit/ui/tests.zig), [catalogue checks](catalogue/checks.js),
snapshot comparisons and [cross-language comparisons](scripts/qubix/lib/compare.ml).
Add assertions for the selected item, action count, focus owner, scroll range,
visible key hints, layout bounds and diagnostics. Equal pixels can also mean
that every language reproduces the same mistake.

Some app tests depend on internal node order. For example, a
[Calculator test](apps/calculator/src/calculator.zig#L487) walks past a spacer
to find a value, and the [row implementation](kit/ui/components.zig#L87)
retains the spacer for callers that inspect those parts. Provide semantic test
queries for a row's label, value, selection and bounds. Check the public result
so that an internal layout change can remove a redundant node safely.

Run a short set of real-runtime key sequences and browser comparisons in
continuous integration. Include presses, repeats, releases, focus changes,
Pinyin and two events arriving before a redraw. Run the full catalogue,
random sequences, both themes and supported scales on a scheduled basis or
before release. Keep targeted real-runtime checks where language test doubles
omit Pinyin.

### Three tasks to measure learnability

Use developers unfamiliar with the implementation. Give them the starter,
catalogue and public documentation. Compare the current and proposed APIs
with the same tasks.

1. **Build a searchable list.** Add a result count and an empty state. Open
   one item, return to the same selection and explain which part sets the
   visible row count.
2. **Reuse a setting.** Put a volume slider on two screens with different
   initial values. Add fine steps, disabled feedback and an accurate hint
   without copying a catalogue controller.
3. **Build a two-field form.** Enter mixed-language text, reject an invalid
   value, correct it and open a confirmation. Cancel and verify that focus
   and the draft return to the expected place.

Record time to first working frame, time to completion, incorrect predictions
about the API, source files consulted outside the example, copied helper code
and remaining behavior errors. Ask participants to explain the screen and
input flow afterward. The results would establish whether the revised design
actually lowers the learning cost.

## Evidence and limits of this review

**Follow-up at `002d9b1`.** The system build and tests, all four template
test suites, CLI tests and 28 emulator tests passed on macOS. The four
native catalogues matched across 72 demos and 13,128 frames, plus 9,000
frames in 100 randomized runs. The offline catalogue reported 432 routes,
124 pixel pairs and 18 message rows passing. The setup preview passed its
own checks, including 118 launcher frame comparisons. These results show
agreement for the tested cases. They do not check every lesson's accuracy
or validate the unbuilt contracts.

**Baseline at `bf398e5`.** The observations and example results below
belong to the reviewed revision. Later changes on `main` include the plain
background, a new prompt font and revised keyboard lessons. Keep those
changes when reproducing an issue. Compare visual behavior with the
current snapshots. Rebuild the historical examples at the reviewed
revision when an older binding or template is needed.

- The current volume example and its test were extracted from the Markdown
  and compiled against the local kit with Zig 0.17.0. The test passed. In a
  headless run C changed the frame and Ctrl+C left it byte-for-byte identical
  to the initial frame.
- The runnable Counter and Tools files were extracted from this report into
  two temporary Zig template projects. Both passed `zig build` and
  `zig build test` with Zig 0.17.0, including both smoke runs and all four
  behavior tests. These checks used the kit at the review revision.
- Headless runs at 1× reproduced the walkthrough using a manual clock.
  Standalone and embedded Counter produced identical frames. Frame comparisons
  also checked a held Enter, cancellation, retained quantities and selection,
  and the paused stopwatch after reopening it at 350 ms. The examples were
  not installed in the emulator or tested on hardware.
- The standalone Counter and Tools examples for Rust and OCaml passed
  `zig build` and `zig build test` in temporary template projects using
  Rust 1.99.1, OCaml 5.5.2 and Dune 3.25.0. The Rust projects also passed
  Clippy with warnings treated as errors. The [comparison](#comparing-behavior-across-languages)
  used the linked programs and the reviewed kit. It checked matching frames
  and timer intervals in 224 cases. It did not cover device builds.
- The Zig and Rust sketches passed syntax and formatting checks. The OCaml
  sketch passed parsing. The agreed screen and action contracts, automatic
  hints, control defaults, form focus, typed form events and named
  confirmation outcomes with a required initial choice remain unimplemented.
  Registration by the language bindings is also agreed and unbuilt.
  Code that depends on these interfaces has not been type-checked or run.
- The example builds used the full templates at the reviewed revision.
  The small default project and `--catalogue` flag remain unimplemented.
- Source inspection covered the kit, layout and painting, control states,
  language bindings, catalogue infrastructure, native demos, design documents
  and selected bundled apps. Repository links are relative to the project root.
- Earlier headless checks in this review covered the 72 native opening screens
  in both themes and compared the four available prebuilt language variants
  at 1×. Selected interaction sequences were exercised separately. Tailscale
  used simulated data.
- Follow-up checks compared the existing Calculator and Zig catalogue
  framebuffers for language switching and key releases. Calculator's prompt
  coordinates were checked with three and four history entries. Existing
  project snapshots were inspected. The prebuilt binaries were not rebuilt
  or independently matched to the source revision.
- Layout boundary calculations and API risks are identified separately from
  reproduced behavior. No physical device, mixed-version binary test or
  developer usability study was part of this review. The project checks run
  for the documentation commit exercise the existing implementation. They
  cannot establish the usability or correctness of the new API.

Relevant reference material includes [GPUI views and elements](https://gpui.rs/docs/concepts/views-elements/)
for the relationship between a view and its returned tree,
[GPUI focus](https://gpui.rs/docs/concepts/focus/) for explicit keyboard focus,
and the [GPUI Kit slider reference](https://gpui-kit.com/component/slider/)
for documenting a control's state, range, step and change events together.
The recommendations retain Qubix's device constraints and application model.

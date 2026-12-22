# Templates

## App templates

**Built.** `./qubix new <language> <app>` creates a small working app with tests, in Zig,
C++, Rust or OCaml: Counter. Run it with `./qubix run <app>` and test it with
`./qubix test <app>`, without touching a demo index. The entry point only registers the root
with the kit ([Starting an app](components.md#starting-an-app)). The screen has the keys and `view`, and the
model has the count and its limits. Both have tests: in the same file in Zig and Rust, in `test/`
in C++ and OCaml. A developer tests Counter directly, or opens it from another app's menu without
changing it. Tested headless in each language. The four draw the same frames after the same keys,
which `./qubix compare` checks.

Counter opens with a count of 7. Z/C or Left/Right change the count by one within 0 to 65535.
Enter asks whether to reset it, with Keep selected first, and Reset sets it to 0. Esc closes the
question, then leaves the screen, which ends the app at the root. The tests change the count,
and check the limits, the question and Esc.

**Built (decided on Dec 22, 2026): a light structure.** A new app shows where a second screen and
its data go, and brings a guide of its own:

```text
my-app/
  README.md       what it is, its keys, how to build it for a computer and the CardputerZero
  AGENTS.md       short rules for AI agents
  app.conf        name, language, icon; summary, author and licence may be added
  icon.txt
  build.zig, build.zig.zon
  src/main        opens the first screen
  src/screens/    what is shown, and what the keys do
  src/model/      the app's data and rules, without drawing
  test/           where the language keeps its tests apart
```

The kit has the theme, the bars, the keys and the emulator, so an app needs no folders for them.
**Why not one file?** It gets hard to read as the app grows. `./qubix new` writes the app's name and
the way to this repository into both guides. No screen shows the summary, the author or the licence
yet. An app outside this repository can't fetch the kit yet, so tests on GitHub for new apps come
with the first release.

The first edit changes what Counter shows in its `view`, what a key does in its handler, or a rule
in the model, together with its test, and nothing else. The next step opens Counter from a menu:
the entry point registers a menu with a page for each screen, as Tools in the
[examples](../../../kit/examples/tools) does with two counters that keep their own counts.

`./qubix new <language> <app> --catalogue` creates the interactive catalogue of the
[Qubix kit](../../../kit/kit.zig) instead: the 34 kit examples and recipes and the 38 components,
each in its own file. Run the app in the emulator, try a demo, then edit its source in the language you
chose. All four draw the same frames, which `./qubix compare` checks. The
[offline browser catalogue](emulator.md#browser-catalogue) (`zig build catalogue`) shows the
same demos without building anything. The choice affects new projects only. The C++, Rust and
OCaml apps take their binding from the kit, so a new app has no copy of its own
([Sharing language bindings](components.md#sharing-language-bindings)).

### Catalogue entries

**Built.** One index describes all 72 demos: each demo's file gives its name, category, kind,
the public names it uses, other search terms, and its use, keys and expected result. It says
which of four kinds it is, and the guide shows the kind above the source path:

- **Kit component**: the kit draws it, and the demo gives it values and keys, as Slider and Tabs.
- **Kit helper**: the kit does the work, such as reading a key or drawing pixels, as Key events
  and Shapes.
- **Recipe**: the demo builds it from simpler parts of the kit, as Command and Tree. To reuse
  it, copy the file.
- **Simulation**: the effect is pretend, as the copy of Clipboard and the insert of Editor.

No entry is a sketch. Search compares names, public names and terms in lowercase, without
underscores, spaces or dashes, so `list_window`, `listWindow` and `list window` find Virtual
list, and a qualified name such as `kit.ListState` also matches by its last part. Names come
first, then a public name that is the query, then the rest. The public names are spelt as in Zig;
the C++, Rust and OCaml bindings use the same names in their own case.

The [browser catalogue](emulator.md#browser-catalogue) runs the Zig catalogue app itself
through WebAssembly, so its demos, keys and frames are those of the app. Beside the screen it
shows the entry in front: its kind, its public names with links into the kit, its keys and what
to check, its example in each language, a stable link such as `#slider` and a reset. Buttons send
the device events of the emulator's panel, arrows stand in for Fn with F, X, Z and C, and F1 for
Fn+H. What differs from the device is listed on the page: the clock stays at 14:07 and nothing is
saved. Tested by the page's checks, which open all 72 entries and their guides in both themes.
The [component reference](../../make/components.md) gives each component and control
its defaults, who keeps its state, what it answers, its keys and hints, and its limits. The tests
of scripts/qubix check it against the kit, so it can't drift.

Give every shared launcher, OS and bundled app component its own working
demo. Use the same [Zig widgets](../../../kit/widgets.zig) and inputs as the
original screen. Other languages call them through the kit bindings. Keep
the size, font, colours and spacing. Put instructions outside the widget.

**In place.** *Built; decided Dec 21, 2026.* Title bar, Key hints and Page dots show the
real component at its own place on the screen, with a small `live demo` label that points at
it, and the demo's keys change it while you watch: the signal, battery, charging and clock in
Title bar, the hints of Home, Search and an app in Key hints, and the number of pages in Page
dots. The guide (Fn+H) carries the instructions, so the screen doesn't. Other entries show
their component on a screen of their own.

| Sketch · Icons | Sketch · Tiles | Sketch · List |
| --- | --- | --- |
| ![Settings icon centred at its original size](../../pictures/sketch-catalogue-icon.png) | ![Full Home grid with Settings selected](../../pictures/home.png) | ![Scrolled Search list with SSH selected](../../pictures/sketch-catalogue-list.png) |

**Centred.** Show one icon at its original size in the middle of the
screen. Use `Z/C` to browse icons and Tab to see one in its app placeholder.

**Full screen.** Tiles shows the complete Home grid. Use `F/X/Z/C` to move
between tiles and across pages. List shows the full Search screen. Type
to filter and use Fn with the up and down arrows to scroll. In either demo,
Enter opens a placeholder and Esc restores the selection. Keep instructions
in the guide so the demo uses the entire display.

| Sketch · Six categories per page | Sketch · Search across categories |
| --- | --- |
| ![Catalogue with Input selected](../../pictures/sketch-catalogue.png) | ![A search for motion finds the Motion demo](../../pictures/sketch-catalogue-search.png) |

Use `F/X/Z/C` to select a category. The kit and the proposed components
are two pages that turn as on [Home](home.md): `C` past the right edge
opens the components, `Z` comes back, and page dots show where you are.
Tab has no job here. Each category has its own icon. Example lists show
names only, because an icon in Qubix stands for an app. Enter opens a list. Use `F/X` to move
and Enter to try a demo. From the grid or a list, press Space to search all
categories. Type a name such as `motion` or a kit function such as `drawTile`.
Use Fn with the arrows while typing. Esc returns to the same selection and
keeps the search text. Esc again closes search.

**Built.** These screens are built with the [Ui](components.md#layout-and-components) in all four
languages, and the browser catalogue draws them with the same Zig functions. Search is
the kit's text field, so `Ctrl+Space` types Pinyin there as in [Search](search.md), and the
title shows the input language, such as `find EN`. As on Home, a held Space opens search
once and types nothing until it is released. A category's list fills the screen with five
rows, and search shows four under its field, with the hints `ent open`, `fn+f/x move` and
`esc back`. The guide shows when to use the demo, its keys and what to check, a small gap
apart, then the kind of demo and the source path at the bottom in the highlight colour. Tested
headless in each language and compared pixel by pixel with `./qubix compare`; not yet on the
device.

| Sketch · Parts counter | Sketch · Palette |
| --- | --- |
| ![Parts counter with Washers selected and seven parts in total](../../pictures/sketch-catalogue-counter.png) | ![Four colour roles in the active theme](../../pictures/sketch-catalogue-palette.png) |

### Catalogue coverage

The catalogue has 72 entries. The 34 kit examples and recipes below
share an index with the [38 components](components.md#component-reference).
Coverage follows the public kit as it grows.
Each example should give the reader a key to try, a visible result to check
and a source module to edit. Recipes combine simpler examples into small apps.

| Category | Examples | Try it |
| --- | --- | --- |
| [Widgets](../../../kit/widgets.zig) | Title bar, key hints, page dots, tiles, list, empty state | Change page and check the active dot. Empty a list and clear the filter. |
| [Input](../../../kit/event.zig) | Text entry, key events, modifiers, hold key | Type `fxzc` as text. Switch input with `Ctrl+Space` and enter `A你好B`. Compare a tap with a hold and inspect modifier flags. |
| [Drawing](../../../kit/canvas.zig) | Shapes, blending, clipping, RGB565, hit test, frame size | Move a shape past an edge. Double the render scale and check that the frame uses four times as many bytes. |
| [Style](../../../kit/theme.zig) | Palette, [icons](../../../kit/icon.zig), [fonts](../../../kit/font.zig), [wallpaper](../../../kit/wallpaper.zig), alignment, theme files | Switch themes, browse every colour role and compare missing and duplicate roles. |
| [Runtime](../../../kit/app.zig) | Motion, [date math](../../../kit/date.zig), battery, caps, device status, app lifecycle | Pause an animation. Change simulated status and check that the next frame reflects the event. |
| [Recipes](../apps/README.md#apps) | Parts counter, stopwatch, arithmetic, search, form, event log | Cancel a reset. Reject an invalid quantity without losing the last valid value. |

For each public feature, identify the demo that exercises it. A single demo
can cover several functions. Image draws its covers as pictures computed by the app
(`Canvas.image`), and Icons shows the format of an app's `icon.txt`. Running another
program in front (`.open`) is for Qubix OS itself, so the catalogue has no demo of it. For example, Shapes should exercise fills, outlines,
corners and polygons. Keep controls, results and error cases consistent across
the four languages. Use the [emulator panel](emulator.md#the-side-panel)
for device events so the examples work without hardware.

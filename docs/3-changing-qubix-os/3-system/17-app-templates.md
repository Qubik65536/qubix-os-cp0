# App Templates

What `./qubix new` copies when somebody makes an app: a small starter, or the catalogue of 72 demos, each in four languages.
Source: [templates](../../../templates) and [app.ml](../../../scripts/qubix/lib/app.ml).

## What It Does Now

### App Templates

| Command | What You Get |
| --- | --- |
| `./qubix new <language> <app>` | The **starter**: Counter, a small app with tests, in `zig`, `cpp`, `rust` or `ocaml`. |
| `./qubix new <language> <app> --catalogue` | The **catalogue**: 34 examples and recipes, and 38 components, each in its own file. |

[Your First App](../../2-making-apps/02-your-first-app.md) shows how to use the starter.

**Counter** opens with a count of 7. Z and C, or Left and Right, change it by one within 0 to 65535. Enter asks whether to reset it, with Keep selected first. Esc closes the question, and then the screen, which ends the app. Its parts have places that stay when the app
grows:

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

`./qubix new` writes the app's name and the way to this repository into both guides. In C++, Rust and OCaml the [binding](16-components.md#sharing-language-bindings) comes from the kit, so an app has no copy of its own.

### Catalogue Entries

![Catalogue with Input selected](../../pictures/sketch-catalogue.png)

*Sketch. The built catalogue looks alike.*

- **The first screen** has the categories as tiles, on two pages that turn as on [Home Screen](01-home-screen.md). Enter opens a list, and Enter there a demo.
- **Space** searches all demos by name, such as `motion`, or by a function of the kit, such as `drawTile`. Esc goes back and keeps the search text.
- **A demo** keeps every key but Esc, as an app would. A component shows its states along the top, itself in the middle, and the result of the last key under it.
- **Fn+H** opens its guide: when to use it, its keys, what to check, its kind, and the file with its source. Z and C pick a state there, such as Disabled.
- **Title bar, Key hints and Page dots** change the real part at its own place on the screen, with a small label `live demo` that points at it.

Each demo is one of four kinds, and its guide says which:

| Kind | What It Means | Example |
| --- | --- | --- |
| Kit Component | The kit draws it, and the demo gives it values and keys. | Slider, Tabs |
| Kit Helper | The kit does the work, such as reading a key or drawing pixels. | Key events, Shapes. |
| Recipe | The demo builds it from simpler parts. To reuse it, copy the file. | Command, Tree |
| Simulation | The effect is pretend. | The copy of Clipboard, the insert of Editor. |

The [browser catalogue](18-emulator.md#browser-catalogue) runs the same app without building anything. The page lists what differs from the device: the clock stays at 14:07, and nothing is saved.

### Catalogue Coverage

| Category | Demos | Try It |
| --- | --- | --- |
| [Widgets](../../../kit/widgets.zig) | Title bar, key hints, page dots, tiles, list, empty state. | Change page and check the active dot. Empty a list and clear the filter. |
| [Input](../../../kit/event.zig) | Text entry, key events, modifiers, hold key. | Switch input with Ctrl+Space and enter `A你好B`. Compare a tap with a hold. |
| [Drawing](../../../kit/canvas.zig) | Shapes, blending, clipping, RGB565, hit test, frame size. | Move a shape past an edge. Double the render scale: the frame uses four times as many bytes. |
| [Style](../../../kit/theme.zig) | Palette, icons, fonts, wallpaper, alignment, theme files. | Switch themes and look at every colour role. |
| [Runtime](../../../kit/app.zig) | Motion, date math, battery, caps, device status, app lifecycle. | Pause an animation. Change the simulated status and look at the next frame. |
| Recipes | Parts counter, stopwatch, arithmetic, search, form, event log. | Cancel a reset. Give an invalid quantity: the last valid value stays. |
| Actions | Button, checkbox, switch, clipboard, rating, toolbar. | Press Enter twice while a save runs. Only one starts. |
| Fields | Slider, number input, radio, select, time field, colour picker, date picker. | Cancel a selection. Cross midnight. |
| Navigation | Tabs, menu, accordion, command, steps, scroll view. | Type a command that doesn't exist, then delete it. |
| Feedback | Alert, progress, spinner, notification, badge, skeleton, message. | Compare loading, empty and loaded rows. |
| Views | Dialog, sheet, popover, image, editor, split view. | Cancel, and check where the focus returns. |
| Data | Table, tree, chart, virtual list, diff, description list. | Jump to row 1,000 and page back, with only the rows in view made. |

Running another program in front (`.open`) has no demo.

## Decisions

| Choice | Why |
| --- | --- |
| The starter is a small app, not the catalogue. | You change it at once, without learning an index of demos. |
| Screens and model are apart, not in one file. | One file gets hard to read as the app grows. The model's tests need no screen. |
| No folders for a theme, bars or keys. | The kit has them. |
| One entry and one file for each demo. | Other names are search terms: `Toggle` finds Button, `Confirmation` and `Focus trap` find Dialog. |
| Instructions are in the guide, not on the demo's screen. | The demo can use the whole display, at the real size. |
| Lists of demos show names only. | An icon in Qubix OS stands for an app. |
| The four languages draw the same frames. | `./qubix compare` can check it. |

## How It Works

- **One index** describes all demos. Each demo's file gives its name, category, kind, the public names it uses, other search terms, its use, keys and expected result.
- **Search** compares names, public names and terms in lowercase, without underscores, spaces or dashes. So `list_window`, `listWindow` and `list window` all find Virtual list, and `kit.ListState` also matches by its last part. Names come first, then a public name that is the
  query, then the rest.
- **To add a demo**, write its file in `src/demos` of all four templates and name it in their `demos` file. `./qubix compare` then checks that the four agree.

## Tested

Headless in each language. `./qubix compare` checks that the four starters, and the four catalogues with a state picked in every guide, draw the same frames after the same keys. The browser page checks itself, see
[Build and test](../1-build-and-test.md#how-the-tests-work). The catalogue hasn't been tried as a whole on the device.

## Ideas

- Show the summary, the author and the licence of an app on a screen.
- Let an app outside this repository fetch the kit, and with that tests on GitHub for new apps. It is meant to come with the first release.

**Next:** [Emulator](18-emulator.md) · **Back:** [Changing Qubix OS](../README.md)

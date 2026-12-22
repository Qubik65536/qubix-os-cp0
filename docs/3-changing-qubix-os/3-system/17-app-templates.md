# App Templates

`./qubix new` copies a template when somebody makes an app. It is a small starter, or the catalogue of 72 demos, each in four languages.
Source: [templates](../../../templates) and [app.ml](../../../scripts/qubix/lib/app.ml).

## What It Does Now

### App Templates

| Command | What You Get |
| --- | --- |
| `./qubix new <language> <app>` | You get the **starter**: Counter, a small app with tests, in `zig`, `cpp`, `rust` or `ocaml`. |
| `./qubix new <language> <app> --catalogue` | You get the **catalogue**: 34 examples and recipes, and 38 components, each in its own file. |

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

![The catalogue has Input selected.](../../pictures/sketch-catalogue.png)

*This is a sketch. The built catalogue looks alike.*

- **The first screen** has the categories as tiles, on two pages that turn as on [Home](01-home-screen.md). Enter opens a list, and Enter there a demo.
- **Space** searches all demos by name, such as `motion`, or by a function of the kit, such as `drawTile`. Esc goes back and keeps the search text.
- **A demo** keeps every key but Esc, as an app would. A component shows its states along the top, itself in the middle, and the result of the last key under it.
- **Fn+H** opens its guide: when to use it, its keys, what to check, its kind, and the file with its source. Z and C pick a state there, such as Disabled.
- **Title Bar, Key Hints and Page Dots** change the real part at its own place on the screen, with a small label `live demo` that points at it.

Each demo is one of four kinds, and its guide says which:

| Kind | What It Means | Example |
| --- | --- | --- |
| Kit Component | The kit draws it, and the demo gives it values and keys. | Slider, Tabs |
| Kit Helper | The kit does the work, such as reading a key or drawing pixels. | Key Events, Shapes |
| Recipe | The demo builds it from simpler parts. To reuse it, copy the file. | Command, Tree |
| Simulation | The effect is pretend. | The Copy of Clipboard, the Insert of Editor |

The [browser catalogue](18-emulator.md#browser-catalogue) runs the same app without building anything. The page lists what differs from the device. The clock stays at 14:07, and nothing is saved.

### Catalogue Coverage

| Category | Demos | Try It |
| --- | --- | --- |
| [Widgets](../../../kit/widgets.zig) | Title Bar, Key Hints, Page Dots, Tiles, List, Empty State | Change page and check the active dot. Empty a list and clear the filter. |
| [Input](../../../kit/event.zig) | Text Entry, Key Events, Modifiers, Hold Key | Switch input with Ctrl+Space and enter `A你好B`. Compare a tap with a hold. |
| [Drawing](../../../kit/canvas.zig) | Shapes, Blending, Clipping, RGB565, Hit Test, Frame Size | Move a shape past an edge. Double the render scale: the frame uses four times as many bytes. |
| [Style](../../../kit/theme.zig) | Palette, Icons, Fonts, Wallpaper, Alignment, Theme Files | Switch themes and look at every colour role. |
| [Runtime](../../../kit/app.zig) | Motion, Date Math, Battery, Caps, Device Status, App Lifecycle | Pause an animation. Change the simulated status and look at the next frame. |
| Recipes | Parts Counter, Stopwatch, Arithmetic, Search, Form, Event Log | Cancel a reset. Give an invalid quantity: the last valid value stays. |
| Actions | Button, Checkbox, Switch, Clipboard, Rating, Toolbar | Press Enter twice while a save runs. Only one starts. |
| Fields | Slider, Number Input, Radio, Select, Time Field, Colour Picker, Date Picker | Cancel a selection. Cross midnight. |
| Navigation | Tabs, Menu, Accordion, Command, Steps, Scroll View | Type a command that doesn't exist, then delete it. |
| Feedback | Alert, Progress, Spinner, Notification, Badge, Skeleton, Message | Compare loading, empty and loaded rows. |
| Views | Dialog, Sheet, Popover, Image, Editor, Split View | Cancel, and check where the focus returns. |
| Data | Table, Tree, Chart, Virtual List, Diff, Description List | Jump to row 1,000 and page back, with only the rows in view made. |

Running another program in front (`.open`) has no demo.

## Decisions

| Choice | Why |
| --- | --- |
| The starter is a small app, not the catalogue. | You change it at once, without learning an index of demos. |
| Screens and model are apart, not in one file. | One file gets hard to read as the app grows. The model's tests need no screen. |
| There are no folders for a theme, bars or keys. | The kit has them. |
| Each demo has one entry and one file. | Other names are search terms: `Toggle` finds Button, and `Confirmation` and `Focus trap` find Dialog. |
| Instructions are in the guide, not on the demo's screen. | The demo can use the whole display, at the real size. |
| Lists of demos show names only. | An icon in Qubix OS stands for an app. |
| The four languages draw the same frames. | `./qubix compare` can check it. |

## How It Works

- **One index** describes all demos. Each demo's file gives its name, category, kind, the public names it uses, other search terms, its use, keys and expected result.
- **Search** compares names, public names and terms in lowercase, without underscores, spaces or dashes. So `list_window`, `listWindow` and `list window` all find Virtual List, and `kit.ListState` also matches by its last part. Names come first, then a public name that is the
  query, then the rest.
- **To add a demo**, write its file in `src/demos` of all four templates and name it in their `demos` file. `./qubix compare` then checks that the four agree.

## Tested

The templates were tested headless in each language. `./qubix compare` checks that the four starters, and the four catalogues with a state picked in every guide, draw the same frames after the same keys. The browser page checks itself, as
[Build and Test](../1-build-and-test.md#how-the-tests-work) says. The catalogue hasn't been tried as a whole on the device.

## Ideas

- Show the summary, the author and the licence of an app on a screen.
- Let an app outside this repository fetch the kit, and with that tests on GitHub for new apps. It is meant to come with the first release.

**Next:** [Emulator](18-emulator.md) · **Back:** [Changing Qubix OS](../README.md)

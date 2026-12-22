# The first start in the browser

One HTML page that shows the [first start](first-start.md), [OS setup](os-setup.md) and the tour without a device or a build.
Source: [setup.js](../../../catalogue/setup.js), [tour.js](../../../catalogue/tour.js), [typing.js](../../../catalogue/typing.js) and
[render.js](../../../catalogue/render.js).

## What it does now

1. Download the [saved page](../../walkthrough.html) and open it, or run `zig build catalogue` and open `zig-out/setup.html`.
2. Click the screen, type `hi` and press Enter.
3. Follow the highlighted keys. Use the buttons beside the screen for keys that your browser keeps, such as Fn+Tab. F1 stands for Fn+H.

**Nothing leaves the page.** Accounts, networks, the restart, recordings and photos are simulated, and the state is gone when you close it. Use made-up values.

| Button | What it does |
| --- | --- |
| **Fill sample and review** | fills all six sections of the setup and opens the review |
| the buttons beside it | show a failure once, such as an empty scan, a password mismatch or a failed restart |
| **Reopen** | acts like an interruption. During setup it clears the passwords and goes on at the first open section |
| **Reset** | starts the current example again, or goes back to the greeting |

### Links into the page

Put one of these behind the address of the page:

| Link | What opens |
| --- | --- |
| `#opening`, `#middle`, `#finale` | the three typing exercises |
| `#guide` | the keyboard lessons |
| `#look` | theme and key sounds |
| `#home`, `#style`, `#quick`, `#settings` | turn the page, lock, Quick Controls, Settings |
| `#search`, `#input`, `#editor`, `#calc` | Search, two inputs, Editor, Calculator. `#pinyin` opens `#input` with its candidates |
| `#store`, `#pins`, `#switch`, `#connections` | Store, number keys, app switcher, network tools |
| `#messages`, `#nfc`, `#camera`, `#keyboard` | the examples of Sharing |
| `#gps`, `#scope`, `#radio`, `#ir` | the examples of Sensors |
| `#terminal`, `#python`, `#sound`, `#games` | the examples of Tools |

## Decisions

| Choice | Why |
| --- | --- |
| Setup is apart from the tour | On an existing system the tour runs without it |
| The buttons for failures are beside the screen, not on it | They belong to the preview, not to the device |

## How it works

- **Real:** Home, Search and the lock screen are the system itself, compiled to WebAssembly. Each live example replays its own keys, so drawing another preview leaves its selection alone.
- **Imitated:** the browser code plays number keys, the app switcher, Quick Controls, a small Pinyin dictionary and OS setup. Apps show as sketches, so some look different from the built ones.

[Browser catalogue](emulator.md#browser-catalogue) says how the page is built and where the saved copy goes.

## Tested

`setup.html?test` checks the page in the browser, see [Build and test](../build.md#how-the-tests-work).

Next: [official apps](official-apps.md). Back to [Develop Qubix OS](../README.md).

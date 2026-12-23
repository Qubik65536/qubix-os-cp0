# First Start in the Browser

One HTML page shows the [First Start](11-first-start.md), [OS Setup](12-os-setup.md) and the tour without a device or a build.
Source: [setup.js](../../../catalogue/setup.js), [tour.js](../../../catalogue/tour.js), [typing.js](../../../catalogue/typing.js) and
[render.js](../../../catalogue/render.js).

## What It Does Now

1. Download the [saved page](../../walkthrough.html) and open it, or run `zig build catalogue` and open `zig-out/setup.html`.
2. Click the screen, type `hi` and press Enter.
3. Follow the highlighted keys. Use the buttons beside the screen for keys that your browser keeps, such as Fn+Tab. F1 stands for Fn+H.
4. To use the page without a mouse, press **Shift+Tab** to leave the screen for the controls above, or **Shift+F6** for the buttons below. Tab alone is a key
   of the device.

**Nothing leaves the page.** Accounts, networks, the restart, recordings and photos are simulated, and the state is gone when you close it. Use made-up values.

| Button | What It Does |
| --- | --- |
| **Fill Sample and Review** | It fills all six sections of the setup and opens the review. |
| The Buttons Beside It | They show a failure once, such as an empty scan, a password mismatch or a failed restart. |
| **Reopen** | It acts like an interruption. During setup it clears the passwords and goes on at the first open section. |
| **Reset** | It starts the current example again, or goes back to the greeting. |

### Links into the Page

Put one of these behind the address of the page:

| Link | What Opens |
| --- | --- |
| `#opening`, `#middle`, `#finale` | The Three Typing Exercises |
| `#guide` | The Keyboard Lessons |
| `#look` | Theme and Key Sounds |
| `#home`, `#style`, `#quick`, `#settings` | Turn the Page, Lock, Quick Controls, Settings |
| `#search`, `#input`, `#editor`, `#calc` | Search, Two Inputs, Editor, Calculator |
| `#pinyin` | `#input` with Its Candidates |
| `#store`, `#pins`, `#switch`, `#connections` | Store, Number Keys, App Switcher, Network Tools |
| `#messages`, `#nfc`, `#camera`, `#keyboard` | The Examples of Sharing |
| `#gps`, `#scope`, `#radio`, `#ir` | The Examples of Sensors |
| `#terminal`, `#python`, `#sound`, `#games` | The Examples of Tools |

## Decisions

| Choice | Why |
| --- | --- |
| Setup is apart from the tour. | On an existing system the tour runs without it. |
| The screen takes keys only while it has the focus, and has an orange frame then. | The buttons and lists of the page work from a keyboard too. |
| The buttons for failures are beside the screen, not on it. | They belong to the preview, not to the device. |

## How It Works

- **Real:** Home, Search and the Lock Screen are the system itself, compiled to WebAssembly. Each live example replays its own keys, so drawing another preview leaves its selection alone.
- **Imitated:** The browser code plays number keys, the App Switcher, Quick Controls, a small Pinyin dictionary and OS Setup. Apps show as sketches, so some look different from the built ones.

[Browser Catalogue](18-emulator.md#browser-catalogue) says how the page is built and where the saved copy goes.

## Tested

`setup.html?test` checks the page in the browser. [Build and Test](../1-build-and-test.md#how-the-tests-work) has more.

**Next:** [The Kit](14-kit.md) · **Back:** [Changing Qubix OS](../README.md)

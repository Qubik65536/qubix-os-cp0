# Search

Search finds apps, settings and guides by name. Space on Home and in All apps opens it.
Source: [search.zig](../../../system/search.zig).

| Apps | A Setting Among the Results | A Hidden App |
| --- | --- | --- |
| ![A prompt with the letter s, and matching apps](../../pictures/search.png) | ![Screen timeout selected below settings and ssh, with its value of 2 min](../../pictures/search-setting.png) | ![Hidden below the name of an app, and tab show on home in the hints](../../pictures/search-hidden.png) |

## What It Does Now

It finds every app, every row of Settings with Quick Controls, and the two guides, **Launcher tour** and **Keyboard guide**.
Three results are in view.

| Key | What It Does |
| --- | --- |
| Letters and Digits | Type the name, up to 48 bytes. |
| Fn+F, Fn+X | The result above or below. |
| Fn+L, Fn+M | Three results up or down. Both stop at the first and the last. |
| Enter | Opens the app, the guide, or Settings on that row. |
| Tab | Puts a **hidden** app back on Home. |
| Ctrl+Space | Changes between English and [Pinyin](10-chinese-input.md). The title shows `find EN` or `find CN`, and the next search starts with the same one. |
| Esc | Goes back to where Space was pressed. |

### Settings in Search

The second line of a result says what it is: `App`, `Official app`, `Hidden`, `Guide`, or the place and the value of a setting, such as
`Settings / Display` and `2 min`. So you can check a setting without opening it. Esc in Settings comes back to the search, with the
query, the selection and the new value.

When nothing fits, the screen says `nothing has this in its name`.

## Decisions

| Choice | Why |
| --- | --- |
| Search is a screen of its own. | The arrows are on letter keys. A plain letter can move or type, not both. So Home moves, and Search types. |
| Moving needs Fn here. | Plain letters are typed, also L and M. |
| Settings are among the results, with their values. | You can check a setting without opening it. |
| Hidden apps are found, and Tab puts them back. | Hiding only clears Home. There is always a way back. |

## Tested

Headless: tests run the real search with typed keys and compare its screens with saved pictures. Headless means without a display.

**Next:** [Quick Controls](03-quick-controls.md) · **Back:** [Changing Qubix OS](../README.md)

# Search

Search finds apps, settings and guides by name. Space on Home and in All Apps opens it.
Source: [search.zig](../../../system/search.zig).

| Apps | A Setting Among the Results | A Hidden App |
| --- | --- | --- |
| ![Search has a prompt with the letter s, and matching apps.](../../pictures/search.png) | ![Screen Timeout is selected below Settings and SSH, with its value of 2 min.](../../pictures/search-setting.png) | ![The word Hidden is below the name of an app, and the hints say Tab, Show on Home.](../../pictures/search-hidden.png) |

## What It Does Now

It finds every app, every row of Settings with Quick Controls, and the two guides, **Launcher Tour** and **Keyboard Guide**.
An app is found by its title and by its name, so `bank shot` and `bank-shot` both find Bank Shot. Three results are in view.

| Key | What It Does |
| --- | --- |
| Letters and Digits | Type the name, up to 48 bytes. |
| Fn+F, Fn+X | Move to the result above or below. |
| Fn+L, Fn+M | Move three results up or down. Both stop at the first and the last. |
| Enter | Open the app, the guide, or Settings on that row. |
| Tab | Put a hidden app back on Home. For an app of the [seasonal page](01-home-screen.md#the-seasonal-page) this works only in its season. |
| Ctrl+Space | Change between English and [Pinyin](10-chinese-input.md). The title shows `Find EN` or `Find CN`, and the next search starts with the same one. |
| Esc | Go back to where Space was pressed. |

### Settings in Search

The second line of a result says what it is: `App`, `Official App`, `Hidden`, `Guide`, or the place and the value of a setting, such as
`Settings / Display` and `2 min`. So you can check a setting without opening it. Esc in Settings comes back to the search, with the
query, the selection and the new value.

When nothing fits, the screen says `Nothing has this in its name.`

## Decisions

| Choice | Why |
| --- | --- |
| Search is a screen of its own. | The arrows are on letter keys. A plain letter can move or type, not both. So Home moves, and Search types. |
| Moving needs Fn here. | Plain letters are typed, also L and M. |
| Settings are among the results, with their values. | You can check a setting without opening it. |
| Hidden apps are found, and Tab puts them back. | Hiding only clears Home. There is always a way back. |

## Tested

Search is tested headless, which means without a display. Tests run the real search with typed keys and compare its screens with saved pictures.

**Next:** [Quick Controls](03-quick-controls.md) · **Back:** [Changing Qubix OS](../README.md)

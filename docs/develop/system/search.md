# Search

![The search screen: a prompt with the letter s, and four matching apps](../../pictures/search.png)

Space opens a prompt. Type part of a name and press Enter. Names that start with your text come
first. Moving needs Fn here, because plain letters are typed.

**Why not search all the time?** The arrows are on letter keys. Plain letters can either move
or type, not both. So home moves, and search types.

### Settings in search

| Settings among the results |
| --- |
| ![Screen timeout selected below settings and ssh, with its value of 2 min](../../pictures/search-setting.png) |

**Built.** Space finds apps, every row of Settings and Quick Controls. Enter on a setting
opens Settings on its row, and Esc brings back the query, the selection and the new
value. Fn+L and Fn+M move three results. The input language switch is still planned.
Tested headless.

Space will search apps and individual [settings](../apps/settings.md#design) together.
Names that start with the query still come first. An app that is [hidden](home.md#the-menu-of-a-tile)
on Home shows **Hidden** instead of App, and Tab puts it back. Use the same
[input language switch](chinese-input.md#simplified-chinese-input) as in other text fields.

Three results fit on screen. The second line shows **App** or the setting's
category and current value. You can check a setting without opening it.

![Search with a hidden app: Hidden below its name, and tab show on home in the hints](../../pictures/search-hidden.png)

| Sketch · Search for `s` | Sketch · Return after changing the timeout |
| --- | --- |
| ![Settings and SSH appear as apps. Screen timeout shows Settings / Display and 2 min.](../../pictures/sketch-search-before.png) | ![The query is still s and Screen timeout is selected with its updated value of 5 min.](../../pictures/sketch-search-after.png) |

In this example, press `Fn+X` twice and Enter to open Display with Screen
timeout selected. Tap `C` once to change it from 2 to 5 minutes. Esc returns to
the same query and selected result with the new value.

Use `Fn+F` or `Fn+X` to move up or down one result. `Fn+L` (Page Up) and
`Fn+M` (Page Down) move three results at a time, stopping at the first or last
match. Moving keeps the query intact. Plain letters, including L and M, type
in the search field.

# The documents

How these documents are ordered and written.

**Decided on Dec 22, 2026.** Before, ten long guides lay in one folder. Every reader shared them, one topic was in up to four of
them, and the longest had 45,000 words.

| Choice | Why |
| --- | --- |
| One folder for each kind of reader: `use`, `make` and `develop` | You see only what concerns you |
| One page for each app in `use/apps`, and one in `develop/apps` with its design, the reasons and how it works | One place to look. Before, Music was in four files |
| Each fact has one home. Other pages link to it | Copies drift apart |
| Pages have up to about 2,500 words. Reference tables may be longer | A long page hides its answers |
| [Words we use](../words.md) defines every name | Three names for one switch made ADB look broken |
| What was tried on a real device is said where it matters | A reader must know what to rely on |

## A page

1. The first line says what the page is for.
2. Then comes what most readers came for: what to press, or the command to type. Reasons and details follow.
3. Steps are numbered. Each says what to do and what you see then.
4. A word that isn't everyday language is explained where it first appears, or links to [Words we use](../words.md).
5. The last line leads on: the next page, and back to the page of the folder.

**A page in `use/apps`** always has the same parts, and leaves out those that are empty: a picture, one sentence on what the app
does, **Keys**, one **How to** for each thing people want, **If it doesn't work**, **Good to know** with files, needs and
limits, and **Not yet**. It never mentions source code, the test copy or `./qubix`.

**A page in `develop/apps`** has **What it does now**, **Decisions** as a table of choices and reasons, **How it works** with links
to the source, **Tested** and **Ideas**. The way to a decision is left out: only the result and its reason stay.

## Checks

`dune test` in `scripts/qubix` looks for links and anchors that lead nowhere, for apps without a page, and for samples that no longer
match the source.

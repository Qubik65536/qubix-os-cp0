# Chinese input

Every text field takes Simplified Chinese, typed as **Pinyin**, its spelling in Latin letters.
Source: [input_method.zig](../../../kit/input_method.zig), [pinyin_client.zig](../../../kit/pinyin_client.zig) and
[system/pinyin](../../../system/pinyin).

| A word in Editor | A sentence, with Rime | Without Rime, once |
| --- | --- | --- |
| ![nihao spelled in Editor, with six candidates above the line](../../pictures/editor-pinyin.png) | ![A spelling of 55 letters. The sentence has the first two rows, and five shorter candidates share the third](../../pictures/editor-sentence.png) | ![The notice with the apt command over Editor](../../pictures/pinyin-notice.png) |

## What it does now

### Simplified Chinese input

**Ctrl+Space** switches a text field between `EN` and `CN`. In `CN` letters spell a word or a sentence, and up to six candidates show beside the cursor.

| Key | What it does |
| --- | --- |
| 1 to 6, Space | chooses a candidate, or the first one |
| Fn+Z, Fn+C | turn the page |
| Enter | keeps the letters as they are, and doesn't submit the field |
| Backspace | takes the last letter back |
| Esc | drops the word. Only the next Esc leaves the field |
| Ctrl+Space in a word | doesn't switch. The hints say how to finish or cancel first |

- A candidate can cover the start of the spelling, and the rest stays open. An apostrophe ends a syllable, as in `xi'an`.
- For example, `A`, Ctrl+Space, `nihao`, `1`, Ctrl+Space, `B` gives `A你好B`.
- A spelling has up to 64 letters. Where the line is too narrow, its end shows.
- It works in Search, Editor, the forms of Files, Calculator, Messages, Keyboard's macros, Infrared's names, the Store, Terminal and so SSH, the
  prompts of the [language apps](../apps/code.md), the catalogue and the first-time setup. Your app has it in every `kit.TextField`.
- [Typing](../../use/typing.md) has the guide for users, with how to install Rime and the larger dictionary.

## Decisions

| Choice | Why |
| --- | --- |
| The words come from **Rime** (librime), a library for Chinese input | It makes whole sentences and learns the user's words, all on the device |
| Debian's data, Luna Pinyin, is the default | It is one result behind rime-ice, takes a quarter of the memory and comes with `apt` |
| Rime is a program of its own, for all apps | Its memory is taken once, and only while someone types Chinese |
| The kit keeps a small dictionary | It answers at once, and goes on without Rime, or while its program starts, hangs or fails |
| A candidate is never cut | You couldn't tell which one you choose. When two rows of three are too narrow, the first gets one or two lines of its own, and the page may hold fewer than six |
| A password field has no input method | Nothing of a password is shown, sent or learned |

Thirty words, phrases and sentences were typed into each dictionary. This is how often the right result came first, measured in a container with
Debian 13 on an arm64 computer:

| Dictionary | Right of 30 | Memory |
| --- | --- | --- |
| the small one of the kit | 7 | part of each app |
| **Rime with Luna Pinyin** | 25 | 14 MB at the start, 25 MB after typing |
| Rime with rime-ice | 26 | 50 MB at the start, up to 100 MB after typing |

## How it works

```text
app: input_method.zig ── pinyin_client.zig ══ pinyin.sock ══ server.zig ── rime.zig ── librime.so.1
      draws, takes keys    asks, never waits    lines of text    one for all apps
```

### The protocol

The program [`qubix-pinyin`](../../../system/pinyin/main.zig) and the apps send lines of text through a Unix socket, `pinyin.sock` in
`$XDG_RUNTIME_DIR/qubix`, which only the user can open. [pinyin_protocol.zig](../../../kit/pinyin_protocol.zig) has the format:

| Line | What it says |
| --- | --- |
| `spell 7<tab>nihao` | question 7: words for these letters |
| `words 7<tab>5 你好<tab>2 你` | the answer: each word with the number of letters it uses |
| `learn<tab>zhang 张<tab>yu 煜` | what the user chose |

### The app never waits for the program

A question holds the whole spelling, so any program can answer it. The runtime draws the words of the small dictionary, looks for the answer every
10 ms and draws again. While an answer is on its way, a frame waits up to 25 ms, so that the words don't flash. The next key waits up to
100 ms, so that a quick `1` chooses what the answer shows. After a slow answer nothing waits until one is quick again. A page that the user has
turned doesn't change.

### One program for all

1. The client starts `qubix-pinyin` when a field switches to `CN` and nobody listens. The system says where it is in `QUBIX_PINYIN`.
2. The program goes on in a process of its own, and takes a lock on a file beside the socket. Of two that start at once, the second finds the first and
   ends.
3. It ends after three minutes without a question. The next letter starts it again.

| What goes wrong | What happens |
| --- | --- |
| the program crashes | the client starts it again and asks for the same spelling |
| a third crash, nonsense, or five seconds without an answer | the client leaves it alone for 30 seconds, and the small dictionary goes on |
| librime takes ten seconds for one question | the program ends itself |

### librime

It is opened while the program runs, with `dlopen`, so Qubix OS builds without it. That needs the system's C library, so `qubix-pinyin` is the one Zig
program for the device that is linked to glibc. It uses data that is prepared already, as in Debian's package, and never prepares any: that takes many
times the memory.

On macOS it looks for librime from Homebrew and Squirrel, and shows no notice. Windows and the browser have the small dictionary only. The dictionaries
and the Chinese font are listed in the [README](../../../README.md#licence).

### Passwords

A `TextField` from `initSecret` has its input method off, so no letter of it reaches the client. Terminal can't know that a program asks for a password:
stay in `EN` there.

## Tested

- **Headless.** The tests run the program with a [stand-in](../../../system/pinyin/stand_in.zig) for librime that crashes or is missing on demand. One
  more test uses librime where it is installed. With `QUBIX_CLOCK=manual` the client stays off, so tests see the same words everywhere.
- **On the device** the packages of Debian work: the first start takes 0.5 s and a key 11 to 60 ms
  ([measured](../hardware.md#checked-on-a-device)). `qubix-pinyin --check` says which version it finds and tries 30 examples.
- **Not measured there:** rime-ice.

Next: [how apps run](running-apps.md). Back to [Develop Qubix OS](../README.md).

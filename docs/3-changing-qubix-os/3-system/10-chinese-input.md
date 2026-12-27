# Chinese Input

Every text field takes Simplified Chinese, typed as **Pinyin**, its spelling in Latin letters.
Source: [input_method.zig](../../../kit/input_method.zig), [pinyin_client.zig](../../../kit/pinyin_client.zig) and
[system/pinyin](../../../system/pinyin).

| A Word in Editor | A Sentence, with Rime | Without Rime, Once |
| --- | --- | --- |
| ![Editor has the spelling nihao, with six candidates above the line.](../../pictures/editor-pinyin.png) | ![The spelling has 55 letters. The sentence has the first two rows, and five shorter candidates share the third.](../../pictures/editor-sentence.png) | ![A notice with the apt command is over Editor.](../../pictures/pinyin-notice.png) |

## What It Does Now

### Simplified Chinese Input

**Ctrl+Space** switches a text field between `EN` and `CN`. In `CN` letters spell a word or a sentence, and up to six candidates show beside the cursor.

| Key | What It Does |
| --- | --- |
| 1 to 6, Space | Choose a candidate, or the first one. |
| Fn+Z, Fn+C | Turn the page. |
| Enter | Keep the letters as they are, without submitting the field. |
| Backspace | Take the last letter back. |
| Esc | Drop the word. Only the next Esc leaves the field. |
| Ctrl+Space, in a Word | Nothing switches. The hints say how to finish or cancel first. |

- A candidate can cover the start of the spelling, and the rest stays open. An apostrophe ends a syllable, as in `xi'an`.
- For example, `A`, Ctrl+Space, `nihao`, `1`, Ctrl+Space, `B` gives `A你好B`.
- A spelling has up to 64 letters. Where the line is too narrow, its end shows.
- It works in Search, Editor, the forms of Files, Calculator, Messages, Keyboard's macros, Infrared's names, the Store, Terminal and so SSH, the
  prompts of the [language apps](../4-apps/22-programming-languages.md), the catalogue and the first-time setup. Your app has it in every `kit.TextField`.
- [Typing](../../1-using-qubix-os/4-typing.md) has the guide for users, with how to add the larger dictionary.

## Decisions

| Choice | Why |
| --- | --- |
| The words come from **Rime** (librime), a library for Chinese input. | It makes whole sentences and learns the user's words, all on the device. |
| The package of Qubix OS depends on Rime and Debian's data, Luna Pinyin. | Whole sentences work from the start, and nobody has to find a command first. It takes 47 MB. |
| Luna Pinyin is the default, and Rime-ice is a choice. | Luna Pinyin is one result behind Rime-ice, and takes a quarter of the memory. |
| `qubix rime-ice install` downloads the version that its makers prepared, and knows its checksum. | Preparing it needs 800 MB of memory, more than the device has. One command works for everybody, whatever computer they have. |
| It tries the new dictionary in a folder of its own first. | A broken or newer file must not take Chinese input away. |
| Installing the new dictionary changes nothing until it is complete and tried. The old one comes back if anything fails, and at the next command after the power went. | A full disk or an empty battery must not take Chinese input away. |
| Files that the user added stay, also beside those of the dictionary, and also when it is removed. So do the learned words and `custom_phrase.txt`. | They are the user's. |
| Rime is a program of its own, for all apps. | Its memory is taken once, and only while someone types Chinese. |
| The kit keeps a small dictionary. | It answers at once, and goes on without Rime, or while its program starts, hangs or fails. |
| A candidate is never cut. | You couldn't tell which one you choose. When two rows of three are too narrow, the first gets one or two lines of its own, and the page may hold fewer than six. |
| A password field has no input method. | Nothing of a password is shown, sent or learned. |

Thirty words, phrases and sentences were typed into each dictionary. This is how often the right result came first, measured in a container with
Debian 13 on an arm64 computer:

| Dictionary | Right of 30 | Memory |
| --- | --- | --- |
| The Small One of the Kit | 7 | Part of Each App |
| **Rime with Luna Pinyin** | 25 | 14 MB at the Start, 25 MB After Typing |
| Rime with rime-ice | 26 | 50 MB at the Start, Up to 100 MB After Typing |

## How It Works

```text
app: input_method.zig ── pinyin_client.zig ══ pinyin.sock ══ server.zig ── rime.zig ── librime.so.1
      draws, takes keys    asks, never waits    lines of text    one for all apps
```

### The Protocol

The program [`qubix-pinyin`](../../../system/pinyin/main.zig) and the apps send lines of text through a Unix socket, `pinyin.sock` in
`$XDG_RUNTIME_DIR/qubix`, which only the user can open. [pinyin_protocol.zig](../../../kit/pinyin_protocol.zig) has the format:

| Line | What It Says |
| --- | --- |
| `spell 7<tab>nihao` | Question 7 asks for words for these letters. |
| `words 7<tab>5 你好<tab>2 你` | The answer has each word with the number of letters it uses. |
| `learn<tab>zhang 张<tab>yu 煜` | This is what the user chose. |

### The App Never Waits for the Program

A question holds the whole spelling, so any program can answer it. The runtime draws the words of the small dictionary, looks for the answer every
10 ms and draws again. While an answer is on its way, a frame waits up to 25 ms, so that the words don't flash. The next key waits up to
100 ms, so that a quick `1` chooses what the answer shows. After a slow answer nothing waits until one is quick again. A page that the user has
turned doesn't change.

### One Program for All

1. The client starts `qubix-pinyin` when a field switches to `CN` and nobody listens. The system says where it is in `QUBIX_PINYIN`.
2. The program goes on in a process of its own, and takes a lock on a file beside the socket. Of two that start at once, the second finds the first and
   ends.
3. It ends after three minutes without a question. The next letter starts it again.

| What Goes Wrong | What Happens |
| --- | --- |
| The program crashes. | The client starts it again and asks for the same spelling. |
| It crashes a third time, answers nonsense, or gives no answer for five seconds. | The client leaves it alone for 30 seconds, and the small dictionary goes on. |
| The library takes ten seconds for one question. | The program ends itself. |

### Librime

It is opened while the program runs, with `dlopen`, so Qubix OS builds without it, and the test copy runs where it is missing. That needs the system's C library, so `qubix-pinyin` is the one Zig
program for the device that is linked to glibc. It uses data that is prepared already, as in Debian's package, and never prepares any: that takes many
times the memory. The makers of Rime-ice offer it prepared by a newer librime, 1.17, and Debian's 1.13 reads it.
[rime-ice](../../../packaging/rime-ice) takes only the parts from the file that Rime opens. A file that lacks one of the needed parts is refused. Its extras, such as dates, need the Lua plugin for librime, which the package
recommends. The words come without it too.

### The Folder of the Larger Dictionary

Rime-ice is in `~/.local/share/qubix/rime`. `qubix rime-ice` manages these places in it:

| Place | What Happens to It |
| --- | --- |
| `build`, `lua`, `opencc`, `en_dicts` and `LICENSE` | They are replaced as a whole. `rime-ice.files` lists which files came with the dictionary, and says at its end how many they are. Any other file there is the user's, and is taken along. A Rime-ice from before this list has none, so its first update replaces these folders completely. |
| `custom_phrase.txt` | It comes with the first installation, and is never changed after that. |
| `*.userdb`, with the Learned Words, and Everything Else | It isn't touched. |

An installation prepares the new dictionary in a folder beside this one. Then the old parts move to `rime-ice.old` there, and the new ones to their places. The
file `moved-out` marks the moment in between and names the old parts, so the script knows after an interruption which of them to put back, also when
putting them back was interrupted. If the list or a folder can't be read, it isn't clear which files are the user's, and the script stops before anything moves.
It does the same when the list isn't whole, that is without the schema of Rime-ice or without its last line, and when a file of the user and a folder of the new dictionary have the same place. A change that the user made *in* a file of the dictionary is lost with an update.

On macOS it looks for librime from Homebrew and Squirrel, and shows no notice. Windows and the browser have the small dictionary only. The dictionaries
and the Chinese font are listed in the [README](../../../README.md#licence).

### Passwords

A `TextField` from `initSecret` has its input method off, so no letter of it reaches the client. Terminal can't know that a program asks for a password, so
stay in `EN` there.

## Tested

- **The Script of the Dictionary:** `dune test` runs it with stand-ins for `unzip` and the programs of the device. Each move of the replacement fails once, and is once cut off as if the power went.
- **Headless:** The tests run the program with a [stand-in](../../../system/pinyin/stand_in.zig) for librime that crashes or is missing on demand. One
  more test uses librime where it is installed. With `QUBIX_CLOCK=manual` the client stays off, so tests see the same words everywhere.
- **On the Device:** The packages of Debian work. The first start takes 0.5 s and a key 11 to 60 ms
  ([measured](../5-hardware.md#checked-on-a-device)). `qubix-pinyin --check` says which version it finds and tries 30 examples.
- **Rime-ice on the Device:** `qubix rime-ice install` worked on Dec 22, 2026, and 26 of the 30 examples were right. The numbers are in the same table.
- **Rime-ice in a Container:** 24 checks ran with Debian 13. They cover the download, a file, one prepared in a container on macOS, a wrong file, a file that is cut, a
  broken dictionary, and removing it. The guide's commands for Windows, Fedora and Arch Linux **haven't been tried**.

**Next:** [First Start](11-first-start.md) · **Back:** [Changing Qubix OS](../README.md)

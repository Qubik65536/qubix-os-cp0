# Typing

This page says how to type capitals, symbols and Chinese, how to copy and paste, and how to use a keyboard of your own.

## Capitals, Symbols and Orange Keys

Each key has up to three legends: the key itself, **orange** with **Fn**, and **blue** with **Sym**.

| To Type | What to Do |
| --- | --- |
| A Capital | Press Shift and the letter. |
| `!@#$%^&*()` | Press Shift and a number, as on a full keyboard. |
| A Blue Symbol, Such as `+` | Press Sym and the key, here T. `!` to `)` are on Sym and the numbers too. |
| An Orange Key, Such as F6 | Press Fn and the key, here 6. |

You can use Shift, Sym and Fn in three ways:

- **Hold** it, and press the other key.
- **Tap** it. It counts for the next key only.
- **Tap it twice** to lock it. Tap it again to unlock it.

Ctrl has to be held. In official apps Shift and a number types the number: use Sym there.

| Orange Keys | With Fn |
| --- | --- |
| 1 to 0, O, P | F1 to F10, F11, F12 |
| F X Z C | Up, Down, Left, Right |
| K N | Home, End |
| L M | Page Up, Page Down |
| Backspace | Delete |
| B | Insert |
| Q · W E | Play or Pause · Previous Song, Next Song |

Sound, brightness, help and pictures of the screen are in
[Keys That Work Everywhere](2-first-steps.md#keys-that-work-everywhere).

## Chinese

Press **Ctrl+Space** in any text field to switch between English (`EN`) and Simplified Chinese (`CN`). The title shows
which one is on. You type Pinyin, the spelling of Chinese in Latin letters.

![In Editor, nihao is spelled, with six candidates above the line.](../pictures/editor-pinyin.png)

1. Type the Pinyin, such as `nihao`. A box shows the words that fit.
2. Press **1** to **6** to choose a word, or **Space** for the first. **Fn+Z** and **Fn+C** turn the page.

| Key While You Spell | What It Does |
| --- | --- |
| **Enter** | Keep the letters as you typed them. |
| **Esc** | Drop the letters. |
| **Backspace** | Take back the last letter. |
| **'** | Separate syllables: `xi'an` is 西安, and `xian` is 先. |

You can choose a word for the first letters and go on with the rest. Finish a word before you switch back to
English. Password fields type English only.

### Whole Sentences

Type the Pinyin of a whole sentence, without spaces, and choose it with one key. **Rime** finds it, a program for Chinese input that comes with
Qubix OS. You don't need to set anything up.

![In Editor, a long spelling has the whole sentence as its first candidate.](../pictures/editor-sentence.png)

- **Privacy:** Rime works on the device alone. It learns the words you choose, in `~/.local/share/qubix/rime`. Delete
  that folder to make it forget them.
- **Memory:** It takes about 25 MB, once for all apps, from when you switch to `CN` until three minutes after your last Chinese
  word. The next word starts it again.
- **If you see a notice that Rime is missing,** type the command that it shows in Terminal. Until then a small dictionary of single words helps out.
- **Check It:** `/usr/lib/qubix/qubix-pinyin --check` in Terminal says which version it found and tries 30 examples.

The [larger dictionary](#a-larger-chinese-dictionary) Rime-ice knows more new words. You don't need it.

## Copy and Paste

All apps share one clipboard for text. It holds up to 256 KiB, and is empty again after a restart.

- **In Editor:** Press Ctrl+M to set a mark, move, then Ctrl+C to copy or Ctrl+X to cut. Without a mark they take the
  whole line. Ctrl+V pastes.
- **In Terminal:** Ctrl+V pastes. Programs in Terminal, also on another computer over SSH, can copy to the clipboard if
  they use the escape sequence OSC 52.
- **In Files** the same keys work for files and folders. They have a place of their own, so copying a file leaves the
  copied text alone. See [Files](6-apps/01-files.md).

## A Keyboard over USB or Bluetooth

1. **USB:** Set the side switch to **Host** and plug the keyboard into a USB port.
   **Bluetooth:** [Pair it in Settings](5-settings.md#pair-a-bluetooth-device).
2. Type. It works in every app, also in official ones, beside the keys of the device.

> [!NOTE]
> No real USB or Bluetooth keyboard has been tried yet, only a simulated one on the device.

| On the Keyboard | What It Does on the Device |
| --- | --- |
| Arrows, Home, End, Page Up and Down, Delete, F1 to F12 | They do the same. |
| The **Logo Key** (Windows, Command) | It is **Fn**: logo+Tab switches apps, and logo+H opens the help. |
| **PrtSc** | It is Fn+J, and saves a picture of the screen. |
| Volume and Media Keys | They do the same as the orange keys. |
| Esc and Tab, Held for 3 Seconds | They go Home and lock the screen, as the keys of the device do. |

- **Caps Lock** works, and its light too. The number pad always types digits.
- Only the US layout works so far.
- **Turn it off** in Settings, Keys, **External Keyboards**. While it is on, Qubix OS takes the keyboard for itself, so a
  desktop on an HDMI screen gets nothing from it.

![In Settings, Keys, Key Repeat and External Keyboards are both on.](../pictures/settings-keys.png)

To use the device as a keyboard for your computer, see [Keyboard](6-apps/09-keyboard.md).

## A Larger Chinese Dictionary

[Rime-ice](https://github.com/iDvel/rime-ice) is a larger dictionary for [Rime](#whole-sentences), made by other people. It knows more new words, names and
emoji. You can add it with one command, and go back at any time.

| | Luna Pinyin, Which Comes with Qubix OS | Rime-ice |
| --- | --- | --- |
| Right at Once, of 30 Examples | 25 | 26 |
| Storage | 47 MB | 74 MB More |
| Memory While You Type Chinese | 25 MB | 80 MB |

The device has 512 MB of memory for everything, so stay with Luna Pinyin if you keep many apps open.

### On the Device

1. Connect the device to the internet.
2. Type this in Terminal:

   ```sh
   qubix rime-ice install
   ```

   It downloads 47 MB, checks the file and tries the dictionary.
3. Wait for `Rime-ice is in use now.` The next Chinese word comes from it.

| Command | What It Does |
| --- | --- |
| `qubix rime-ice status` | It says which dictionary is in use. |
| `qubix rime-ice remove` | It goes back to Luna Pinyin. The words that you taught it stay. |

**For an update,** type `qubix rime-ice install` again. If it fails, the dictionary from before is still in use. If the device goes off in the middle,
type it once more: the command first brings the dictionary from before back.

The dictionary is in `~/.local/share/qubix/rime`. Its folders `build`, `lua`, `opencc` and `en_dicts` are replaced by an update, and changes in their files are
lost. Files that you add there stay, and so do `custom_phrase.txt` and the words that you taught it. If the command can't tell which files are yours, it says so
and changes nothing. That happens when its list `rime-ice.files` is damaged, or when the new dictionary has a folder where you have a file. The message says what to do.
If you installed Rime-ice with a
test version of Qubix OS from before the first release, 0.1.0, copy your own files out of the four folders before you update it.

### With a Computer

This is for a device without internet, or for a newer Rime-ice. It is the same on **Windows, macOS and every Linux**: you only download a file
and copy it. Nothing needs to be prepared on the computer.

1. In your browser, open the [releases of Rime-ice](https://github.com/iDvel/rime-ice/releases). Download **`full_compiled.zip`** from the newest one that has it.
   Don't unpack it. On a Mac, Safari may unpack it by itself: use another browser, or turn off "Open safe files after downloading" in its settings.
2. Copy the file to the device in one of these ways. [Install Qubix OS](1-install.md#what-you-need) explains both:

   | Way | What to Do |
   | --- | --- |
   | Wi-Fi, with SSH | Type `scp full_compiled.zip ada@192.0.2.7:` in the folder of the file. Windows 10 and later, macOS and Linux have `scp`. |
   | USB, with ADB | Type `adb push full_compiled.zip /var/tmp/`. The file is then `/var/tmp/full_compiled.zip` on the device. |

3. Type this in Terminal on the device, with the place of the file:

   ```sh
   qubix rime-ice install ~/full_compiled.zip
   ```

4. Delete the file on the device when it works.

### With Your Own Words

You only need this to change the dictionary itself. Rime-ice must then be prepared again, which takes 800 MB of memory, so do it on a computer.
A container, a small Linux that runs inside your system, does the work, and is the same everywhere.

1. Install a program for containers:

   | System | What to Install |
   | --- | --- |
   | Windows | [Docker Desktop](https://docs.docker.com/desktop/setup/install/windows-install/) |
   | macOS | [Docker Desktop](https://docs.docker.com/desktop/setup/install/mac-install/) or [OrbStack](https://orbstack.dev) |
   | Debian and Ubuntu | `sudo apt install podman` |
   | Fedora | `sudo dnf install podman` |
   | Arch Linux | `sudo pacman -S podman` |

2. [Download Rime-ice](https://github.com/iDvel/rime-ice/archive/refs/heads/main.zip) and unpack it. Change its files, such as `cn_dicts/ext.dict.yaml`.
3. Open a command line in the unpacked folder, and type this as one line. With Podman, write `podman` instead of `docker`, and `docker.io/debian:13` instead of `debian:13`.

   ```sh
   docker run --rm -v "${PWD}:/rime" -w /rime debian:13 sh -c "apt-get update && apt-get install -y --no-install-recommends librime-bin librime-plugin-lua rime-data-luna-pinyin zip && rime_deployer --build /rime /usr/share/rime-data /rime/build && zip -qr my-rime-ice.zip build lua opencc en_dicts/cn_en.txt custom_phrase.txt LICENSE"
   ```

   The line is the same for Linux, macOS and PowerShell on Windows. So far it was tried on macOS only. On Fedora, write `:/rime:Z` instead of `:/rime` behind `${PWD}`.
4. The folder now has `my-rime-ice.zip`. Copy and install it [as above](#with-a-computer), from step 2.

**Next:** [Settings](5-settings.md) · **Back:** [Using Qubix OS](README.md)

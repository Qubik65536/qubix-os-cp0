# Typing

How to type capitals, symbols and Chinese, copy and paste, and use a keyboard of your own.

## Capitals, Symbols and Orange Keys

Each key has up to three legends: the key itself, **orange** with **Fn**, and **blue** with **Sym**.

| To Type | Press |
| --- | --- |
| A Capital | Shift and the letter. |
| A blue symbol, such as `!`. | Sym and the key, here 1. |
| An orange key, such as F6. | Fn and the key, here 6. |

You can use Shift, Sym and Fn in three ways:

- **Hold** it, and press the other key.
- **Tap** it. It counts for the next key only.
- **Tap it twice** to lock it. Tap it again to unlock it.

Ctrl has to be held.

| Orange Keys | With Fn |
| --- | --- |
| 1 To 0, O, P | F1 to F10, F11, F12. |
| F X Z C | Up, down, left, right. |
| K N | Home, End |
| L M | Page Up, Page Down. |
| Backspace | Delete |
| B | Insert |
| Q · W E | Play or pause · previous and next song. |

Sound, brightness, help and pictures of the screen are in
[Keys that work everywhere](2-first-steps.md#keys-that-work-everywhere).

## Chinese

Press **Ctrl+Space** in any text field to switch between English (`EN`) and Simplified Chinese (`CN`). The title shows
which one is on. You type Pinyin, the spelling of Chinese in Latin letters.

![nihao spelled in Editor, with six candidates above the line](../pictures/editor-pinyin.png)

1. Type the Pinyin, such as `nihao`. A box shows the words that fit.
2. Press **1** to **6** to choose a word, or **Space** for the first. **Fn+Z** and **Fn+C** turn the page.

| Key While You Spell | What It Does |
| --- | --- |
| **Enter** | Keeps the letters as you typed them. |
| **Esc** | Drops Them |
| **Backspace** | Takes back the last one. |
| **'** | Separates syllables: `xi'an` is 西安, and `xian` is 先. |

You can choose a word for the first letters and go on with the rest. Finish a word before you switch back to
English. Password fields type English only.

### Whole Sentences

Qubix OS has a small dictionary for single words. For sentences, install Rime once, a program for Chinese input:

1. Connect the device to the internet.
2. Type this in Terminal, and your password when it asks:

   ```sh
   sudo apt install librime1t64 rime-data-luna-pinyin
   ```

3. Close the app where you want to type, and open it again.

![A long spelling in Editor with the whole sentence as the first candidate](../pictures/editor-sentence.png)

- **Space:** this takes 147 MB of the SD card. With `--no-install-recommends` after `install` it is 47 MB, with the
  same results.
- **Privacy:** Rime works on the device alone. It learns the words you choose, in `~/.local/share/qubix/rime`. Delete
  that folder to make it forget them.
- **Memory:** about 25 MB, once for all apps, from when you switch to `CN` until three minutes after your last Chinese
  word. The next word starts it again.
- **Check it:** `/usr/lib/qubix/qubix-pinyin --check` in Terminal says which version it found and tries 30 examples.

A [larger dictionary](#a-larger-chinese-dictionary) knows more new words. You don't need it.

## Copy and Paste

All apps share one clipboard for text. It holds up to 256 KiB, and is empty again after a restart.

- **In Editor:** press Ctrl+M to set a mark, move, then Ctrl+C to copy or Ctrl+X to cut. Without a mark they take the
  whole line. Ctrl+V pastes.
- **In Terminal:** Ctrl+V pastes. Programs in Terminal, also on another computer over SSH, can copy to the clipboard if
  they use the escape sequence OSC 52.
- **In Files** the same keys work for files and folders. They have a place of their own, so copying a file leaves the
  copied text alone. See [Files](6-apps/01-files.md).

## A Keyboard over USB or Bluetooth

1. **USB:** set the side switch to **Host** and plug the keyboard into a USB port.
   **Bluetooth:** [pair it in Settings](5-settings.md#pair-a-bluetooth-device).
2. Type. It works in every app, also in official ones, beside the keys of the device.

> [!NOTE]
> No real USB or Bluetooth keyboard has been tried yet, only a simulated one on the device.

| On the Keyboard | On the Device |
| --- | --- |
| Arrows, Home, End, Page Up and Down, Delete, F1 to F12. | The Same |
| The **logo key** (Windows, Command). | **Fn**: logo+Tab switches apps, logo+H is help. |
| **PrtSc** | Fn+J: a picture of the screen. |
| Volume and media keys. | The orange keys. |
| Esc and Tab, held for 3 seconds. | Go Home and lock the screen, as on the device. |

- **Caps Lock** works, and its light too. The number pad always types digits.
- Only the US layout works so far.
- **Turn it off** in Settings, Keys, **External keyboards**. While it is on, Qubix OS takes the keyboard for itself, so a
  desktop on an HDMI screen gets nothing from it.

![Settings, Keys: key repeat and external keyboards, both on](../pictures/settings-keys.png)

To use the device as a keyboard for your computer, see [Keyboard](6-apps/09-keyboard.md).

## A Larger Chinese Dictionary

[rime-ice](https://github.com/iDvel/rime-ice) is an optional dictionary for [Rime](#whole-sentences). It takes 140 MB of
the SD card and up to 100 MB of memory. Preparing it needs 800 MB of memory, so do that on a computer with Debian 13, not
on the device.

1. On the computer:

   ```sh
   sudo apt install git librime-bin librime-plugin-lua rime-data-luna-pinyin
   git clone --depth 1 https://github.com/iDvel/rime-ice rime
   printf 'patch:\n  schema_list:\n    - schema: rime_ice\n' > rime/default.custom.yaml
   rime_deployer --build rime /usr/share/rime-data rime/build
   ```

2. Copy the folder `rime` to `~/.local/share/qubix/rime` on the device.
3. In Terminal on the device, type `sudo apt install librime-plugin-lua`.

**Next:** [Settings](5-settings.md) · **Back:** [Using Qubix OS](README.md)

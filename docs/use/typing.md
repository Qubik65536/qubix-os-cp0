# Typing

Each key has up to three legends: the key itself, **orange** with **Fn**, and **blue** with
**Sym**.

| To type | Press |
| --- | --- |
| a capital | Shift and the letter |
| a blue symbol, such as `!` | Sym and the key, here 1 |
| an orange key, such as F6 | Fn and the key, here 6 |

You can use Shift, Sym and Fn in three ways: **hold** it with the other key, **tap** it for the
next key only, or **tap it twice** to lock it until you tap it again. Ctrl has to be held.

**Chinese.** Press **Ctrl+Space** in any text field to switch between English (`EN`) and
Simplified Chinese (`CN`). The title shows which one is on.

![nihao spelled in Editor, with six candidates above the line](../pictures/editor-pinyin.png)

1. Type the Pinyin, such as `nihao`.
2. Press **1** to **6** to choose a word, or Space for the first. **Fn+Z** and **Fn+C** turn the
   page.
3. Enter keeps the letters as you typed them. Esc drops them.

You can choose a word for the first letters and go on with the rest. An apostrophe separates
syllables: `xi'an` is 西安, and `xian` is 先. Password fields type English only.

**Whole sentences.** Qubix has a small dictionary for single words. For sentences, install Rime
once, in Terminal, and then open the app again:

    sudo apt install librime1t64 rime-data-luna-pinyin

This takes 147 MB of the SD card. With `--no-install-recommends` after `install` it is 47 MB, with
the same results.

![A long spelling in Editor with the whole sentence as the first candidate](../pictures/editor-sentence.png)

Rime works on the device alone and learns the words you choose, in `~/.local/share/qubix/rime`.
Delete that folder to make it forget them. It takes about 25 MB of memory, once for all apps,
from when you switch to `CN` until three minutes after your last Chinese word. The next word
starts it again. `/usr/lib/qubix/qubix-pinyin --check` says which version it found and tries 30 examples.

*Optional:* a [larger dictionary](#a-larger-chinese-dictionary) knows more new words.

### A keyboard over USB or Bluetooth

Plug it into a USB port, with the side switch on **Host**, or pair it in Settings, Wireless, Bluetooth
devices. It types in every app at once, also in official ones, beside the keys of the device.

![Settings, Keys: key repeat and external keyboards, both on](../pictures/settings-keys.png)

| On the keyboard | On the device |
| --- | --- |
| Arrows, Home, End, Page Up and Down, Delete, F1 to F12 | the same |
| the **logo key** (Windows, Command) | **Fn**: logo+Tab switches apps, logo+H is help |
| **PrtSc** | Fn+J: a picture of the screen |
| volume and media keys | the orange keys |
| Esc and Tab, held for 3 seconds | go Home and lock the screen, as on the device |

- **Caps Lock** works, and its light too. The number pad always types digits.
- **Turn it off** in Settings, Keys, External keyboards. While it is on, Qubix takes the keyboard for itself, so a
  desktop on an HDMI screen gets nothing from it.
- **Not yet:** layouts other than US. No real USB or Bluetooth keyboard has been tried, only a simulated one on the device.

## Copy and paste

All apps share one clipboard for text.

- In **Editor**, press Ctrl+M to set a mark, move, then Ctrl+C to copy or Ctrl+X to cut. Without
  a mark they take the whole line. Ctrl+V pastes.
- In **Terminal**, Ctrl+V pastes what Editor copied. Programs in Terminal, also on another
  computer over SSH, can copy to the clipboard if they use the escape sequence OSC 52.
- **Files** has the same keys for files and folders. They have a place of their own, so copying a
  file leaves the copied text alone. See [Files](apps/files.md).

## A larger Chinese dictionary

[rime-ice](https://github.com/iDvel/rime-ice) is an optional dictionary for [Rime](#typing). It knows more new
words. It takes 140 MB of the SD card and up to 100 MB of memory. Preparing it needs 800 MB of memory, so do
that on a computer with Debian 13, not on the device:

    sudo apt install git librime-bin librime-plugin-lua rime-data-luna-pinyin
    git clone --depth 1 https://github.com/iDvel/rime-ice rime
    printf 'patch:\n  schema_list:\n    - schema: rime_ice\n' > rime/default.custom.yaml
    rime_deployer --build rime /usr/share/rime-data rime/build

Copy the folder `rime` to `~/.local/share/qubix/rime` on the device, and install
`librime-plugin-lua` there too.

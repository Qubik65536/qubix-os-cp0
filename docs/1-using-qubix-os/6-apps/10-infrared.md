# Infrared

![The remote TV has six buttons. Mute is selected and empty, ready to learn.](../../pictures/infrared.png)

Infrared makes the device a remote control for a television or another machine. It learns the buttons from your old remote.

## Keys

| Key | What It Does |
| --- | --- |
| **F X Z C** | Choose a button. |
| **Enter** | Send it. Hold it to go on, such as for the volume. |
| **L** | Learn the button. |
| **R** | Rename the button and the remote. |
| **N** · **Tab** | Go to the next page or the next remote. |
| **M** | Open the menu to add, clear or delete something. |
| **Esc** | Leave Infrared. |

## How To

### Learn a Button

1. Choose an empty button. Below it says `New`.
2. Press **L**.
3. Point your old remote at the device, and press the button on it. The bottom line shows what arrived.
4. Press **Enter** to save. **L** tries again, and Esc cancels.

### Use the Examples

The first start has two invented remotes, TV and Sound. Their buttons say `Example`. Your television doesn't know these codes, but another machine nearby may
obey one.

1. To make them your own, learn each button as above. A button that you learned has `NEC` or `Raw` below its name.
2. To try an example, press **Enter**. A question comes, and **Cancel** is selected. Press **C** for **Send**, then **Enter**. Infrared doesn't ask again
   until you open it the next time.

### Rename a Button or a Remote

1. Choose the button and press **R**.
2. Type its name, which is one word. **Fn+X** goes to the name of the remote.
3. Press **Enter**. It saves both names.

### Add a Remote or a Page

1. Press **M**.
2. Choose **New Remote** or **New Page** with F and X, and press **Enter**.

The same menu clears a button, and deletes a page or a remote. It asks first, and **Cancel** is selected. A learned button can't be brought
back: you need the old remote to learn it again.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `It's empty. Press L to learn it.` | Nothing is saved on this button yet. |
| `It's an example. L learns yours.` | The code of this button is invented. [Learn the button](#learn-a-button). |
| `No Infrared Transmitter` or `No Infrared Receiver` | Infrared can't find that part. The check below says more. |
| You see `No Permission for` and a name. | Your user may not use infrared. Type `sudo usermod -aG video $USER` in [Terminal](21-terminal.md), and restart the device. |
| You see `Check line` and a number. | That line of `infrared.conf` has a mistake. Correct it in [Editor](02-editor.md), and go back to Infrared. |
| `infrared.conf can't be read.` | Your remotes are still in the file, and Infrared changes nothing in it. Repair it, such as its permissions. A file over 1 MiB can't be read either. |
| `infrared.conf was read again.` | The file was changed, such as in Editor. You now see what is in it. |
| `infrared.conf was changed elsewhere.` and the name of another file | The file was changed while you changed something in Infrared. Both are kept: your remotes with your change are in the other file. Copy what you need into `infrared.conf` with [Editor](02-editor.md). |

`/usr/lib/qubix/qubix-infrared --check` in Terminal says what it finds. Then press a button of a remote within five
seconds.

## Good to Know

- **Limits:** Infrared keeps six remotes, with four pages of six buttons each. A held button sends for up to 30 seconds.
- **The transmitter and the receiver** are built in.
- **File:** Your remotes are in `~/.config/qubix/infrared.conf`. You can change it in Editor, also while Infrared is open.

## Not Yet

It hasn't been tried with a real remote.

**Next:** [GPS](11-gps.md) · **Back:** [The Apps](README.md)

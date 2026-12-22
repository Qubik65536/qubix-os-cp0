# SSH

![Workshop and Media are pinned above the alphabetical list, and Media is selected.](../../pictures/ssh.png)

SSH opens the command line of another computer over the network. The app lists the computers that you saved, and opens them in
[Terminal](21-terminal.md).

## Keys

| Key | What It Does |
| --- | --- |
| **F X** | Choose a computer. |
| **Enter** | Connect to it. |
| **P** | Pin it to the top, or take the pin away. |
| **Esc** | Leave SSH. |

## How To

### Add a Computer

The list is a text file, `~/.ssh/config`. You write it once.

1. In [Terminal](21-terminal.md) type `mkdir -p ~/.ssh` and then `touch ~/.ssh/config`.
2. In [Files](01-files.md) press **.** to see hidden files. Open `.ssh`, then `config`. It opens in [Editor](02-editor.md).
3. Press **Enter** and type these lines, with your own values:

   ```text
   Host workshop
       HostName 192.0.2.10
       User ada
   ```

   **Host** is the name in the list, **HostName** the address, and **User** your user there.
4. Press **Ctrl+S**, then open SSH.

### Connect

1. Choose the computer and press **Enter**. Terminal opens.
2. The first time, SSH asks whether you know this computer. Type `yes`.
3. Type your password for that computer. Nothing shows while you type.
4. To end, type `exit`.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There is no ~/.ssh/config yet.` or `There are no saved connections.` | Add a computer, as above. |
| A computer is missing in the list. | Lines with `Include`, `Match` or a `*` in the name don't count. |
| Terminal says that it can't connect. | See in [Network](18-network.md) whether you are online, and whether the address is right. |

## Good to Know

- **Files:** The computers are in `~/.ssh/config`, and the pins in `~/.config/qubix/ssh-pins`.
- **Limits:** The list has up to 128 computers.

## Not Yet

- You can't add a computer in the app, and the list leaves out `Include` lines.
- It hasn't been tried with a real server.

**Next:** [Tailscale](20-tailscale.md) · **Back:** [The Apps](README.md)

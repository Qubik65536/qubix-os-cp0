# SSH

![Workshop and Media pinned above the alphabetical list, Media selected](../../pictures/ssh.png)

SSH opens the command line of another computer over the network. The app lists the computers that you saved, and opens them in
[Terminal](terminal.md).

## Keys

| Key | What it does |
| --- | --- |
| **F X** | choose a computer |
| **Enter** | connect to it |
| **P** | pin it to the top, or take the pin away |
| **Esc** | leave SSH |

## How to

### Add a computer

The list is a text file, `~/.ssh/config`. You write it once.

1. In [Terminal](terminal.md) type `mkdir -p ~/.ssh` and then `touch ~/.ssh/config`.
2. In [Files](files.md) press **.** to see hidden files. Open `.ssh`, then `config`. It opens in [Editor](editor.md).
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

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `No ~/.ssh/config yet.` or `No saved connections.` | Add a computer, as above |
| A computer is missing in the list | Lines with `Include`, `Match` or a `*` in the name don't count |
| Terminal says that it can't connect | See in [Network](network.md) whether you are online, and whether the address is right |

## Good to know

- **Files:** `~/.ssh/config`, and the pins in `~/.config/qubix/ssh-pins`.
- **Limits:** 128 computers.

## Not yet

- Adding a computer in the app, and `Include` lines.
- It hasn't been tried with a real server.

Next: [Tailscale](tailscale.md) · Back to [The apps](README.md)

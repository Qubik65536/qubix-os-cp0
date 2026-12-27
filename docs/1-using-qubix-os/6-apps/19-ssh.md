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
2. The first time, SSH shows a **fingerprint** and asks whether to go on. [Compare it](#compare-the-fingerprint) before you type `yes`.
3. Type your password for that computer. Nothing shows while you type.
4. To end, type `exit`.

### Compare the Fingerprint

A fingerprint is a short code for the key of a computer, such as `SHA256:` and 43 letters and digits. It shows that you reached your
computer, and not another one in between that wants your password.

1. Get the fingerprint in a way that you trust. For your own computer, sit down at it and type this. For somebody else's, ask the person who
   runs it, or look at their web site.

   ```sh
   ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
   ```

2. Compare the whole code with the one in Terminal. Terminal also names the kind of key, such as `ED25519`. For another kind, use the file with that name.
3. If they are the same, type `yes`. SSH remembers the key and doesn't ask again. You can also type the fingerprint in place of `yes`. SSH then
   compares it for you.
4. If they differ, or you can't compare them, type `no`. Don't type your password.

**If you see `REMOTE HOST IDENTIFICATION HAS CHANGED!`,** stop. SSH doesn't connect. The computer may have been set up again, or somebody is in
between. Ask the person who runs it whether the key is new, and compare the new fingerprint as above. Only then remove the old key with the
command `ssh-keygen -R` that the message shows.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There is no ~/.ssh/config yet.` or `There are no saved connections.` | Add a computer, as above. |
| A computer is missing in the list. | Lines with `Include`, `Match` or a `*` in the name don't count. |
| `The pins can't be read.` | Your pins are still in their file, and SSH changes nothing in it. Repair `~/.config/qubix/ssh-pins`, such as its permissions, and open SSH again. Until then new pins last only until you leave. |
| `Full. Edit ~/.config/qubix/ssh-pins.` | There are 128 pins already, also of computers that aren't in the list anymore. Open this file, and delete the lines of computers that you no longer have. |
| `The end of ~/.ssh/config isn't read.` | The file is longer than 64 KiB, and the list shows the computers up to there. The others still work with `ssh` in Terminal. |
| You see `REMOTE HOST IDENTIFICATION HAS CHANGED!` | Stop, and [compare the fingerprint](#compare-the-fingerprint). |
| Terminal says that it can't connect. | See in [Network](18-network.md) whether you are online, and whether the address is right. |

## Good to Know

- **Files:** The computers are in `~/.ssh/config`, and the pins in `~/.config/qubix/ssh-pins`. The keys that SSH remembers are in
  `~/.ssh/known_hosts`.
- **Limits:** The list has up to 128 computers.

## Not Yet

- You can't add a computer in the app, and the list leaves out `Include` lines.
- It hasn't been tried with a real server.

**Next:** [Tailscale](20-tailscale.md) · **Back:** [The Apps](README.md)

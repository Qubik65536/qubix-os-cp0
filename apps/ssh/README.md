# SSH

SSH lists the computers of `~/.ssh/config` and opens the chosen one in Terminal. [How to Use It](../../docs/1-using-qubix-os/6-apps/19-ssh.md) ·
[Design and Decisions](../../docs/3-changing-qubix-os/4-apps/04-network-ssh-and-tailscale.md#ssh)

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It finds the home folder, the pins file and Terminal, and starts the app. |
| [src/config.zig](src/config.zig) | It reads the computers from the configuration of OpenSSH. |
| [src/pins.zig](src/pins.zig) | It reads and writes the pinned names. |
| [src/shell.zig](src/shell.zig) | It builds the command line for Terminal. |
| [src/screen.zig](src/screen.zig) | It has the list and the keys. |
| [sample](sample) | It is a home folder with invented computers. |

## How It Works

1. The app reads `~/.ssh/config` and the pins.
2. It shows the pinned computers in the order of their pins, and then the others by the alphabet.
3. Enter opens `qubix-terminal`, which lies in the same folder as this app, with one argument, such as `ssh Media`.
4. Terminal runs the command. When it quits, the app reads both files again.

The app has no code for the SSH protocol. The program `ssh` makes the connection, and asks for passwords and keys in Terminal. It looks the name up in the configuration itself, so every option there counts. It also checks the key of the computer: the app never passes `StrictHostKeyChecking` or another option that turns this off.

### Reading the Configuration

- Each name of a `Host` line is one entry. Patterns with `*` or `?`, and names that start with `!` or `-` or have a `%`, are left out.
- `HostName`, `User` and `Port` are read for the list. As in `ssh`, the first value counts, from all blocks whose patterns match the name.
- In `HostName`, `%h` stands for the name.
- `Include` lines and `Match` blocks are not read, as only `ssh` can evaluate them.

### The Command Line

Terminal gives its argument to `/bin/sh`. Each word with a character that the shell could act on is put between single quotes, so it reaches `ssh` unchanged. When `QUBIX_HOME` moves the home folder, the
command names the configuration with `-F`, because `ssh` itself reads the one in `HOME`.

### In the Background

The app is paused behind other apps. Back in front, it reads the files again and keeps the selected computer.

## Files and Settings

| Name | What It Is For |
| --- | --- |
| `~/.ssh/config` | It has the computers. The app never writes it. |
| `~/.config/qubix/ssh-pins` | It has the pinned names, one in each line. The app writes a new file and renames it, so a failure leaves the old one whole. |
| `/etc/hostname`, `USER` or `LOGNAME` | They give the title, such as `ada@cp0:~/ssh`. |
| `QUBIX_HOME` | It names another home folder. |
| `QUBIX_SSH_PINS` | It names another pins file. |

## Limits

These sizes are fixed, as the app allocates no memory for the list.

| What | Limit |
| --- | --- |
| Computers and Pins | 128 Each |
| The Configuration | 64 KiB |
| A Name | 64 Bytes |
| An Address | 128 Bytes |
| The Command Line | 2,048 Bytes |

With more computers a message says how many are shown. A longer name is left out. Only the lines that are whole within the first 64 KiB of the configuration are read, and a message says that there is more.

## When Something Fails

- **The configuration is missing, empty or cannot be read:** The screen says which of these it is.
- **Terminal is not beside the app:** `Terminal isn't installed.`
- **There are 128 pins already:** P says so and names the file. Pins of computers that the configuration has no more stay in it, as they may come back. Delete their lines there.
- **The pins cannot be saved:** `The pins couldn't be saved.` They count until the files are read again.
- **The pins are there but cannot be read,** or are longer than the app writes: `The pins can't be read.` The app keeps the pins that it knows, and writes nothing until it can read the file. It tries again when it comes to the front.
- **The connection fails:** Terminal keeps the message of `ssh` until a key.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test ssh` | It runs the tests, and then the app without a screen. |
| `zig build`, then `cd emulator && QUBIX_HOME=../apps/ssh/sample cargo run -- ../zig-out/bin/qubix-ssh` | It shows the invented computers in the emulator. |

The tests use the sample, and an empty file in place of Terminal. They check the command line, and give quoted words to a real shell. No test makes a connection.

# Password Prompt

This page says how an app asks for your password, and does a single step as root, the user who may change anything.
Source: [password.zig](../../../kit/password.zig) and [helper.zig](../../../kit/helper.zig).

## What It Does Now

### The Password Prompt

| It Asks | Ctrl+P Shows It | After a Wrong Password |
| --- | --- | --- |
| ![Installing Pocket Dice needs your password. The account is sample, and the field has eight dots.](../../pictures/store-password.png) | ![The same field has sample-1 in it, and the hint is Ctrl+P, Hide.](../../pictures/store-password-shown.png) | ![The field is empty, and the line under it says: Wrong password. 2 tries left.](../../pictures/store-password-wrong.png) |

`kit.Password` is one sheet for all: the Store, [Remove](19-official-apps.md#remove), [Settings](../4-apps/01-settings.md), Keyboard and NFC.
An app first tries its step without a question, since some systems need none and `sudo` remembers a password for some minutes. Only
when that is refused does the sheet open.

- It says what is about to happen, such as `Keyboard over USB needs your password.`, and the account.
- The field shows a dot for each character. When there are more than fit, a number says how many.
- Enter goes on. Esc cancels, and then nothing has changed.
- **Ctrl+P** shows the text and hides it again. Each prompt starts with dots.
- `Wrong password. 2 tries left.` lets you type again. The third wrong one is the last, and the sheet says `Too many wrong passwords.`
- `This user may not use sudo.` and `This system has no sudo.` say that no password would help.
- When the app leaves the front, what was typed is gone, and the sheet says `Type it again.`
- The emulator never asks.

## Decisions

| Choice | Why |
| --- | --- |
| No app runs as root as a whole, and there is no permanent rule for `sudo`. Only single steps do, such as `apt-get` in the Store, the USB port of Keyboard and the overlay of NFC. | The app stays the user's, and so do the files it writes. |
| Ctrl+P shows the text. | On small keys a wrong letter is easy to type and hard to find among dots. Every plain key types, Tab goes to the next field in a form, and Ctrl+S saves elsewhere. |
| Only `sudo` gets the password. The helper and `apt` never do. | The helper's standard input stays what it is: the sign that the app lives. |
| The App Switcher keeps no picture of an app whose prompt holds a password. | After Ctrl+P the picture would show it. |

## How It Works

### A Step That Needs Root

An app runs as the user, and so do the files it writes. What only root may change is done by a **helper**: the app's own program,
started a second time through `sudo -n`, which never asks for a password. Keyboard uses one for its USB port:

| In the App | In the Helper |
| --- | --- |
| `helper.start(io, "usb", .{ .root = true })` runs `sudo -n -- <its own path> --helper usb`. | `kit.helper.serve`, the first line of `main`, runs the step of that name and refuses any other word. |
| `helper.poll()` reads the answer on each tick, without waiting. | It answers with `keeper.ready("3f980000.usb 0 1")` or `keeper.failed("The USB port is in use.")`. |
| `helper.end()` closes the pipe between them. | `keeper.wait` returns false, and the step puts back what it changed. |

- **The way back doesn't depend on the app.** The pipe also closes when the app crashes or is killed.
- **It isn't paused** with an app that leaves the front, because it has a process group of its own.
- **When `sudo` wants a password** the state is `refused`, nothing has changed, and the app [asks](#asking-for-the-password).
- **A step can name a function that puts things right**, `.recover`. The helper then runs the step in a process of its own. When that
  crashes or is killed, the helper runs `recover`, which works from what it finds. If the helper itself is killed, the step still
  ends with the app, and the next one to start looks for leftovers first.

### Asking for the Password

`kit.Password` runs `sudo -S -p '' -v`: `-S` reads the password from the standard input, and `-v` only checks it and runs nothing. Then
the app runs its step with `sudo -n` again, which now works, because `sudo` remembers the password for 15 minutes.

```zig
password: kit.Password = .{},

// The step was refused.
self.password.open(io, .{}, "Installing {s} needs your password.", .{title});

// In handleKey, before everything else: the prompt has every key.
if (self.password.isOpen()) {
    if (self.password.handleKey(event) == .cancelled) self.say(self.password.reason());
    return .none;
}
// In tick: sudo took the password. Run the step again, with .given = true.
if (self.password.tick(ms) == .allowed) self.start(true);
// In view, over the body and with its own hints.
if (self.password.isOpen()) self.password.show(ui, body);
```

- The app also calls `leave` when it leaves the front, and `close` when it ends.
- With `given`, a second refusal is a failure, `sudo refused the step.`, so it doesn't ask for ever.
- The screen stays alive while `sudo` checks, which takes about two seconds for a wrong password.
- The input method is off in the field, and a key held from before does nothing.

### Where the Password Is

It is in one buffer of the app, from the first key until Enter, Esc, or the app leaving the front or ending. Then the buffer is
overwritten. `sudo` gets it through a pipe. It is never an argument, which every user can read in the list of processes, nor in the
environment, a file, the log or the clipboard. A frame has it only after Ctrl+P.

While the buffer holds text, Linux writes no core dump of the app, a file with the memory of a program that crashed. Linux then also
hides `/proc/<pid>/environ` from the user's other programs. By that the system knows such an app and keeps no picture of it.

### What Sudo Remembers

| Where | What the Memory Counts For |
| --- | --- |
| This is **the device**. Its stock system sets `timestamp_type=global`. | It counts for the user. For 15 minutes every program of yours can run `sudo` without the password. `sudo -k` in Terminal ends that at once. |
| This is Debian without that setting, for a program without a terminal. | It counts for the program that started `sudo`. A second step of the same app doesn't ask, and another app does. |
| This is Debian without that setting, for a program in a terminal. | It counts for the whole session of that terminal. |
| This is a system with `timestamp_timeout=0`. | It counts for nothing. The step is refused also after the right password, and the app says so. |

This was tried with `sudo` 1.9.16 of Debian trixie.

> [!IMPORTANT]
> **With the test copy, the program that `sudo` starts lies in your own folder.** Its apps are in `~/qubix-dev/bin`, where every program
> that runs as you can replace them. Such a program could put its own in place of Keyboard, and the password would give root to that
> one. The [Debian package](../../1-using-qubix-os/1-install.md) puts the apps into `/usr/lib/qubix`, where only root can write. In both, a program that
> runs as you could still imitate the prompt.

## Tested

- **Headless:** The tests run with a script in place of `sudo`.
- **In a Container:** A step of a helper, an install and a removal were tried with the real `sudo` and `apt` of Debian trixie.
- **On the Device:** The tests covered a wrong password, cancelling, the right one for a look for updates, an installation and two removals,
  Ctrl+P, and an App Switcher without a picture of the prompt.

**Next:** [Sound, Light, Radios and Power](09-sound-light-and-radios.md) · **Back:** [Changing Qubix OS](../README.md)

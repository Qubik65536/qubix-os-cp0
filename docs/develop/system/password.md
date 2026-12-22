# The password

## The password prompt

| It asks | Ctrl+P shows it | After a wrong password |
| --- | --- | --- |
| ![Installing Pocket Dice needs your password: account sample, a field with eight dots](../../pictures/store-password.png) | ![The same field with sample-1 in it, and the hint ctrl+p hide](../../pictures/store-password-shown.png) | ![An empty field, and under it: Wrong password. 2 tries left.](../../pictures/store-password-wrong.png) |

**Decided (Dec 21, 2026): a proper prompt, and no permanent sudo rule.** `sudo` runs a program as
root, the user who may change anything. No app runs as root as a whole. Only single steps do: `apt-get` in
the Store, the USB port of Keyboard and the overlay of NFC.

**Built.** `kit.Password` is one sheet for all of them, [Remove](official-apps.md#remove) and [Settings](../apps/settings.md#design) too. The app first tries the step without a
question, as some systems need none and `sudo` remembers a password for some minutes. Only when
that is refused does the sheet open.

- It says what is about to happen, such as `Keyboard over USB needs your password`, and the
  account. The field shows a dot for each character. When there are more than fit, a number says
  how many more.
- **Ctrl+P shows the text, and hides it again** (decided by the owner on Dec 22, 2026; the key by the
  agent). On small keys a wrong letter is easy to type and hard to find among dots. It is a Ctrl key
  because every plain key types, Tab goes to the next field in a form, and Ctrl+S saves elsewhere.
  Each prompt starts with dots. OS setup has the same key for its passwords.
- The app switcher keeps no picture of an app whose prompt holds a password.
- Enter goes on and Esc cancels; then nothing has changed. The sheet has every key while it is
  open, and a key held from before gives nothing. The input method is off in it.
- The screen stays alive while `sudo` checks, which takes about two seconds for a wrong password.
- `Wrong password. 2 tries left.` lets the user type again. The third wrong one is the last: `Too
  many wrong passwords.` `This user may not use sudo.` and `This system has no sudo.` say that no
  password would help.
- When the app leaves the front, what was typed is gone and the sheet says `Type it again.`
- [What happens to the password](#asking-for-the-password): it goes to `sudo` only, and is
  never kept.
- The emulator and other systems never ask.

Tested headless with a script in place of `sudo`, and with the real `sudo` and `apt` of Debian
trixie in a container: a step of a helper, an install and a removal. On the device: a wrong password,
cancelling, the right one for a look for updates, an installation and two removals, Ctrl+P, and an app switcher
without a picture of the prompt.

## A step that needs root

An app runs as the user, and so do the files it writes. What only root may change is done by a
**helper**: the app's own program, started a second time through `sudo -n`, which never asks for
a password. Keyboard uses one for the USB gadget:

| In the app | In the helper |
| --- | --- |
| `helper.start(io, "usb", .{ .root = true })` runs `sudo -n -- <its own path> --helper usb` | `kit.helper.serve`, the first line of `main`, runs the step of that name and refuses any other word |
| `helper.poll()` reads the answer on each tick, without waiting | `keeper.ready("3f980000.usb 0 1")` or `keeper.failed("USB port in use")` |
| `helper.end()` closes the pipe between them | `keeper.wait` returns false, and the step puts back what it changed |

The pipe also closes when the app crashes or is killed, so the way back doesn't depend on the
app. The helper has a process group of its own, so it isn't paused with an app that leaves the
front. When `sudo` wants a password the state is `refused`, nothing has changed, and the app
[asks](#asking-for-the-password).

A step can name a function that puts things right, `.recover`. The helper then runs the step in
a process of its own and waits for it. When that crashes or is killed, the helper runs
`recover`, which works from what it finds. If the helper itself is killed, the step still ends
with the app, and the next one to start looks for leftovers first.

## Asking for the password

An app tries its step with `sudo -n` first. When that is refused, `kit.Password` asks, and
runs `sudo -S -p '' -v`: `-S` reads the password from the standard input, and `-v` only checks it and
runs nothing. Then the app runs its step with `sudo -n` again, which now works, because `sudo`
remembers the password for 15 minutes. So neither the helper nor `apt` ever gets the password, and
the helper's standard input stays what it was: the sign that the app lives.

```zig
password: kit.Password = .{},

// The step was refused.
self.password.open(io, .{}, "Installing {s} needs your password", .{title});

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

The app also calls `leave` when it leaves the front and `close` when it ends. With `given`, a
second refusal is a failure, `sudo refused the step`, and doesn't ask again for ever.

**Where the password is.** In one buffer of the app, from the first key until Enter, Esc, or the
app leaving the front or ending; then the buffer is overwritten. `sudo` gets it through a pipe. It is
never an argument, which every user can read in the list of processes, nor in the environment, a file,
the log or the clipboard. A frame has it only after Ctrl+P. While the buffer holds text, Linux writes no
core dump of the app, a file with the memory of a program that crashed. Linux then also hides
`/proc/<pid>/environ` from the user's other programs. By that the system knows such an app, and keeps no
picture of it for the app switcher.

**What sudo remembers.** Tried with `sudo` 1.9.16 of Debian trixie. For a program without a
terminal, `sudo` ties its memory to the parent process that started it: here the app. So a second
step of the same app doesn't ask, and another app does. For a program with a terminal the memory
counts for the whole session of that terminal, so also for another app in it. **The device is
different:** its stock system sets `timestamp_type=global`. There the memory counts for the user,
so for 15 minutes every program of yours can run `sudo` without the password. `sudo -k` in
Terminal ends that at once. A system whose
`sudo` remembers nothing (`timestamp_timeout=0`) refuses the step also after the right password,
and the app says so.

> [!IMPORTANT]
> **With `./qubix push`, the program that `sudo` starts lies in your own folder.** The apps are in
> `~/qubix-dev/bin`, where every program that runs as you can replace them. Such a program could
> put its own in place of Keyboard, and the password would give root to that one. A
> program that runs as you could also imitate the prompt. The [Debian package](../../use/install.md) puts the apps into
> `/usr/lib/qubix`, where only root can write. That closes the first way.

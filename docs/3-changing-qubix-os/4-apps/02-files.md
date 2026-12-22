# Files

Files browses, copies, renames and deletes what is in the home folder. [Source](../../../apps/files) · [How to Use It](../../1-using-qubix-os/6-apps/01-files.md)

| Browsing | Renaming | Deleting |
| --- | --- | --- |
| ![The sample home folder has two folders, then two files with their sizes.](../../pictures/files.png) | ![The file notes.md is being renamed to ideas.md, with EN in the title.](../../pictures/files-rename.png) | ![Files asks before it deletes notes.md, and Delete is selected.](../../pictures/files-delete.png) |

## What It Does Now

- Folders come first, then files, each by the alphabet. An entry that can't be read says `no access` in place of its size.
- Each folder keeps its selection. Going up selects the folder that you came from.
- The folder is read again when Editor closes and when Files comes back to the front.
- A long path is cut at its start in the title, so the folder's own name shows. A long name in the list ends in `~`.
- When a key can't do anything, a notification says why, such as `Editor isn't installed`. In a form the reason stands under the field.
- Nothing outside the home folder can be changed, also not through a link that leads out of it.
- A held D doesn't answer the question that it opened.
- Something that is no file, folder or link, such as a pipe, stops a paste and is named.
- Names can be typed in Pinyin. The title of a form shows the language, such as `files / rename EN`.

## Decisions

| Choice | Why |
| --- | --- |
| **Delete** is selected in the question, so D and then Enter delete the entry. | Two keys are enough, and Esc always keeps the entry. |
| Deleting a link deletes only the link, and the question says so. | What it points to stays. |

### Copy and Move

| The Name Is Taken | A Copy That Takes a While |
| --- | --- |
| ![The name notes.md is taken in ~/projects/. Keep Both, as notes 2.md, is selected above Replace and Don't Paste.](../../pictures/files-paste.png) | ![The folder photos is being copied to ~/projects/. A bar shows 41 M of 118 M, and 12 of 30 files and folders.](../../pictures/files-copying.png) |

This was built on Dec 22, 2026.

| Choice | Why |
| --- | --- |
| Ctrl+C, Ctrl+X and Ctrl+V work as in Editor. | X and C alone already browse. |
| Tab goes through three sets of hints: browse, change and copy. After Ctrl+C or Ctrl+X the first one shows `^v paste` or `^v move`. | The next step is always on the screen. |
| You copy or move one entry at a time. | Renaming and deleting work like this too. |
| Files keeps what it took to itself. | The clipboard of all apps holds text. A Ctrl+C here doesn't replace a text that Editor copied. |
| If the name is taken, it asks, and **Keep Both** is selected. | It loses nothing. |
| **Replace** puts the new folder in the place of the old one and doesn't mix them. The question says so. It isn't offered for the entry itself, or for a folder that has the entry inside. | That would delete both. |
| A copy has a hidden name until it is whole. What it replaces stays until then, and the original of a move until the disk has the copy. | A full disk, a missing permission, a cancel or a crash loses nothing. |
| A link is copied as a link. | Deleting treats it like this too. A link that names its target from its own folder may point to nothing in another folder. |
| Through a link out of the home folder you can copy in, but not cut or paste there. | Copying changes nothing there. |
| A paste that takes longer than 0.3 seconds has the screen to itself. | Browsing meanwhile could rename or delete what is being copied. |
| It goes on behind other apps. Closing Files cancels it. | You can do something else meanwhile. |

## How It Works

| File | What It Does |
| --- | --- |
| [files.zig](../../../apps/files/src/files.zig) | It draws the screens. |
| [listing.zig](../../../apps/files/src/listing.zig) | It has the entries of one folder. |
| [paths.zig](../../../apps/files/src/paths.zig) | It handles the paths and the title. |
| [paste.zig](../../../apps/files/src/paste.zig) | It copies or moves one entry beside the screen. |

A paste has these steps:

| Step | What Happens |
| --- | --- |
| Look | Before the question, it checks whether the name is taken, and whether a folder would go into itself. It compares real paths, past any link. |
| Rename | A move first tries a rename that refuses to replace. Inside one file system that is all, whatever the size. |
| Count | Otherwise the bytes and entries are added up, for the bar. A pipe or a device stops it here. |
| Copy | The entry goes into `.qubix-paste-` and a random number in the target folder, 128 KB at a time. After each piece it looks whether Esc was pressed. |
| Finish | `syncfs` waits until the disk has it. Then a rename gives it its name, and only now does a replaced entry go. |
| Delete | This is only for a move, and comes after the new name is on the disk too. If the original can't go, both stay and the screen says so. |

- **What can stay behind:** An error or Esc deletes the hidden copy. After a power cut it stays, and the next paste into that folder deletes it. A
  folder that is replaced is called `.qubix-replaced-` and a number for the moment between two renames. If the power goes just then it keeps that name,
  and no paste deletes it.
- **What is copied:** A copy keeps the permissions and the time of the last change, but not the owner. Two names of one file, called hard links, become two files.
  Folders more than 100 deep are refused.

## Tested

- It was tested **headless**, without a screen, in both themes, and through the system as the emulator runs it. Copying ran on macOS, and in a container
  with Debian 13 as a normal user, with a second small disk to move files to and to fill up.
- **On the device:** Making, opening and renaming were tried on Dec 21, 2026. A file of 300 MB was copied while Calculator was in front, cancelled
  halfway, and moved beside one of the same name.
- A USB stick **hasn't been tried there**.

One test needs a small second disk and is skipped without it:

```sh
cd apps/files
zig test -target aarch64-linux src/paste.zig --test-no-exec -femit-bin=paste-test
docker run --rm --tmpfs /mnt/qubix-small:size=8m,mode=777 --tmpfs /work:mode=777 \
    --user 1000 -w /work -v "$PWD:/app:ro" debian:trixie /app/paste-test
```

## Ideas

Choosing several entries at once is planned, but not built.

**Next:** [Terminal](03-terminal.md) · **Back:** [The Design of the Apps](README.md)

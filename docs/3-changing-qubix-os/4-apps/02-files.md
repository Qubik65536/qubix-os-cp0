# Files

Files browses, copies, renames and deletes what is in the home folder. [Source](../../../apps/files) · [How to Use It](../../1-using-qubix-os/6-apps/01-files.md)

| Browsing | Renaming | Deleting |
| --- | --- | --- |
| ![The sample home folder has two folders, then two files with their sizes.](../../pictures/files.png) | ![The file notes.md is being renamed to ideas.md, with EN in the title.](../../pictures/files-rename.png) | ![Files asks before it deletes notes.md, and Delete is selected.](../../pictures/files-delete.png) |

## What It Does Now

- Folders come first, then files, each by the alphabet. An entry that can't be read says `No Access` in place of its size.
- Each folder keeps its selection. Going up selects the folder that you came from.
- The folder is read again when Editor closes and when Files comes back to the front.
- A long path is cut at its start in the title, so the folder's own name shows. A long name in the list ends in `~`.
- When a key can't do anything, a notification says why, such as `Editor isn't installed.`. In a form the reason stands under the field.
- You can follow a link that leads out of the home folder, look around and copy from there. Files creates, renames, deletes and
  pastes nothing there. A file still opens in Editor, which saves it where it really is.
- A held D doesn't answer the question that it opened.
- Something that is no file, folder or link, such as a pipe, stops a paste and is named.
- Names can be typed in Pinyin. The title of a form shows the language, such as `Files / Rename EN`.

## Decisions

| Choice | Why |
| --- | --- |
| **Delete** is selected in the question, so D and then Enter delete the entry. | Two keys are enough, and Esc always keeps the entry. |
| Deleting a link deletes only the link, and the question says so. | What it points to stays. |
| Editor may save a file behind a link that leads out of the home folder. | Such a link is there because someone wants to work on those files. Opening one and saving it are two steps of the user, not a change that Files makes. |

### Copy and Move

| The Name Is Taken | A Copy That Takes a While |
| --- | --- |
| ![The name notes.md is taken in ~/projects/. Keep Both, as notes 2.md, is selected above Replace and Don't Paste.](../../pictures/files-paste.png) | ![The folder photos is being copied to ~/projects/. A bar shows 41 M of 118 M, and 12 of 30 Files and Folders.](../../pictures/files-copying.png) |

This was built on Dec 22, 2026.

| Choice | Why |
| --- | --- |
| Ctrl+C, Ctrl+X and Ctrl+V work as in Editor. | X and C alone already browse. |
| Tab goes through three sets of hints: browse, change and copy. After Ctrl+C or Ctrl+X the first one shows `^V Paste` or `^V Move`. | The next step is always on the screen. |
| You copy or move one entry at a time. | Renaming and deleting work like this too. |
| Files keeps what it took to itself. | The clipboard of all apps holds text. A Ctrl+C here doesn't replace a text that Editor copied. |
| If the name is taken, it asks, and **Keep Both** is selected. | It loses nothing. |
| **Replace** puts the new folder in the place of the old one and doesn't mix them. The question says so. It isn't offered for the entry itself, or for a folder that has the entry inside. | That would delete both. |
| A copy has a hidden name until it is whole. What it replaces stays until then, and the original of a move until the disk has the copy. | A full disk, a missing permission, a cancel or a crash loses nothing. |
| The original of a move to another disk goes only if it and the copy are still the same. Otherwise it stays, and the message says so. If the change comes while the original goes already, the changed entry and those after it stay, and the message says that it is only a part. | Another app may have saved a file while the copy ran, in either place. |
| Before anything in a folder is deleted, Files asks the system whether the folder itself may go. If not, all of it stays, with its permissions. | The message says that the original stays, so all of it has to be there. |
| **Delete**, **Replace**, **Rename** and a cut act only on the entry that you chose. A file that was only written to is still the same. | Another app may have given its name to something else meanwhile. |
| Where the file system can't say whether it is the same entry, as on FAT, Files asks again, and nothing is lost with Enter. A name is typed already then, so Enter renames. | Only you can know it. |
| A copy takes whatever has the name when you paste. | Copying loses nothing, and you may want the newest version. |
| A paste cleans up only what Files has a record of. A hidden entry that merely has such a name stays. | It could be the only copy of someone's work. |
| A link is copied as a link. | Deleting treats it like this too. A link that names its target from its own folder may point to nothing in another folder. |
| Through a link out of the home folder you can copy in, but not cut or paste there. | Copying changes nothing there. |
| A paste that takes longer than 0.3 seconds has the screen to itself. | Browsing meanwhile could rename or delete what is being copied. |
| It goes on behind other apps. Closing Files cancels it. | You can do something else meanwhile. |

## How It Works

The [README of the app](../../../apps/files/README.md) says how it works: the steps of a paste, what is copied, and what can stay behind.

## Tested

- It was tested **headless**, without a screen, in both themes, and through the system as the emulator runs it. Copying ran on macOS, and in a container
  with Debian 13 as a normal user, with a second small disk to move files to and to fill up.
- **On the device:** Making, opening and renaming were tried on Dec 21, 2026. A file of 300 MB was copied while Calculator was in front, cancelled
  halfway, and moved beside one of the same name.
- A USB stick **hasn't been tried there**.

The test with a small second disk is skipped where there is none. [Run and Test](../../../apps/files/README.md#run-and-test) has the command for it.

## Ideas

Choosing several entries at once is planned, but not built.

**Next:** [Terminal](03-terminal.md) · **Back:** [The Design of the Apps](README.md)

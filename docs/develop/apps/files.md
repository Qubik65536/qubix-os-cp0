# Files

## Design

![The sample home folder: two folders, then two files with their sizes](../../pictures/files.png)

**Built: the first version, on the kit's [layout](../system/components.md#layout-and-components).** The `files`
tile opens the home folder (`QUBIX_HOME`, else `HOME`), shown as `~/`. Folders come first,
then files, each in alphabetical order, with sizes on the right. F/X move, Z/C move a page
and Enter opens a folder or opens a file in [Editor](editor.md#design). Esc goes up with the
folder you came from selected, and quits in the home folder. `.` shows hidden entries. Each
folder keeps its selection while you browse, and the folder is read again when Editor quits,
so a saved file shows its new size, and when Files is back in front. A held key moves, but opens,
goes up and shows hidden entries only once, and the key that opened a form types nothing in it.
Tab shows a second set of keys: n makes a file, m a
folder, r renames and d deletes after asking. The name field is the kit's text field, so
Ctrl+Space types names in [Pinyin](../system/chinese-input.md#simplified-chinese-input), such as `A你好B`. Nothing
outside the home folder can be deleted. Tested headless with `apps/files/sample` and
temporary folders, in both themes, and through the system as the emulator runs it. Making,
opening and renaming were tried on the device on Dec 21, 2026. Copying and moving are built
too, [as below](#copy-and-move), and haven't been tried there.

| Rename | Delete |
| --- | --- |
| ![Renaming notes.md to ideas.md, with EN in the title](../../pictures/files-rename.png) | ![The question before deleting notes.md, with Delete focused](../../pictures/files-delete.png) |

The details of the screens:

- The title is the whole folder, with home as `~`. The title bar cuts a long one at its
  start, so the folder's own name shows: `~/projects/qubix/apps/files/src/` shows as
  `...bix/apps/files/src/`. A form shows the folder or the name whole beside `In` or
  `Current name`, and ends a long one in `...`.
- The list has compact rows, seven at a time, as many as the content box holds. A name too
  long for its row ends in `~`, and a folder keeps its `/`. An entry that can't be read says
  `no access` where a file's size goes. A folder with more than 2048 entries lists that many and
  says so, such as `Only 2048 of 2050 entries fit here`.
- Why a key did nothing, such as `Editor isn't installed`, shows as a notification over the
  top of the list until the next key. In a form, why a name can't be used shows under the
  field, and the form stays open.
- Delete asks with `kit.Confirmation` over the list. Delete starts selected, so d and Enter
  delete; Z/C move to Keep, and Esc always keeps the entry. A held d answers nothing. For a
  link the question says that only the link goes, and that what it points to stays.
- The title of a form shows the input language, such as `files / rename EN`. The field keeps
  its language from one form to the next.

### Copy and move

| The name is taken | A copy that takes a while |
| --- | --- |
| ![This name is taken: notes.md in ~/projects/, with Keep both, as notes 2.md selected above Replace and Don't paste](../../pictures/files-paste.png) | ![Copying photos to ~/projects/: a bar, 41 M of 118 M, 12 of 30 files and folders](../../pictures/files-copying.png) |

**Built (Dec 22, 2026).** Ctrl+C or Ctrl+X takes the selected file or
folder, and Ctrl+V pastes it into the folder in view. After Ctrl+C the entry can be pasted again
elsewhere; after Ctrl+X it moves once. Nothing changes before Ctrl+V. For example, select
`notes.md`, press Ctrl+X, open `projects` and press Ctrl+V.

Decided, each with its reason:

- **The keys are those of Editor.** X and C alone already browse. Tab goes through three sets of
  hints: browse, change, copy. Once an entry is taken, the first set shows `^v paste` or `^v move`,
  the next step.
- **One entry at a time**, as Rename and Delete have it. Choosing several is planned.
- **Files keeps what it took to itself.** The clipboard that all apps share holds text, and a
  Ctrl+C here doesn't replace a text that Editor copied.
- **A taken name asks.** Keep both starts selected, since it loses nothing. Replace says when a
  whole folder would go: it replaces the folder and doesn't mix the two. It isn't offered for the
  entry itself or for a folder that has the entry inside, as that would delete both.
- **A name shows only when the copy is whole.** Until then it has a hidden name in the same
  folder. An entry that is replaced stays until that moment, and the original of a move until the
  disk has the copy. So a full disk, a missing right, a cancel or a crash loses nothing.
- **A link is copied as a link**, as Delete treats it. A link that names its target from its own
  folder may point to nothing in another one.
- **Nothing leaves the home folder.** Through a link that leads out of it, an entry can be copied
  in, which changes nothing there, but not cut, and nothing can be pasted there.
- **A paste has the screen to itself** after 0.3 seconds, with a bar and `esc cancel`. Browsing
  meanwhile could rename or delete what is being copied. It goes on while another app is in front,
  so Files now works in the background. Closing Files cancels it.
- **What isn't a file, a folder or a link**, such as a pipe, stops the paste and is named.

Tested headless: on macOS, and on Debian 13 in a container as a normal user, with a second file
system of 8 MB for a move across file systems and for a disk that fills up. On the device a file of 300 MB was
copied while Calculator was in front, cancelled halfway, and moved beside one of the same name. A USB stick
hasn't been tried there.

## How copying works

[paste.zig](../../../apps/files/src/paste.zig) copies or moves one entry in a task beside the screen. The app looks at
its progress on each tick; the numbers are atomic values, so nothing waits for anything.

| Step | What happens |
| --- | --- |
| Look | Before the question: is the name taken, and would a folder go into itself? Real paths are compared, past any link |
| Rename | A move first tries a rename that refuses to replace. That is all inside one file system, whatever the size |
| Count | Otherwise the bytes and entries are added up, for the bar. A pipe or a device stops it here |
| Copy | Into `.qubix-paste-` and a random number in the target folder, 128 KB at a time. After each piece it looks whether Esc was pressed |
| Finish | `syncfs` waits until the disk has it. Then a rename gives it its name, and only now does a replaced entry go |
| Delete | Only for a move, after the new name is on the disk too. If the original can't go, both stay and the screen says so |

An error or Esc deletes the hidden copy. After a power cut or a kill it stays, and the next paste into that folder
deletes it. A folder that is replaced is called `.qubix-replaced-` and a number for the moment between two renames.
If the power goes just then it keeps that name, and no paste deletes it.

Permissions and the time of the last change are copied, the owner isn't. Two names of one file (hard links)
become two files. Folders more than 100 deep are refused.

The tests make the trouble themselves. One more needs a small second file system and is skipped without it:

```sh
cd apps/files
zig test -target aarch64-linux src/paste.zig --test-no-exec -femit-bin=paste-test
docker run --rm --tmpfs /mnt/qubix-small:size=8m,mode=777 --tmpfs /work:mode=777 \
    --user 1000 -w /work -v "$PWD:/app:ro" debian:trixie /app/paste-test
```

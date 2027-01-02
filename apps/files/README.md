# Files

Files browses the home folder, shows pictures, and copies, moves, renames and deletes what is in it. [How to Use It](../../docs/1-using-qubix-os/6-apps/01-files.md) · [Design](../../docs/3-changing-qubix-os/4-apps/02-files.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It finds the home folder and starts the app. |
| [files.zig](src/files.zig) | It has the screens, the forms, the questions and the keys. |
| [identity.zig](src/identity.zig) | It says whether an entry is still the one that a question was about. |
| [listing.zig](src/listing.zig) | It reads and sorts the entries of one folder. |
| [paths.zig](src/paths.zig) | It joins paths, and cuts them for the title. |
| [paste.zig](src/paste.zig) | It copies or moves one entry beside the screen. |
| [preview.zig](src/preview.zig) | It shows a picture, and finds the next one in the folder. |

## How It Works

1. At the start the home folder is resolved to its **real path**, which has no links in it. The app never goes above it.
2. `listing.zig` reads a folder: folders first, then files, each by the alphabet without regard to case. Links are followed for their kind and size. Names that start with a dot are left out until **.** shows them.
3. Enter goes into a folder, shows a [picture](#pictures), or opens another file: the app asks the kit to run `qubix-editor <path>`, which lies beside its own program. The folder is read again when Editor quits and when Files comes back to the front.
4. Before a change, the real path of the folder must lie inside the home folder. So you can go through a link that leads out and copy from there, but Files creates, renames, deletes and pastes nothing behind it.
5. Editor has no such limit. A file that you open behind a link is saved where it really is, and so is a file that is a link itself.

**Rename** uses a call that refuses to replace an entry, so nothing is lost when another program takes the name in the same moment. **Delete** is permanent and takes a folder with all that is in it. Of a link only the link goes. When you press D, R or Ctrl+X, Files remembers the kind of the entry, its disk, its number in the file system and when it was created. If another entry has the name when the change comes, that one stays, also with the same size and time. FAT and the like have no lasting numbers. There an entry with a new number but the same size and time may be the same one or not, so Files asks again.

### Pictures

The first 16 bytes of a file say whether it is a PNG, JPEG, GIF, WebP or BMP. [picture_reader.zig](../../kit/picture_reader.zig) of the kit then reads it in a second task:

```text
PNG ──> 64 KB at a time ─> rows ─> average of each block ─> at most 320 x 134 pixels ─> screen
other ─> ffmpeg, which makes it smaller ─────────────────────────────┘
```

- **Memory:** Only one row of the picture and the small result are in memory, about 0.6 MB in all, and only after a picture was opened. So a photo of 50 million pixels needs no more than a small one.
- **Another picture:** The task looks at a flag after each row and ends when the user has gone on. The next picture starts at the tick after that, and a picture that nobody wants any more never shows.
- **Ticks:** The app looks every 20 ms for new rows while a picture is read, and has no ticks after that.
- **ffmpeg** also gets the PNG files that the kit doesn't read: those with more than 4,096 pixels in a row, interlaced ones, and grey ones with fewer than 8 bits. It is told the format, and may open only files.
- **Back in front** the list is read again. If the picture is gone, the list shows.

### Copy and Move

Ctrl+C remembers the path, and Ctrl+X also which entry it was. Ctrl+V starts a task beside the screen (`std.Io.concurrent`). The task and the screen share counters and flags that are **atomic**, which means that both can use them at the same time. The screen reads them on its ticks, first after 20 ms and then every 100 ms.

| Step | What Happens |
| --- | --- |
| Look | The app checks whether the name is taken, and whether a folder would go into itself. It compares real paths. If the name is taken, the user chooses. |
| Rename | A move first tries a rename that refuses to replace. Inside one file system that is all, whatever the size. |
| Count | Otherwise the bytes and entries are added up for the bar. A pipe or a device stops the paste here. |
| Copy | A record of the copy is written first. Then the entry goes into `.qubix-paste-` and a random number in the target folder, 128 KB at a time. After each piece the task looks whether Esc was pressed. |
| Finish | On Linux, `syncfs` waits until the disk has the data. Then a rename gives the copy its name, and only now a replaced entry goes, if it is still the one that the question was about. |
| Delete | This is only for a move. `syncfs` runs again, then the original is compared with the copy. If both still have the same entries with the same content, the original is deleted. Each entry and its copy are looked at again right before it goes. |

- **What is copied:** A copy keeps the permissions and the time of the last change, but not the owner. A link is copied as a link. Two names of one file, called hard links, become two files.
- **Comparing is quick:** While a file is copied, the task notes the number, size and times of the file and of its copy. If they are the same at the end, neither is read again. If one of the two has other values now, or the file had changed in the last three seconds before it was copied, both are read and compared.
- **Replacing a folder** needs two renames. The old folder is called `.qubix-replaced-` and a number between them.
- **A record** is a file with the same number in its name, and with the target folder in it. It goes when the copy is whole or deleted. A record that is still there at the next paste means that Files was stopped in the middle, so that copy is deleted, in whatever folder it is. A running copy keeps its record **locked**, so a second Files leaves both alone.
- **In the background:** `background = yes` in [app.conf](app.conf) lets the paste go on behind other apps. Closing Files cancels it.

## Files and Settings

Files keeps no settings. The selection of each folder is only in memory.

| Path or Variable | What It Is |
| --- | --- |
| `~/.local/state/qubix/files/<number>.paste` | It is the record of a running copy. |
| `XDG_STATE_HOME` | It gives another folder than `~/.local/state`. |
| `QUBIX_HOME` | It gives the home folder, before `HOME`. Without both it is `/`. |
| `QUBIX_EXAMPLE` | The tour of Qubix OS sets it to `files-rename`, and the app then reports when the example is done. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Entries of a Folder | 2,048, with 128 KB of Names | The list has a fixed buffer. |
| Remembered Selections | 32 Folders | The oldest one makes room. |
| Path | 4,096 Bytes | It is the limit of Linux. |
| Name | 255 Bytes | It is the limit of Linux. |
| Depth of a Copied Folder | 100 | A folder that never ends must stop. |
| Entries in One Paste | 1 | Renaming and deleting take one too. |
| Pixels of a Picture | 50 Million, or 25 Million for ffmpeg | The device would need over seven seconds for more. ffmpeg holds the whole picture, and uses about 100 MB for this many. |
| Time for ffmpeg | 20 Seconds | A file that never ends must stop. |
| Time Before the Progress Shows | 300 ms | A quick paste should not flash. |
| Free Names, Such as `notes 2.md` | Up to 9,999 | The search must end. |

## When Something Fails

- A picture that is damaged or too large says so in its place. So does one that needs ffmpeg when that isn't installed.
- A folder that cannot be read says so in its place. An entry without a readable size says `No Access`.
- An error or Esc deletes the hidden copy, and nothing else has changed. Esc works until the original is being deleted.
- If the original of a move cannot be deleted, or if it or its copy changed meanwhile, both stay, and the screen says `Copied, but the original stays.`. Before Files deletes anything in a folder, it tries `rmdir`: that never deletes a folder with something in it, but it fails at once if the folder itself may not go, for example from one without write permission. Then nothing in it is touched.
- If the deletion fails later, some entries are gone already. The screen then says `Copied. Part of the original stays.`, and the folders that stay keep their permissions. The copy is whole.
- After a power cut the hidden copy stays. The next paste deletes it, as there is a record of it. Files deletes no hidden entry without one, whatever its name is. Without room for a record the paste goes on, and then a hidden copy would stay.
- If the power goes between the two renames of a replaced folder, the old one keeps its `.qubix-replaced-` name. No paste deletes it.
- Where no second task can start, the paste runs at once and the screen waits.

## Run and Test

From the folder of the repository, with a home folder for the test, so that your own files stay out of it:

```sh
zig build
mkdir -p /tmp/qubix-home
cd emulator
QUBIX_HOME=/tmp/qubix-home cargo run -- ../zig-out/bin/qubix-files
```

```sh
./qubix test files
```

The unit tests work in temporary folders. `Trial` in `paste.zig` stands in for what is hard to have: a second disk, a full disk, and a copy that waits in the middle. Then the built app starts without a screen, with `sample/` as its home and keys on its standard input.

One test needs a real second disk, and is skipped without `/mnt/qubix-small`. In a container with 8 MB there:

```sh
cd apps/files
zig test -target aarch64-linux src/paste.zig --test-no-exec -femit-bin=paste-test
docker run --rm --tmpfs /mnt/qubix-small:size=8m,mode=777 --tmpfs /work:mode=777 \
    --user 1000 -w /work -v "$PWD:/app:ro" debian:trixie /app/paste-test
```

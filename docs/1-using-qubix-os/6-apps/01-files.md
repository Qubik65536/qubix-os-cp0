# Files

![The home folder shows two folders, then two files with their sizes.](../../pictures/files.png)

Files shows what is in your home folder. Use it to open, copy, move, rename and delete files and folders, and to look at pictures.

## Keys

| Key | What It Does |
| --- | --- |
| **F X** | Choose a file or a folder. |
| **Z C** | Turn a page. |
| **Enter** | Open it. A [picture](#look-at-pictures) shows on the whole screen, and another file opens in [Editor](02-editor.md). |
| **Esc** | Go to the folder above. In the home folder, leave Files. Backspace goes up too. |
| **N** · **M** | Make a new file or a new folder. |
| **R** · **D** | Rename or delete it. |
| **Ctrl+C** · **Ctrl+X** · **Ctrl+V** | Copy, cut or paste. |
| **.** | Show or hide hidden files. Their names start with a dot. |
| **Tab** | Show the next set of keys in the bar at the bottom. |

## How To

### Look at Pictures

![A photo of a lighthouse fills the height between the bars, with its name above it.](../../pictures/files-picture.png)

1. Select a picture, such as a photo in `photos`, and press **Enter**.
2. Press **C** for the next picture of the folder and **Z** for the one before. Other files are left out.
3. Press **Esc** to go back to the list.

A photo of Camera appears from the top down, and is whole after a third of a second. A picture from elsewhere, such as a JPEG, takes one to four seconds.

### Make or Rename Something

1. Press **N** for a file, **M** for a folder, or **R** to rename the selected one.
2. Type the name. **Ctrl+Space** switches between English and [Chinese](../4-typing.md#chinese).
3. Press **Enter**. Esc cancels.

### Copy or Move

1. Select a file or a folder. Press **Ctrl+C** to copy it or **Ctrl+X** to move it.
2. Go to the other folder.
3. Press **Ctrl+V**. You can paste a copy as often as you like.

| The Name Is Taken | A Large Copy |
| --- | --- |
| ![The question offers Keep Both, as notes 2.md, Replace the One That Is Here, and Don't Paste.](../../pictures/files-paste.png) | ![A bar shows 41 M of 118 M, and 12 of 30 Files and Folders.](../../pictures/files-copying.png) |

If the name is taken, choose with F and X, and press Enter:

- **Keep Both** gives the new one a number.
- **Replace** deletes the one that is there. For a folder, that is everything in it.
- **Don't Paste** changes nothing. Esc does the same.

A large copy shows how far it is. You can use another app meanwhile. Esc cancels it and leaves nothing behind.

### Delete

![The question says Delete notes.md? It can't be undone. Delete is selected.](../../pictures/files-delete.png)

1. Select a file or a folder and press **D**.
2. A question appears. **Delete** is selected already: **Enter** deletes, and **Esc** keeps it.

> [!WARNING]
> There is no bin. A deleted file is gone, and a folder goes with everything in it.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `This picture is damaged.` | The file isn't whole. Copy it again from where it came. |
| `This picture is too large to show.` | It has more than 50 million pixels, or 25 million if it is no PNG. Look at it on a computer. |
| `This kind of picture needs ffmpeg.` | Type `sudo apt install ffmpeg` in Terminal. |
| `There is no other picture here.` | Z and C only go to pictures of the same folder. |
| `First take a file with Ctrl+C.` | Nothing was copied or cut yet. |
| `That name is taken.` | Choose another name. |
| `A name can't have /.` | Leave out the `/`. |
| `The disk is full.` | Delete something. The original is still there. |
| `You have no permission here.` or `Can't read this file.` | The file or folder belongs to the system. Leave it as it is. |
| `Copied, but the original stays.` | The original couldn't be deleted, or one of the two changed meanwhile. Compare both, then delete the one that you don't need. |
| `Copied. Part of the original stays.` | The copy has everything, but the deletion of the original stopped halfway. What is left of it may be newer than its copy. Compare both, then delete what you don't need. |
| `It has changed, so it stays.` | Something else got this name meanwhile. Nothing was deleted, renamed or replaced. Look at it, and try again. |
| `notes.md changed. Take it again.` | Something else got the name after you pressed Ctrl+X. Nothing was moved. Look at it, and press Ctrl+X again. |
| `It may be another one now.` or `Is it still notes.md?` | Some USB sticks and cards can't tell two files apart. Esc changes nothing. If you are sure, answer again, or press Ctrl+V once more to move it. |
| `This folder is outside home.` | You followed a link out of your home folder. You can look and copy there, but Files changes nothing. |

## Good to Know

- **Pictures** can be PNG, JPEG, WebP, GIF and BMP. Files looks at what is in a file, and not at its name. Of a moving GIF it shows the first picture.
- **Limits:** Files shows up to 2048 files and folders of one folder, and says when there are more.
- **Links** point to another file or folder. They are copied as links, and deleting one leaves its target. A link can lead out of
  your home folder. Files changes nothing there, but a file that you open and save in Editor does change.
- **After a power cut** in the middle of a copy, the next paste deletes the half copy. Other hidden files stay.
- **Copied text** isn't touched when you copy a file. See [Copy and Paste](../4-typing.md#copy-and-paste).

## Not Yet

- You can't zoom into a picture.
- You can't choose several files at once, or go above the home folder.
- Copying to a USB stick hasn't been tried on the device.

**Next:** [Editor](02-editor.md) · **Back:** [The Apps](README.md)

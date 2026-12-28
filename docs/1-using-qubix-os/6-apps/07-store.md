# Store

![Store lists four apps of the official catalogue with their sizes. The tab Updates shows 1.](../../pictures/store-official.png)

Store installs, updates and removes apps. The apps in the picture are invented.

It has two catalogues, which are lists of apps: the **official** one of the CardputerZero, and Qubix's **own**. The title says
which one you see. If you or a program named another catalogue, the title has its address, such as `Store / example.org`.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Change the tab: All Apps (Browse in the own catalogue), Installed or Updates. |
| **F X** · **Fn+L Fn+M** | Choose an app, or turn a page. |
| **Enter** | Open the page of the app. There it installs or updates it. |
| **D** | Remove the app, on its page. |
| **Space** | Search both catalogues. |
| **G** | Show one group of the official catalogue, such as Games. |
| **Tab** | Change to the other catalogue. |
| **Esc** | Go back. |

## How To

### Install an App

1. Choose the app and press **Enter**. Its page opens. F and X scroll in a long text.
2. Press **Enter** again.
3. For an official app, [type your password](../2-first-steps.md#when-qubix-asks-for-your-password).
4. Wait until the bar is full. The app is on Home when you leave Store.

Esc cancels while it downloads. Once an official app is being installed, it can't stop. Hold Esc if you want to go Home
meanwhile.

### Find an App

1. Press **Space**.
2. Type part of its name, or its **share code**. That is a short code of letters and digits by which people pass on an app.
3. Choose it with **Fn+F** and **Fn+X**, and press **Enter**.

### Update

1. Press **C** until you are at **Updates**. The number beside it says how many there are.
2. Choose an app, press **Enter** for its page, and **Enter** again to update it.

### Remove an App

1. Open the page of the app and press **D**.
2. A question comes, and **Remove** is selected already. **Enter** removes the app, and Esc keeps it.

For an official app, Store first asks the system what would go, which takes a few seconds. The question names the package. It also names the other apps in
that package, and other packages that go with it because they need it. If you want to keep one of them, press Esc.

You can also remove an app [on Home](../3-home-screen.md#remove-an-app).

### A Damaged App

An app of Qubix's own kind is **damaged** when Home can't start it, for example after the battery ran out while it was copied. Home leaves it out. Store shows it under
**Installed** with the word `Damaged`.

1. Press **Tab** until the title is `Store / Qubix`, then **C** for **Installed**. Open the page of the app.
2. Press **Enter** to repair it. Store installs it again. This works when the app is in the catalogue. Otherwise install it again the way you did before.
3. Or press **D** to remove it. Its folder and files go too. If Store still has the version from before, that one comes back.

### An App with a Name That Is Taken

Store shows `Name Taken` beside an app that has the name of one that comes with Qubix OS, such as `snake`. Home always opens the one of Qubix OS, so Store doesn't
install the other. This can also happen to an app that you have, when a new version of Qubix OS brings one of that name. Open its page and press **D** to
remove it. This is about the short name in the message, not about the title. It doesn't concern official apps.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `No store is set.` | You are in Qubix's own catalogue, which isn't there yet. Press **Tab** for the official one. |
| `Can't reach the store.` | Connect to Wi-Fi, then try again. |
| You see `Can't refresh` and how old the list is. | You see the list from last time. Connect to Wi-Fi. |
| `The checksum doesn't match.` | The download was damaged. Nothing was installed. Try again. |
| `The address must start with https.` | The catalogue or the package has an address that anyone on the way could change. Nothing was installed. Ask the people behind the catalogue. |
| `That folder isn't this app. Rename it.` | A folder with the name of the app is in `~/.local/share/qubix/apps`, but it holds something else. Store leaves it alone. Rename the folder in [Files](01-files.md), then try again. |
| `Qubix OS uses this name itself.` | The app has [a name that is taken](#an-app-with-a-name-that-is-taken). Only its maker can change the name. |
| `Home is full. Remove an app first.` | Home has 96 apps of Qubix's own kind, and shows no more. Remove one that you don't need, and try again. You can still update the others. |
| `Its app.conf is over 2,048 bytes.` | The package has a mistake. Nothing was installed. Tell the maker of the app. |
| `It has changed, so it stays.` | Something else installed, updated or removed the app after its page or the question showed it. Store did nothing. The page shows what is there now, so choose again. |
| `It has changed. Remove ...?` | Other packages would go now than the first question said. Nothing was removed. Read the new question. |
| `Another package would have to go.` | The app can't be installed beside another package. Store never removes one for that. Remove it yourself first if you don't need it. |
| `apt wouldn't remove it.` | The system doesn't know the package as installed any more. Look at the page again. |
| `Can't read the installed apps.` | Store doesn't know what is installed, so it installs and removes nothing. Leave Store and come back to try again. If it stays, start the device again. |
| `Another Store is changing apps.` | Wait until the other Store has ended, then try again. |
| `Too many old copies of it wait.` | Old copies of the app are in `~/.local/share/qubix/.qubix-store`, and Store doesn't know where they belong. Look at them, delete those you don't need, then try again. |
| `The disk is full.` | Delete files you don't need. |
| `It can't stop now.` | Wait until it has ended. |

## Good to Know

- **It opens** on the official catalogue the first time, and later on the one you had last.
- **When you come back** to Store, it looks again at what is installed. The same app stays selected.
- **Whom you trust:** Store compares each download with the checksum in the catalogue. That finds a damaged file. It doesn't say who made the app
  or that it is safe. The people behind the catalogue wrote both, so only use a catalogue that you trust.
- **Another catalogue:** Store shows where it is from in the title and on the page of each app, and never calls it official.
- **Official apps** weren't made for Qubix OS, and a few things differ. See [Official Apps](08-official-apps.md).

## Not Yet

There is no server for Qubix's own catalogue.

**Next:** [Official Apps](08-official-apps.md) · **Back:** [The Apps](README.md)

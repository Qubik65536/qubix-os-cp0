# Changelog

This page says what changed for people who use Qubix OS. The newest version is at the top.

## Not Released Yet

- **Set by Network** in Settings turns off and on again without an error. Before, Linux asked for the password in a window that nobody could see, and gave up after 25 seconds. Now Settings asks for it.
- **Long Messages** show whole, on several lines where they need them, in every app. They also stay for as long as it takes to read them.
- **Apex** is a new game. Race in an F1, a GT3, an LMP, a Hypercar or a rally car, on eight circuits and six rally stages, with up to seven rivals. There are Practice, Qualifying, Race and a whole Weekend. The roads are as narrow as real ones, so the line through a corner counts. [Apex](docs/1-using-qubix-os/6-apps/28-apex.md) has a page of its own. The best times of the old rally no longer show.
- **Esc in Games** pauses, and the next Esc goes on. To leave, choose **Quit to Menu** in the pause. So one press too many never ends a game.
- **A Guide in Every Game** opens the first time, and lets you try each key. Esc skips it, and **How to Play** in the pause opens it again.
- **W A S D** does the same as **F X Z C** in every game. So in Brickfall **W** is the hard drop too, as **F** is, and no longer turns the piece.
- **Smoother Games:** The arcade games no longer jerk twice a second.
- **How the Games Work:** A [new page](docs/1-using-qubix-os/6-apps/29-how-the-games-work.md) says how each game makes its levels, how the opponents think, and how to play it well.
- **Output and Microphone:** Settings has **Output** and **Input** under Sound. Each can be Automatic or a device that is there, and they are chosen apart. Messages and Recorder can have both for themselves, and Scope a microphone. [Settings](docs/1-using-qubix-os/5-settings.md#choose-the-output-and-the-microphone) says how.
- **Earphones without a Microphone** no longer turn off the built-in microphone in Messages, Recorder and Scope.
- **Pictures in Files:** **Enter** opens a picture, and **Z** and **C** go to the others in the folder. PNG works by itself, and JPEG, WebP, GIF and BMP with ffmpeg, which the device has.
- **Camera** opens about three times as fast, its picture is smoother and arrives sooner, and a photo is saved in about two seconds. Gallery no longer holds up the keys while it reads a photo.

## 0.1.3

This release is from Dec 30, 2026. If you have 0.1.2, `sudo qubix-update --install` installs it.

- **Brickfall:** **F** is now the hard drop, as **Space** is, and no longer turns the piece. **K**, **L** and **W** still turn it.

## 0.1.2

This release is from Dec 30, 2026. If you have 0.1.1, `sudo qubix-update --install` installs it.

- **Names of Colours:** Christmas Tree and Firework name their colours in the same way, after the two that you see most, such as Slate-Orange. In Firework, Red-Gold now shows mostly red and gold. What you chose before stays. [Colours](docs/1-using-qubix-os/6-apps/25-games.md#colours) has the list.
- **Themes in Settings:** The two themes are named after their main colours, `#56728B` and `#FF7E30`.
- **Easier to Read in Settings:** `Connected`, `Picked` and the time that Bluetooth is still visible are white on a selected blue row. They were orange on blue.
- **Settings in the Emulator:** The switches for the wired connections, the date and the launcher have a value from the start. They used to show `...` for good.
- **Overclock** is easier to begin and more fun to master. A task that goes back to its own core works faster, a combo and deadlines met in a row pay off, and warnings come before something goes wrong. **Enter** clears all zombies at once, or first ends a task that hangs. Best scores of before stay, and new games give more points.
- **Apex** has a goal: finish Stage 5, and you have won the rally. Corners that you slide through in a row bring a boost, and a hard hit takes it. The seconds to your ghost or to a target are always on the screen. Without steering nobody finishes a stage any more.
- **Guides for the Arcade Games:** [Arcade Games](docs/1-using-qubix-os/6-apps/27-arcade-games.md) now says how to think of each game, what the screen shows and what to do in the first minute.
- **Fairer Arcade Games:** In Apex a checkpoint says how much time it really gave, also at the end of a stage. In Gridlock a siren belongs to one ambulance until it is through. In Overclock a deadline counts to the moment, a task that was sent away before it ran has still waited, taking a task back at once warms no cache, and a message comes before two tasks arrive at once. In Brickfall each row gives its points once. In Starwave a ship that marches through a shield takes all that it touches.
- **Easier to See in the Arcade Games:** In Gridlock a cross or a mark beside the bar of a lane says that an ambulance or a car that broke down is there, also out of sight, and the keys of the lights stand as on the keyboard. Starwave says what you got at the bottom, where it hides no shot. Apex shows the boost that you have and the one to come at once. In Overclock two arrows announce a load spike, also when the table is full. Very high best scores are shortened and no longer cut off.
- **Christmas Tree and Firework:** A key that is still held no longer changes the colours again and again or closes the list of keys. In Firework it no longer ends a pause either. In Christmas Tree the title of that list says `Not Saved` when a change could not be saved.
- **After Removing and Installing Again** Qubix OS starts with the device again if you had chosen that. It used to stay away after the restart. This counts from the first removal of this version on, and also for a user who has logged out meanwhile.
- **Safer Removing:** When removing the package stops halfway, Qubix OS comes back to the screen. With more than one user logged in, only the one who had Qubix OS on the display gets the stock launcher. When it isn't certain that one launcher has ended, the other one doesn't start.
- **Going Back:** After `apt` had replaced a build of your own with the release of the same number, `qubix-update` offered that number to go back to. Now it offers the version before, if the package of that one is still kept and undamaged. If only your own build is kept, it still offers that.
- **Safer Updates:** `qubix-update` installs exactly the package that it has checked, also when the repository has another build with the same number. The version to go back to stays until the new one works. When the card can't save something before the new version is unpacked, it stops, and Qubix OS stays as it was. After a failed step back to 0.1.0 it says what to type. It counts the space for everything that a new version brings along, and an unfinished download on a full card no longer stops the next try. When `qubix-update` updates 0.1.1, that is still the old one, so all of this counts from the update after it. [What Rollback Installs](docs/1-using-qubix-os/8-update-back-up-and-recover.md#what-rollback-installs) says what you can go back to.
- **Installing Your Own Build:** `./qubix package --install` no longer stops when a program that it installs brings a new version of a settings file that you changed. Your file stays. Without USB, [install your package](docs/1-using-qubix-os/1-install.md#build-the-package-yourself) with `qubix-update --file`, as `apt` may take the release of the same number instead.

## 0.1.1

This release is from Dec 29, 2026. If you have 0.1.0, [update by hand](docs/1-using-qubix-os/8-update-back-up-and-recover.md#update-from-010) this once.

- **Updates:** `qubix-update` finds, checks and installs a newer version, and goes back to the one before. `apt` finds new versions too, in a signed repository of our own.
- **Backups:** `qubix-backup` saves your settings, scores and files into one file, and brings them back.
- **Five Arcade Games:** Starwave, Brickfall, Apex, Gridlock and Overclock have a page of their own on Home. [Arcade Games](docs/1-using-qubix-os/6-apps/27-arcade-games.md) says how to play them.
- **The Package:** It needs `ca-certificates`, `curl`, `gpgv` and `python3` now. `apt` installs what is missing. Removing it no longer leaves anything behind that disturbs `apt`.

[Update, Back Up and Recover](docs/1-using-qubix-os/8-update-back-up-and-recover.md) explains them.

## 0.1.0

This is the first release, from Dec 28, 2026. It has Home, about 30 apps, the emulator, and the Debian package that installs Qubix OS beside the stock launcher.

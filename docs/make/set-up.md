# Set up your computer

What to install on macOS, Linux or Windows to make apps, to run the emulator, or to build Qubix OS.
You need a terminal.

## What you need

Install only what your goal needs:

| You want to | Install |
| --- | --- |
| look at the screens, without building anything | nothing: open the [browser pages](../../README.md#try-it-on-your-computer) |
| **make an app**, in Zig, C++, Rust or OCaml | Zig, Rust and OCaml |
| try Qubix OS in the emulator | Zig and Rust |
| put Qubix OS or an app on a CardputerZero | also `adb` and a USB-C data cable |
| build the browser pages | Zig and Python 3 |

| Tool | What it does here | Version |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | builds Qubix OS and the apps, also those in C++ | **0.17**. The automatic builds use 0.17.0. The system also builds with 0.17.1, tried on macOS |
| [Rust](https://rustup.rs) | builds the emulator, and apps in Rust | through rustup. It fetches the version that [the emulator asks for](../../emulator/rust-toolchain.toml) by itself |
| [OCaml](https://ocaml.org/install) with [dune](https://dune.build) | builds the `./qubix` command, and apps in OCaml | OCaml 5. Tried with 5.3 and 5.5 |
| [adb](https://developer.android.com/tools/releases/platform-tools) | copies files to the device and runs commands there, over USB | any recent one |

The [kit](../words.md#making-apps) is part of this repository, so there is nothing to install for
it. The builds take room: about 2 GB for the system and 4 to 6 GB for the emulator.

### macOS

You need [Homebrew](https://brew.sh), which gives you `brew`. The full Xcode isn't needed.

```sh
xcode-select --install                            # Apple's command line tools: Git and a linker
brew install zig                                  # Zig
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh    # Rust
brew install ocaml dune                           # OCaml, for ./qubix
brew install --cask android-platform-tools        # adb, for a device
```

Homebrew always installs the newest Zig. When `zig version` doesn't start with 0.17, take the
archive for your Mac from the [download page of Zig](https://ziglang.org/download/) instead. Unpack
it and add its folder to `PATH`.

### Linux

These commands are for Debian 13 and Ubuntu.

1. Zig comes as an archive from its own site. At the end `zig version` prints `0.17.0`:

```sh
sudo apt update
sudo apt install git curl xz-utils file python3
curl -LO https://ziglang.org/download/0.17.0/zig-$(uname -m)-linux-0.17.0.tar.xz
mkdir -p ~/.local
tar -xf zig-$(uname -m)-linux-0.17.0.tar.xz -C ~/.local
echo "export PATH=\"\$HOME/.local/zig-$(uname -m)-linux-0.17.0:\$PATH\"" >> ~/.profile
. ~/.profile
zig version
```

2. For the emulator and for apps in Rust, install a linker, the libraries for windows and sound, and
   Rust:

```sh
sudo apt install build-essential pkg-config libasound2-dev libfontconfig-dev libwayland-dev \
  libx11-xcb-dev libxkbcommon-x11-dev libvulkan1 mesa-vulkan-drivers
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.profile
```

3. For `./qubix`, install OCaml 5. Debian 13 has it:

```sh
sudo apt install ocaml ocaml-dune
```

   Ubuntu 24.04 has OCaml 4.14, which is too old. Install it with [opam](https://ocaml.org/install),
   the package manager of OCaml:

```sh
sudo apt install build-essential unzip bubblewrap
bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh)"
opam init
eval $(opam env)
opam install dune
```

4. For a device:

```sh
sudo apt install adb android-sdk-platform-tools-common
sudo usermod -aG plugdev $USER    # then log out and in again
```

The second package lets you use adb without root. This step comes from the
[Android documentation](https://developer.android.com/studio/run/device). It hasn't been tried with
a CardputerZero.

**Other distributions** have the same tools and libraries under other names. Only the `apt` lines
differ. None of them has been tried.

### Windows

You can build the system and the emulator. **`./qubix` is a script for a Unix shell and hasn't been
tried on Windows**, and neither have apps in C++, Rust and OCaml.

1. Run this in PowerShell:

```powershell
winget install -e --id Git.Git
winget install -e --id zig.zig --version 0.17.0
winget install -e --id Rustlang.Rustup
winget install -e --id Google.PlatformTools
```

2. Rust also needs the C++ build tools and the Windows SDK from Visual Studio. The installer of
   rustup offers to install them. The
   [rustup book](https://rust-lang.github.io/rustup/installation/windows-msvc.html) has the steps by
   hand.
3. Open a new PowerShell window, so that it finds the programs.

These commands were checked against the lists of winget, but not run.

## Get the source

1. On the page of this repository on GitHub, choose **Code** and copy the address.
2. In a terminal, with this address:

```sh
git clone <address> qubix-os
cd qubix-os
```

Every command in this guide starts in this folder.

3. Check that all is there:

```sh
zig version      # 0.17.0 or 0.17.1
cargo --version
./qubix          # lists its commands. The first time it takes a few seconds
```

## Troubleshooting

| It says | Do this |
| --- | --- |
| `struct 'std' has no member named 'lang'`, or another error in a `build.zig` | Zig is too old. `zig version` must start with 0.17. |
| `left out christmas-tree, which needs Rust` | Nothing is wrong. Install Rust if you want this demo. For the device it also needs `rustup target add aarch64-unknown-linux-gnu`. |
| ``linker `cc` not found`` | Install a C compiler, which brings the linker: `sudo apt install build-essential`, or `xcode-select --install` on macOS. |
| `The pkg-config command could not be found` | Install the libraries of the [Linux part](#linux). |
| ``can't find crate for `std` ``, with `the … target may not be installed` | `rustup target add aarch64-unknown-linux-gnu` |
| `exec: dune: not found` | Install OCaml and dune. If opam has them, run `eval $(opam env)` in this shell. |
| ``There is no app to run. Build the system with `zig build`, or give the path of an app.`` | Run `zig build` in the folder of the repository first. |
| `exec format error` | The program was built for the device. Start the one in `zig-out/bin` instead of `zig-out/device`. |
| `error: no such step: device` | The app is in OCaml, which has no build for the device yet. |
| `index out of bounds: index 108802, len 108800` in `zig build test`, or a test of the render scale fails in the emulator | You are on arm64 Linux. Build and test the system with `-Dmax-scale=4`. |

**The disk is full.** The folders `zig-out`, `.zig-cache` and `emulator/target` hold only what a
build can make again. Delete them when you need the room. An app has its own `zig-out` and
`.zig-cache`.

**A message of `./qubix` or `adb`** is in
[the troubleshooting of the command](commands.md#troubleshooting).

Next: [Your first app](first-app.md). To build Qubix OS itself:
[Build and test](../develop/build.md). Back to [Make apps](README.md)

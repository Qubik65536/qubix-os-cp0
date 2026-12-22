# Set up your computer

This guide is for people who want to build Qubix OS, its emulator or an app of their own. It says
what to install on macOS, Linux and Windows, how to build for your computer and for the
CardputerZero, and what to do when a build stops. You need a terminal and Git, and no knowledge of
this repository. When the tools are there, [Making apps](README.md) takes you to your first app.

## What you need

Install only what your goal needs:

| You want to | Install |
| --- | --- |
| look at the screens, without building anything | nothing: open the [browser pages](../../README.md#try-it-on-your-computer) |
| try Qubix OS in the emulator | Zig and Rust |
| make an app in Zig, C++ or Rust with `./qubix` | Zig, Rust and OCaml |
| make an app in OCaml | the same |
| put Qubix OS or an app on a CardputerZero | also `adb` and a USB-C data cable |
| build the browser pages | Zig and Python 3 |

| Tool | What it does here | Version |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | builds the system, the kit and the apps. It also compiles the C++ of apps, so C++ needs no other compiler | 0.17. The automatic builds use 0.17.0. The system also builds with 0.17.1, tried on macOS |
| [Rust](https://rustup.rs) | builds the emulator, and apps in Rust | through rustup, which fetches the version the emulator asks for in [rust-toolchain.toml](../../emulator/rust-toolchain.toml) by itself |
| [OCaml](https://ocaml.org/install) with [dune](https://dune.build) | builds the `./qubix` command, and apps in OCaml | OCaml 5. Tried with 5.3 and 5.5 |
| [adb](https://developer.android.com/tools/releases/platform-tools) | copies files to the device and runs commands there, over USB | any recent one |

**The kit** is the library that apps are built with. It is part of this repository, so there is
nothing to install for it.

The builds take room: about 2 GB for the system and 4 to 6 GB for the emulator.
[Troubleshooting](#troubleshooting) says how to get it back.

### macOS

```sh
xcode-select --install                            # Apple's command line tools: Git and a linker
brew install zig                                  # Zig
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh    # Rust
brew install ocaml dune                           # OCaml, for ./qubix
brew install --cask android-platform-tools        # adb, for a device
```

`brew` is [Homebrew](https://brew.sh). It always installs the newest Zig. When `zig version` no
longer starts with 0.17, take the archive for your Mac from the
[download page of Zig](https://ziglang.org/download/) instead, unpack it and add its folder to
`PATH`. The full Xcode isn't needed.

### Linux

These commands are for Debian 13 and Ubuntu. Zig comes as an archive from its own site:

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

For the emulator and for apps in Rust, install a linker, the libraries for windows and sound, and
Rust:

```sh
sudo apt install build-essential pkg-config libasound2-dev libfontconfig-dev libwayland-dev \
  libx11-xcb-dev libxkbcommon-x11-dev libvulkan1 mesa-vulkan-drivers
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.profile
```

For `./qubix`, install OCaml 5. Debian 13 has it:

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

For a device: `sudo apt install adb android-sdk-platform-tools-common`. The second package lets you
use adb without root, after `sudo usermod -aG plugdev $USER` and a new login. This part comes from
the [Android documentation](https://developer.android.com/studio/run/device). It hasn't been tried
with a CardputerZero.

**Other distributions** have the same tools and libraries under other names. Only the `apt` lines
differ. Zig's archive, rustup and opam are the same. None of them has been tried.

### Windows

Run these in PowerShell:

```powershell
winget install -e --id Git.Git
winget install -e --id zig.zig --version 0.17.0
winget install -e --id Rustlang.Rustup
winget install -e --id Google.PlatformTools
```

The last one is `adb`. Rust also needs the C++ build tools and the Windows SDK from Visual Studio.
The installer of rustup offers to install them; the
[rustup book](https://rust-lang.github.io/rustup/installation/windows-msvc.html) has the steps by
hand. Open a new PowerShell window afterwards, so that it finds the programs.

On Windows you can build the system and the emulator. **`./qubix` is a script for a Unix shell and
hasn't been tried on Windows**, and neither have apps in C++, Rust and OCaml. The commands above
were checked against the lists of winget, but not run.

## Get the source

On the page of this repository on GitHub, choose **Code** and copy the address. Then:

```sh
git clone <address> qubix-os
cd qubix-os
```

Every command in this guide starts in this folder.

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

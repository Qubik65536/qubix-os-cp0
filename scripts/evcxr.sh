#!/bin/sh
# Builds evcxr, the Rust REPL, for the CardputerZero: aarch64 Linux with glibc. evcxr
# publishes no binary for it, and building it on the device takes a long time.
#
#     scripts/evcxr.sh [folder]            cross-compiles on this computer with zig cc
#     scripts/evcxr.sh --docker [folder]   builds in an arm64 Debian 13 container instead
#     scripts/evcxr.sh --test [folder]     also runs it in an arm64 Debian 13 container
#
# The folder defaults to zig-out/evcxr. The result is folder/evcxr-aarch64-linux.tar.gz: the
# program, evcxr's licence and a note of the version and of what it needs.
#
# zig cc links against an older glibc than the device's (2.36, Debian 12), so the program
# runs on Debian 12 and 13. Zig's linker can't apply the workaround for erratum 843419 of
# the Cortex-A53, the device's processor, which rustc asks for; --docker builds with GNU ld,
# which can, against the device's glibc 2.41. The release uses --docker on an arm64 runner;
# elsewhere Docker emulates arm64, which takes much longer.
#
# It needs git and tar, and cargo, rustup and Zig, or Docker for --docker and --test. Set
# EVCXR_VERSION or EVCXR_GLIBC to build another version or for another glibc.
#
# sh and not OCaml: it only drives git, cargo, tar and Docker.
set -eu

version=${EVCXR_VERSION:-0.23.0}
glibc=${EVCXR_GLIBC:-2.36}
target=aarch64-unknown-linux-gnu
name=evcxr-aarch64-linux

in_docker=no
run_test=no
while [ $# -gt 0 ]; do
    case $1 in
        --docker) in_docker=yes ;;
        --test) run_test=yes ;;
        *) break ;;
    esac
    shift
done
mkdir -p "${1:-zig-out/evcxr}"
work=$(cd "${1:-zig-out/evcxr}" && pwd)

need() {
    for tool do
        command -v "$tool" >/dev/null || { echo "evcxr.sh needs $tool" >&2; exit 1; }
    done
}
need git tar
if [ "$in_docker" = yes ] || [ "$run_test" = yes ]; then need docker; fi

if [ ! -d "$work/src" ]; then
    git clone --quiet --depth 1 --branch "v$version" https://github.com/evcxr/evcxr "$work/src"
fi

if [ "$in_docker" = yes ]; then
    # Rust's own image of Debian 13, as on the device. strip leaves out the symbols: they
    # would make the program several times larger.
    docker run --rm --platform linux/arm64 -v "$work/src:/src" -w /src \
        -e CARGO_PROFILE_RELEASE_STRIP=symbols -e CARGO_TARGET_DIR=/src/target/docker \
        rust:1-trixie cargo build --release --locked --package evcxr_repl
    program="$work/src/target/docker/release/evcxr"
    built_for="Debian 13 (glibc 2.41)"
else
    need cargo rustup zig
    rustup target add "$target" >/dev/null
    # cargo calls the linker and C compiler by one path, so each Zig command gets a script.
    mkdir -p "$work/bin"
    {
        echo '#!/bin/sh'
        echo "glibc=$glibc"
        cat <<'EOF'
# cc-rs adds Rust's name of the target, which zig cc doesn't read; -target says the same.
# Zig's linker has no workaround for erratum 843419 of the Cortex-A53, so rustc's request
# for it is left out.
for argument do
    shift
    case $argument in --target=* | -Wl,--fix-cortex-a53-843419) continue ;; esac
    set -- "$@" "$argument"
done
exec zig cc -target "aarch64-linux-gnu.$glibc" "$@"
EOF
    } > "$work/bin/cc"
    printf '#!/bin/sh\nexec zig ar "$@"\n' > "$work/bin/ar"
    chmod +x "$work/bin/cc" "$work/bin/ar"
    (cd "$work/src" &&
        CC_aarch64_unknown_linux_gnu="$work/bin/cc" \
        AR_aarch64_unknown_linux_gnu="$work/bin/ar" \
        CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="$work/bin/cc" \
        CARGO_PROFILE_RELEASE_STRIP=symbols \
        cargo build --release --locked --package evcxr_repl --target "$target")
    program="$work/src/target/$target/release/evcxr"
    built_for="glibc $glibc or newer"
fi

rm -rf "${work:?}/$name"
mkdir "$work/$name"
cp "$program" "$work/$name/evcxr"
# One file holds both licences, MIT and Apache-2.0.
cp "$work/src/LICENSE" "$work/$name/LICENSE"
cat > "$work/$name/README.txt" <<EOF
evcxr $version, the Rust REPL, built for aarch64 Linux with $built_for.
Source: https://github.com/evcxr/evcxr/tree/v$version
Licence: MIT or Apache-2.0, at your choice; both texts are in LICENSE.

Copy evcxr to a folder in PATH, such as ~/.local/bin. It compiles each entry,
so it needs Rust from rustup: rustc, cargo and the standard library's dynamic
library, which Debian's rustc package leaves out. rust-src is optional:
    curl https://sh.rustup.rs -sSf | sh -s -- --profile minimal
It uses about 600 MB of memory.
EOF
tar -C "$work" -czf "$work/$name.tar.gz" "$name"
echo "$work/$name.tar.gz"

[ "$run_test" = yes ] || exit 0
# Debian 13 with Rust from rustup, as on the device. It types entries into evcxr and
# checks the answers.
docker run --rm -i --platform linux/arm64 -e DEBIAN_FRONTEND=noninteractive -v "$work/$name:/opt/evcxr:ro" debian:trixie sh -s <<'CONTAINER'
set -eu
apt-get update -qq >/dev/null
apt-get install -y -qq --no-install-recommends curl ca-certificates gcc libc6-dev >/dev/null
curl -sSf https://sh.rustup.rs | sh -s -- -y -q --profile minimal >/dev/null
. "$HOME/.cargo/env"
printf 'let x = 21;\nx * 9 / 5 + 32\nfn square(n: i32) -> i32 { n * n }\nsquare(12)\n' > /tmp/entries
/opt/evcxr/evcxr < /tmp/entries > /tmp/answers 2>&1
cat /tmp/answers
grep -qx 69 /tmp/answers && grep -qx 144 /tmp/answers && echo "evcxr answered 69 and 144"
CONTAINER

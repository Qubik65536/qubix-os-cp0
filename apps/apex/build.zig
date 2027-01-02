//! Builds Apex, a game in Rust. See ../arcade/build.zig, which has the steps.
//!
//!     zig build           the app, for this computer
//!     zig build test      cargo test, then a run without a screen
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!                         (needs: rustup target add aarch64-unknown-linux-gnu)
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const arcade = @import("arcade");
const taps = @import("kit").taps;

pub fn build(b: *std.Build) void {
    arcade.addGame(b, .{
        .name = "apex",
        // The guide and its first lesson, the choices, a race with a restart out of the pause, the keys, and then back to the
        // menu and out.
        .keys = taps("enter c enter z esc esc c x c x x x x enter") ++ "key down c\nkey down space\n" ++ taps("esc x enter") ++
            "key up space\nkey up c\n" ++ taps("help esc m esc f enter esc"),
    });
}

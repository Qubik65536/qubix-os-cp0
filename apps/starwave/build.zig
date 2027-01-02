//! Builds Starwave, a game in Rust. See ../arcade/build.zig, which has the steps.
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
        .name = "starwave",
        // The choices, a game with a restart out of the pause, the keys, and then back to the menu and out.
        .keys = taps("enter enter esc esc c x enter") ++ "key down space\nkey down z\n" ++ taps("p x enter") ++ "key up z\nkey up space\n" ++ taps("help esc m p esc esc esc f enter esc"),
    });
}

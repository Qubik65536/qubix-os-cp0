//! Builds Road Fighter, a game in Rust. See ../arcade/build.zig, which has the steps.
//!
//!     zig build           the app, for this computer
//!     zig build test      cargo test, then a run without a screen
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!                         (needs: rustup target add aarch64-unknown-linux-gnu)
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const arcade = @import("arcade");

pub fn build(b: *std.Build) void {
    arcade.addGame(b, .{
        .name = "road-fighter",
        .keys = "key down c\nkey up c\nkey down enter\nkey up enter\nkey down f\nkey down z\nkey up z\nkey down help\n" ++
            "key down esc\nkey down m\nkey down p\nkey down space\nkey up f\nkey down esc\nkey down esc\nkey down esc\n",
    });
}

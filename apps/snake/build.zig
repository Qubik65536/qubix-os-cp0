//! Builds Snake, a game in Rust. See ../arcade/build.zig, which has the steps.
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
        .name = "snake",
        // The guide of the first start, choices, a game with two turns, a pause and the keys, and then the menu and out.
        .keys = "key down enter\nkey up enter\nkey down enter\nkey up enter\nkey down esc\nkey up esc\nkey down esc\nkey up esc\n" ++
            "key down c\nkey up c\nkey down x\nkey up x\nkey down c\nkey up c\nkey down enter\nkey up enter\n" ++
            "key down f\nkey up f\nkey down z\nkey up z\nkey down space\nkey up space\nkey down m\nkey up m\n" ++
            "key down help\nkey up help\nkey down esc\nkey up esc\nkey down space\nkey up space\n" ++
            "key down esc\nkey up esc\nkey down f\nkey up f\nkey down enter\nkey up enter\nkey down esc\n",
    });
}

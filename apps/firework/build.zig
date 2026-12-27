//! Builds Firework, a game in Rust. See ../arcade/build.zig, which has the steps.
//!
//!     zig build           the app, for this computer
//!     zig build test      cargo test, then a run without a screen
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!                         (needs: rustup target add aarch64-unknown-linux-gnu)
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const arcade = @import("arcade");

/// Two seconds of the show: enough for a rocket to rise and burst.
const tick = "tick 100\n";
const some_ticks = tick ++ tick ++ tick ++ tick;
const ticks = some_ticks ++ some_ticks ++ some_ticks ++ some_ticks ++ some_ticks;

pub fn build(b: *std.Build) void {
    arcade.addGame(b, .{
        .name = "firework",
        .keys = "key down 0\nkey up 0\nkey down space\nkey up space\n" ++ ticks ++
            "key down p\nkey down f\nkey down c\nkey down m\nkey down s\ntick 100\nkey down s\ntheme orange\n" ++
            "date 2026-12-31\nclock 23:59\ntick 100\ndate 2027-01-01\nclock 00:00\n" ++ ticks ++ ticks ++
            "key down help\nkey down help\nkey down esc\nkey up esc\nkey down esc\n",
    });
}

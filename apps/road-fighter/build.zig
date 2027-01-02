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
const taps = @import("kit").taps;

pub fn build(b: *std.Build) void {
    arcade.addGame(b, .{
        .name = "road-fighter",
        .keys = taps("enter enter esc esc c enter") ++ "key down f\n" ++ taps("z help esc esc m p space") ++ "key up f\n" ++ taps("esc esc esc f enter esc"),
    });
}

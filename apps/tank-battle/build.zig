//! Builds Tank Battle, a game in Rust. See ../arcade/build.zig, which has the steps.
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
        .name = "tank-battle",
        .keys = taps("enter enter esc esc c enter") ++ "key down c\n" ++ taps("space") ++ "key up c\n" ++ taps("help c esc p p esc f enter esc"),
    });
}

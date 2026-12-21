//! Opens the counter on its own. Esc there goes back, which ends the app.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}

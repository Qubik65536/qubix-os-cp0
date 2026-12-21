//! Opens Tools: a menu of two counters, an inventory, a stopwatch and two forms.
//!
//!     zig build examples        builds tools and counter in zig-out/bin
//!     zig build test            runs their tests with the kit's
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;

test {
    _ = @import("examples_test.zig");
}

pub fn main(init: std.process.Init) !void {
    var app: App = .{};
    try kit.run(init, &app);
}

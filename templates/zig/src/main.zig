//! The app: the demo catalogue of the Qubix kit. Change it into your own app.

const std = @import("std");
const kit = @import("kit");
const Catalogue = @import("catalogue.zig").Catalogue;

pub fn main(init: std.process.Init) !void {
    var catalogue: Catalogue = .{};
    try kit.run(init, &catalogue);
}

test {
    _ = @import("catalogue.zig");
    _ = @import("demos.zig");
    _ = @import("control.zig");
    _ = @import("ui.zig");
}

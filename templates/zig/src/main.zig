//! The app: the demo catalogue of the Qubix kit. Change it into your own app.

const std = @import("std");
const kit = @import("kit");
const Catalogue = @import("catalogue.zig").Catalogue;

pub fn main(init: std.process.Init) !void {
    var catalogue: Catalogue = .{};
    try kit.run(init, &catalogue);
}

test "the app reads the tour example it was opened for, and may report it twice" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", "camera-zoom");
    // Without io the report writes nothing: the test runner's standard output is its own.
    kit.example.load(null, &environment);
    try std.testing.expectEqualStrings("camera-zoom", kit.example.name().?);
    kit.example.done();
    kit.example.done();
}

test {
    _ = @import("catalogue.zig");
    _ = @import("demos.zig");
    _ = @import("control.zig");
    _ = @import("ui.zig");
}

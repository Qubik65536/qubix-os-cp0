//! Settings: display, sound, radios, keys, power and the order of Quick Controls.

const std = @import("std");
const kit = @import("kit");
const Settings = @import("screen.zig").Settings;

var screen: Settings = .{};
var path_buffer: [1024]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    if (kit.settings.path(init.environ_map, &path_buffer)) |path| {
        screen.storage = .{ .io = init.io, .path = path };
        screen.values = kit.settings.load(init.io, path);
    }
    try kit.run(init, &screen);
}

test {
    _ = @import("screen.zig");
}

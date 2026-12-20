//! Settings: display, sound, radios, keys, power and the order of Quick Controls.
//!
//!     settings [setting]
//!
//! With a setting's name, such as screen-timeout or quick-controls, its group opens with it
//! selected, as Search on Home does.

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
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 1 and !screen.openAt(arguments[1])) std.log.info("no setting is called {s}", .{arguments[1]});
    try kit.run(init, &screen);
}

test {
    _ = @import("screen.zig");
}

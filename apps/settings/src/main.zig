//! Settings: display, sound, radios, networks, keys, power, the clock, updates and the order of
//! Quick Controls.
//!
//!     settings [setting]
//!
//! With a setting's name, such as screen-timeout or quick-controls, its group opens with it
//! selected, as Search on Home does.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Settings = @import("screen.zig").Settings;

var screen: Settings = .{};
var path_buffer: [1024]u8 = undefined;
var state_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
var controls: kit.DeviceControls = undefined;

pub fn main(init: std.process.Init) !void {
    kit.apt.guard(init.environ_map);
    if (kit.settings.path(init.environ_map, &path_buffer)) |path| {
        screen.storage = .{ .io = init.io, .path = path };
        screen.readValues();
    }
    controls = .init(init.io, init.environ_map, null, &screen.values);
    screen.controls = &controls;
    screen.readLevels();
    // In the emulator the device's own settings are invented.
    if (builtin.os.tag == .linux and kit.hardware.mayUse(init.environ_map))
        screen.begin(init.io, init.environ_map, kit.paths.state(init.environ_map, "settings", &state_buffer) orelse "")
    else
        Settings.beginSample();
    defer screen.close();
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 1 and !screen.openAt(arguments[1])) std.log.info("no setting is called {s}", .{arguments[1]});
    try kit.run(init, &screen);
    // A change made just before the end still reaches the device.
    controls.finish();
}

test {
    _ = @import("screen.zig");
    _ = @import("change.zig");
    _ = @import("wifi.zig");
    _ = @import("bluetooth.zig");
    _ = @import("services.zig");
    _ = @import("facts.zig");
    _ = @import("zone_page.zig");
    _ = @import("updates.zig");
    _ = @import("licences.zig");
}

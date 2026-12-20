//! SSH: an outbound client. Lists the connections saved in ~/.ssh/config, pinned ones first,
//! and opens the selected one with ssh in Terminal.
//!
//! QUBIX_HOME, or else HOME, is the home folder; QUBIX_SSH_PINS names the pins file, which is
//! otherwise ssh-pins in the configuration folder of the kit.

const std = @import("std");
const kit = @import("kit");
const pins = @import("pins.zig");
const Ssh = @import("screen.zig").Ssh;

// Too large for the stack, with the hosts and the paths.
var ssh: Ssh = undefined;

/// The device's name, for the title. Linux keeps it in /etc/hostname.
fn deviceName(io: std.Io, buffer: []u8) ?[]const u8 {
    const text = std.Io.Dir.cwd().readFile(io, "/etc/hostname", buffer) catch return null;
    const name = std.mem.trim(u8, text, " \t\r\n");
    return if (name.len == 0) null else name;
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const real_home = environment.get("HOME");
    const home = kit.paths.home(environment) orelse ".";
    var device: [64]u8 = undefined;
    var pins_path: [1024]u8 = undefined;
    ssh.init(init.io, .{
        .home = home,
        .pins = pins.path(environment, &pins_path),
        // Terminal lies beside SSH, as every built-in app lies beside the system.
        .programs = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null,
        // ssh itself reads ~/.ssh/config of HOME, not of QUBIX_HOME.
        .config_is_default = real_home != null and std.mem.eql(u8, home, real_home.?),
        .user = environment.get("USER") orelse environment.get("LOGNAME"),
        .device = deviceName(init.io, &device),
    });
    try kit.run(init, &ssh);
}

test {
    _ = @import("config.zig");
    _ = @import("pins.zig");
    _ = @import("screen.zig");
    _ = @import("shell.zig");
}

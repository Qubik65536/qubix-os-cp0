//! Tailscale: the devices on the active tailnet, their connection checks, SSH to them, and
//! switching between saved tailnets.

const std = @import("std");
const kit = @import("kit");
const screen = @import("screen.zig");

// Too large for the stack, with each device's checks.
var tailscale: screen.Tailscale = undefined;

pub fn main(init: std.process.Init) !void {
    const sample = init.environ_map.get("QUBIX_TAILSCALE_SAMPLE");
    const source: screen.Source = if (sample) |folder| .{ .sample = folder } else .command;
    // Terminal lies beside this app, as every built-in app lies beside the system.
    const folder = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null;
    tailscale.init(init.io, source, folder);
    try kit.run(init, &tailscale);
}

test {
    _ = @import("checks.zig");
    _ = @import("job.zig");
    _ = @import("profiles.zig");
    _ = @import("screen.zig");
    _ = @import("status.zig");
}

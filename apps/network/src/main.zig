//! Network: the device's connections, with addresses, netmask, gateway and default route.

const std = @import("std");
const kit = @import("kit");
const Network = @import("screen.zig").Network;

// Too large for the stack, with its file buffer.
var network: Network = undefined;

pub fn main(init: std.process.Init) !void {
    network = .{ .io = init.io, .root = init.environ_map.get("QUBIX_LINUX_ROOT") orelse "" };
    network.refresh();
    try kit.run(init, &network);
}

test {
    _ = @import("connections.zig");
    _ = @import("screen.zig");
}

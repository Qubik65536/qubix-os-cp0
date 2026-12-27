//! Network: the device's connections, with addresses, netmask, gateway and default route.

const std = @import("std");
const kit = @import("kit");
const Network = @import("screen.zig").Network;

// Too large for the stack, with its file buffer.
var network: Network = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    network = .{ .io = init.io, .root = environment.get("QUBIX_LINUX_ROOT") orelse "", .scan_file = environment.get("QUBIX_WIFI_SCAN") };
    // Reading the addresses is harmless, but a scan uses the radio of the computer.
    network.wifi.may_scan = kit.hardware.mayUse(environment);
    network.refresh();
    defer network.wifi.close();
    try kit.run(init, &network);
}

test {
    _ = @import("channels.zig");
    _ = @import("connections.zig");
    _ = @import("scan.zig");
    _ = @import("screen.zig");
}

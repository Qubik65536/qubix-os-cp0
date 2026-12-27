//! The active tailnet, from `tailscale status --json`: its name, whether Tailscale runs, and
//! each other device with its name, address and whether it is online.

const std = @import("std");

pub const max_devices = 128;
/// The longest name that DNS allows for a device.
pub const max_name = 63;
pub const max_address = 40;
/// Room for the ID of a device, and for its key where an ID is missing.
pub const max_id = 80;

pub const Path = enum {
    /// Packets go straight to the device.
    direct,
    /// Packets go through one of Tailscale's relay servers (DERP).
    relay,
    /// Online, but no path is known yet.
    unknown,

    pub fn label(self: Path) []const u8 {
        return switch (self) {
            .direct => "Direct",
            .relay => "Relay",
            .unknown => "Online",
        };
    }
};

pub const State = enum {
    running,
    stopped,
    needs_login,
    starting,
    other,

    fn parse(text: []const u8) State {
        const names = [_]struct { []const u8, State }{
            .{ "Running", .running },        .{ "Stopped", .stopped },
            .{ "NeedsLogin", .needs_login }, .{ "NeedsMachineAuth", .needs_login },
            .{ "Starting", .starting },      .{ "NoState", .starting },
        };
        for (names) |entry| if (std.mem.eql(u8, entry[0], text)) return entry[1];
        return .other;
    }
};

pub const Device = struct {
    id_buffer: [max_id]u8 = undefined,
    id_len: usize = 0,
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    address_buffer: [max_address]u8 = undefined,
    address_len: usize = 0,
    online: bool = false,
    /// The path that Tailscale reports, before any check of our own.
    path: Path = .unknown,

    /// What stays the same when the device gets another name or address, and is never that of another device.
    pub fn id(self: *const Device) []const u8 {
        return self.id_buffer[0..self.id_len];
    }

    pub fn name(self: *const Device) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn address(self: *const Device) []const u8 {
        return self.address_buffer[0..self.address_len];
    }

    /// Online devices first, then by name.
    fn before(_: void, a: Device, b: Device) bool {
        if (a.online != b.online) return a.online;
        return std.mem.lessThan(u8, a.name(), b.name());
    }
};

pub const Tailnet = struct {
    name_buffer: [64]u8 = undefined,
    name_len: usize = 0,
    state: State = .other,
    devices: [max_devices]Device = undefined,
    count: usize = 0,

    pub fn name(self: *const Tailnet) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn all(self: *const Tailnet) []const Device {
        return self.devices[0..self.count];
    }

    pub fn online(self: *const Tailnet) usize {
        var total: usize = 0;
        for (self.all()) |device| total += @intFromBool(device.online);
        return total;
    }

    /// The place of the device with the ID.
    pub fn find(self: *const Tailnet, wanted: []const u8) ?usize {
        for (self.all(), 0..) |*device, index| if (std.mem.eql(u8, device.id(), wanted)) return index;
        return null;
    }

    /// The place of the first device with the name, for the samples and the tests.
    pub fn findName(self: *const Tailnet, wanted: []const u8) ?usize {
        for (self.all(), 0..) |*device, index| if (std.mem.eql(u8, device.name(), wanted)) return index;
        return null;
    }
};

/// The fields we read; Tailscale writes many more.
const Node = struct {
    ID: []const u8 = "",
    HostName: []const u8 = "",
    DNSName: []const u8 = "",
    TailscaleIPs: ?[]const []const u8 = null,
    Online: bool = false,
    CurAddr: []const u8 = "",
    Relay: []const u8 = "",
};

const Status = struct {
    BackendState: []const u8 = "",
    CurrentTailnet: ?struct { Name: []const u8 = "" } = null,
    MagicDNSSuffix: []const u8 = "",
    Peer: ?std.json.ArrayHashMap(Node) = null,
};

fn copyInto(buffer: []u8, text: []const u8) usize {
    const length = @min(buffer.len, text.len);
    @memcpy(buffer[0..length], text[0..length]);
    return length;
}

/// The name people know a device by: the first part of its MagicDNS name, or its host name.
fn nameOf(node: Node) []const u8 {
    const first = node.DNSName[0 .. std.mem.indexOfScalar(u8, node.DNSName, '.') orelse node.DNSName.len];
    return if (first.len > 0) first else node.HostName;
}

/// The IPv4 address when there is one, as ping and ssh take it most easily.
fn addressOf(node: Node) []const u8 {
    const addresses = node.TailscaleIPs orelse return "";
    for (addresses) |address| if (std.mem.indexOfScalar(u8, address, ':') == null) return address;
    return if (addresses.len > 0) addresses[0] else "";
}

fn pathOf(node: Node) Path {
    if (node.CurAddr.len > 0) return .direct;
    if (node.Relay.len > 0) return .relay;
    return .unknown;
}

/// Parses the status. `scratch` holds what the parser allocates, so nothing is left behind.
pub fn parse(text: []const u8, scratch: []u8, tailnet: *Tailnet) !void {
    var fixed: std.heap.FixedBufferAllocator = .init(scratch);
    const status = try std.json.parseFromSliceLeaky(Status, fixed.allocator(), text, .{ .ignore_unknown_fields = true });
    tailnet.* = .{ .state = .parse(status.BackendState) };
    const title = if (status.CurrentTailnet) |current| current.Name else status.MagicDNSSuffix;
    tailnet.name_len = copyInto(&tailnet.name_buffer, title);
    const peers = status.Peer orelse return;
    for (peers.map.keys(), peers.map.values()) |key, node| {
        // In a larger tailnet the devices that are online go first, as those can be used.
        const place = if (tailnet.count < max_devices) tailnet.count else for (tailnet.all(), 0..) |*kept, index| {
            if (node.Online and !kept.online) break index;
        } else continue;
        var device: Device = .{ .online = node.Online };
        device.id_len = copyInto(&device.id_buffer, if (node.ID.len > 0) node.ID else key);
        device.name_len = copyInto(&device.name_buffer, nameOf(node));
        device.address_len = copyInto(&device.address_buffer, addressOf(node));
        device.path = pathOf(node);
        tailnet.devices[place] = device;
        if (place == tailnet.count) tailnet.count += 1;
    }
    std.mem.sort(Device, tailnet.devices[0..tailnet.count], {}, Device.before);
}

var test_scratch: [256 * 1024]u8 = undefined;

const sample_status =
    \\{
    \\  "Version": "1.80.0",
    \\  "BackendState": "Running",
    \\  "Self": { "HostName": "cardputer", "DNSName": "cardputer.home.example.", "Online": true },
    \\  "CurrentTailnet": { "Name": "home.example", "MagicDNSSuffix": "home.example", "MagicDNSEnabled": true },
    \\  "Peer": {
    \\    "nodekey:01": { "HostName": "pi", "DNSName": "pi.home.example.", "TailscaleIPs": ["100.64.0.4", "fd7a:115c:a1e0::4"],
    \\                    "Online": false, "CurAddr": "", "Relay": "fra", "RxBytes": 12 },
    \\    "nodekey:02": { "HostName": "Laptop-7", "DNSName": "laptop.home.example.", "TailscaleIPs": ["fd7a:115c:a1e0::2", "100.64.0.2"],
    \\                    "Online": true, "CurAddr": "192.0.2.20:41641", "Relay": "fra" },
    \\    "nodekey:03": { "HostName": "nas", "DNSName": "", "TailscaleIPs": ["100.64.0.3"], "Online": true, "Relay": "fra" }
    \\  }
    \\}
;

test "a status lists the other devices, online ones first" {
    var tailnet: Tailnet = .{};
    try parse(sample_status, &test_scratch, &tailnet);
    try std.testing.expectEqual(State.running, tailnet.state);
    try std.testing.expectEqualStrings("home.example", tailnet.name());
    try std.testing.expectEqual(3, tailnet.count);
    try std.testing.expectEqual(2, tailnet.online());
    const laptop = tailnet.devices[0];
    try std.testing.expectEqualStrings("laptop", laptop.name());
    try std.testing.expectEqualStrings("100.64.0.2", laptop.address());
    try std.testing.expectEqual(Path.direct, laptop.path);
    const nas = tailnet.devices[1];
    try std.testing.expectEqualStrings("nas", nas.name());
    try std.testing.expectEqual(Path.relay, nas.path);
    try std.testing.expect(!tailnet.devices[2].online);
    try std.testing.expectEqual(2, tailnet.findName("pi").?);
}

test "a device is known by its ID, and by its key when it has none" {
    var tailnet: Tailnet = .{};
    try parse(
        \\{ "BackendState": "Running", "Peer": {
        \\  "nodekey:01": { "ID": "n1", "DNSName": "nas.home.example.", "Online": true },
        \\  "nodekey:02": { "DNSName": "pi.home.example.", "Online": true } } }
    , &test_scratch, &tailnet);
    try std.testing.expectEqualStrings("nas", tailnet.devices[tailnet.find("n1").?].name());
    try std.testing.expectEqualStrings("pi", tailnet.devices[tailnet.find("nodekey:02").?].name());
    try std.testing.expectEqual(null, tailnet.find("nas"));
}

test "a tailnet larger than the list keeps the devices that are online, by their whole names" {
    var text: [(max_devices + 10) * 128]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&text);
    try writer.writeAll("{\"BackendState\": \"Running\", \"Peer\": {");
    for (0..max_devices + 8) |number| {
        try writer.print("\"{d}\": {{\"DNSName\": \"a-device-with-a-rather-long-name-{d}.home.example.\", \"Online\": {}}},", .{ number, number, number >= max_devices });
    }
    try writer.writeAll("\"last\": {\"HostName\": \"last\"}}}");
    const tailnet = struct {
        var value: Tailnet = .{};
    };
    try parse(writer.buffered(), &test_scratch, &tailnet.value);
    try std.testing.expectEqual(max_devices, tailnet.value.count);
    try std.testing.expectEqual(8, tailnet.value.online());
    try std.testing.expectEqualStrings("a-device-with-a-rather-long-name-128", tailnet.value.devices[0].name());
    try std.testing.expectEqual(1, tailnet.value.findName("a-device-with-a-rather-long-name-129").?);
}

test "a stopped Tailscale has a state and no devices" {
    var tailnet: Tailnet = .{};
    try parse("{\"BackendState\": \"Stopped\", \"Peer\": null}", &test_scratch, &tailnet);
    try std.testing.expectEqual(State.stopped, tailnet.state);
    try std.testing.expectEqual(0, tailnet.count);
    try parse("{\"BackendState\": \"NeedsLogin\"}", &test_scratch, &tailnet);
    try std.testing.expectEqual(State.needs_login, tailnet.state);
}

test "output that isn't a status is an error" {
    var tailnet: Tailnet = .{};
    try std.testing.expectError(error.SyntaxError, parse("failed to connect to local tailscaled", &test_scratch, &tailnet));
}

//! The device's connections, as Linux describes them in /sys and /proc: each interface with its
//! link state, IPv4 address, netmask and gateway, which one carries the default route, and the
//! Wi-Fi signal.
//!
//! /proc/net/fib_trie lists the addresses without their interface, so on the device each interface
//! is also asked for its own: Wi-Fi and Ethernet are often on the same network.
//!
//! QUBIX_LINUX_ROOT names a folder that stands in for /, to try the app with simulated files.

const builtin = @import("builtin");
const std = @import("std");

pub const max_connections = 8;

pub const Kind = enum {
    wifi,
    ethernet,
    other,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .wifi => "Wi-Fi",
            .ethernet => "Ethernet",
            .other => "Network",
        };
    }
};

pub const Connection = struct {
    name_buffer: [16]u8 = undefined,
    name_len: usize = 0,
    kind: Kind = .other,
    is_up: bool = false,
    address: ?u32 = null,
    /// The netmask as a prefix length, such as 24 for 255.255.255.0.
    prefix: ?u6 = null,
    gateway: ?u32 = null,
    /// In dBm, for Wi-Fi.
    signal: ?i32 = null,
    /// The local network that the netmask selects, from the routes.
    network: ?u32 = null,

    pub fn name(self: *const Connection) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

pub const Snapshot = struct {
    connections: [max_connections]Connection = undefined,
    count: usize = 0,
    /// The connection with the default route, the one used to reach other networks.
    default_route: ?usize = null,

    pub fn all(self: *const Snapshot) []const Connection {
        return self.connections[0..self.count];
    }

    /// Wi-Fi first, then Ethernet, then the rest; by name within each.
    fn before(_: void, a: Connection, b: Connection) bool {
        if (a.kind != b.kind) return @backingInt(a.kind) < @backingInt(b.kind);
        return std.mem.lessThan(u8, a.name(), b.name());
    }

    pub fn find(self: *const Snapshot, wanted: []const u8) ?usize {
        for (self.all(), 0..) |*connection, index| if (std.mem.eql(u8, connection.name(), wanted)) return index;
        return null;
    }
};

/// An address as Linux writes it in /proc/net/route: eight hex digits, in the byte order of the
/// machine, which is little endian on the device.
pub fn parseRouteAddress(text: []const u8) ?u32 {
    const value = std.fmt.parseInt(u32, text, 16) catch return null;
    return @byteSwap(value);
}

pub fn parseDotted(text: []const u8) ?u32 {
    var parts = std.mem.splitScalar(u8, text, '.');
    var value: u32 = 0;
    for (0..4) |_| value = value << 8 | (std.fmt.parseInt(u8, parts.next() orelse return null, 10) catch return null);
    return if (parts.next() == null) value else null;
}

pub fn writeDotted(address: u32, buffer: *[16]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d}.{d}.{d}", .{ address >> 24, address >> 16 & 255, address >> 8 & 255, address & 255 }) catch unreachable;
}

pub fn maskOf(prefix: u6) u32 {
    return if (prefix == 0) 0 else ~@as(u32, 0) << @intCast(32 - @as(u7, prefix));
}

/// From the start of the name, as Linux and systemd name interfaces.
fn kindOf(name: []const u8) Kind {
    if (std.mem.startsWith(u8, name, "wl")) return .wifi;
    if (std.mem.startsWith(u8, name, "eth") or std.mem.startsWith(u8, name, "en")) return .ethernet;
    return .other;
}

/// The interfaces that /proc/net/wireless lists, and their signal level in dBm.
pub fn parseWireless(text: []const u8, snapshot: *Snapshot) void {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const index = snapshot.find(std.mem.trim(u8, line[0..colon], " ")) orelse continue;
        const connection = &snapshot.connections[index];
        connection.kind = .wifi;
        var columns = std.mem.tokenizeScalar(u8, line[colon + 1 ..], ' ');
        _ = columns.next(); // status
        _ = columns.next(); // link quality
        const level = std.mem.trimEnd(u8, columns.next() orelse continue, ".");
        if (connection.is_up) connection.signal = std.fmt.parseInt(i32, level, 10) catch null;
    }
}

/// Netmasks, gateways and the default route from /proc/net/route. An interface can have several
/// default routes, in any order. The one with the lowest metric is used: it gives the interface its
/// gateway, and the lowest of all wins the default.
pub fn parseRoutes(text: []const u8, snapshot: *Snapshot) void {
    var best_metric: u32 = std.math.maxInt(u32);
    var metrics: [max_connections]u32 = @splat(std.math.maxInt(u32));
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    _ = lines.next(); // the column names
    while (lines.next()) |line| {
        var columns = std.mem.tokenizeAny(u8, line, " \t");
        const index = snapshot.find(columns.next() orelse continue) orelse continue;
        const connection = &snapshot.connections[index];
        if (!connection.is_up) continue;
        const destination = parseRouteAddress(columns.next() orelse continue) orelse continue;
        const gateway = parseRouteAddress(columns.next() orelse continue) orelse continue;
        _ = columns.next(); // flags
        _ = columns.next(); // references
        _ = columns.next(); // use
        const metric = std.fmt.parseInt(u32, columns.next() orelse continue, 10) catch continue;
        const mask = parseRouteAddress(columns.next() orelse continue) orelse continue;
        if (destination == 0 and mask == 0) {
            if (connection.gateway == null or metric < metrics[index]) {
                connection.gateway = gateway;
                metrics[index] = metric;
            }
            if (metric < best_metric) {
                best_metric = metric;
                snapshot.default_route = index;
            }
        } else if (gateway == 0 and connection.prefix == null) {
            connection.prefix = @intCast(@popCount(mask));
            connection.network = destination;
        }
    }
}

/// The interfaces' own addresses, from the LOCAL entries of /proc/net/fib_trie. Each belongs to
/// the connection whose network contains it.
pub fn parseAddresses(text: []const u8, snapshot: *Snapshot) void {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    var last: ?u32 = null;
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " |-+");
        if (std.mem.endsWith(u8, trimmed, "host LOCAL")) {
            const address = last orelse continue;
            for (snapshot.connections[0..snapshot.count]) |*connection| {
                const prefix = connection.prefix orelse continue;
                const network = connection.network orelse continue;
                if (address & maskOf(prefix) == network and connection.address == null) connection.address = address;
            }
        } else last = parseDotted(trimmed);
    }
}

/// Whether an interface can carry traffic. Tunnels, such as tailscale0, and some USB links never
/// say "up": their state stays "unknown", and the carrier tells.
fn isUp(operstate: []const u8, carrier: []const u8) bool {
    const state = std.mem.trim(u8, operstate, " \n");
    if (std.mem.eql(u8, state, "up")) return true;
    return std.mem.eql(u8, state, "unknown") and std.mem.eql(u8, std.mem.trim(u8, carrier, " \n"), "1");
}

/// Asks Linux for an address of the interface: its own, or its netmask.
fn askLinux(name: []const u8, question: enum { address, netmask }) ?u32 {
    const linux = std.os.linux;
    // struct ifreq, with a struct sockaddr_in as the answer.
    var request: extern struct { name: [16]u8 = @splat(0), family: u16 = 0, port: u16 = 0, address: [4]u8 = @splat(0), rest: [16]u8 = @splat(0) } = .{};
    if (name.len >= request.name.len) return null;
    @memcpy(request.name[0..name.len], name);
    const socket = linux.socket(linux.AF.INET, linux.SOCK.DGRAM | linux.SOCK.CLOEXEC, 0);
    if (linux.errno(socket) != .SUCCESS) return null;
    defer _ = linux.close(@intCast(socket));
    const number: u32 = switch (question) {
        .address => linux.SIOCGIFADDR,
        .netmask => linux.SIOCGIFNETMASK,
    };
    if (linux.errno(linux.ioctl(@intCast(socket), number, @intFromPtr(&request))) != .SUCCESS) return null;
    return std.mem.readInt(u32, &request.address, .big);
}

/// Gives each connection the address that its interface has.
fn askAddresses(snapshot: *Snapshot) void {
    for (snapshot.connections[0..snapshot.count]) |*connection| {
        if (!connection.is_up) continue;
        connection.address = askLinux(connection.name(), .address);
        connection.prefix = if (askLinux(connection.name(), .netmask)) |mask| @intCast(@popCount(mask)) else null;
    }
}

/// The largest routes or addresses file that is read whole.
pub const max_text = 64 * 1024;

/// Reads everything; the routes need to be read before the addresses.
pub fn read(io: std.Io, root: []const u8, snapshot: *Snapshot, routes_text: *[max_text]u8) void {
    snapshot.* = .{};
    var path_buffer: [256]u8 = undefined;
    const net = std.fmt.bufPrint(&path_buffer, "{s}/sys/class/net", .{root}) catch return;
    var folder = std.Io.Dir.cwd().openDir(io, net, .{ .iterate = true }) catch return;
    defer folder.close(io);
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (std.mem.eql(u8, entry.name, "lo") or snapshot.count == max_connections or entry.name.len > 16) continue;
        var connection: Connection = .{ .name_len = entry.name.len, .kind = kindOf(entry.name) };
        @memcpy(connection.name_buffer[0..entry.name.len], entry.name);
        var state_path: [64]u8 = undefined;
        var state: [16]u8 = undefined;
        const state_file = std.fmt.bufPrint(&state_path, "{s}/operstate", .{entry.name}) catch continue;
        const operstate = folder.readFile(io, state_file, &state) catch "";
        var carrier: [4]u8 = undefined;
        const carrier_file = std.fmt.bufPrint(&state_path, "{s}/carrier", .{entry.name}) catch continue;
        connection.is_up = isUp(operstate, folder.readFile(io, carrier_file, &carrier) catch "");
        snapshot.connections[snapshot.count] = connection;
        snapshot.count += 1;
    }
    const cwd = std.Io.Dir.cwd();
    const proc = std.fmt.bufPrint(&path_buffer, "{s}/proc/net/", .{root}) catch return;
    var name_buffer: [256]u8 = undefined;
    const wireless = std.fmt.bufPrint(&name_buffer, "{s}wireless", .{proc}) catch return;
    parseWireless(cwd.readFile(io, wireless, routes_text) catch "", snapshot);
    std.mem.sort(Connection, snapshot.connections[0..snapshot.count], {}, Snapshot.before);
    const route = std.fmt.bufPrint(&name_buffer, "{s}route", .{proc}) catch return;
    parseRoutes(cwd.readFile(io, route, routes_text) catch "", snapshot);
    const trie = std.fmt.bufPrint(&name_buffer, "{s}fib_trie", .{proc}) catch return;
    parseAddresses(cwd.readFile(io, trie, routes_text) catch "", snapshot);
    if (builtin.os.tag == .linux and root.len == 0) askAddresses(snapshot);
}

test "addresses as Linux writes them" {
    try std.testing.expectEqual(0xC0000201, parseRouteAddress("010200C0").?); // 192.0.2.1
    try std.testing.expectEqual(0xC0000201, parseDotted("192.0.2.1").?);
    try std.testing.expectEqual(null, parseDotted("192.0.2"));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("255.255.255.0", writeDotted(maskOf(24), &buffer));
    try std.testing.expectEqual(0, maskOf(0));
}

const sample_route =
    \\Iface    Destination    Gateway     Flags    RefCnt    Use    Metric    Mask        MTU    Window    IRTT
    \\wlan0    00000000    010200C0    0003    0    0    600    00000000    0    0    0
    \\eth0    00000000    016433C6    0003    0    0    100    00000000    0    0    0
    \\wlan0    000200C0    00000000    0001    0    0    600    00FFFFFF    0    0    0
    \\eth0    006433C6    00000000    0001    0    0    100    00FFFFFF    0    0    0
;

const sample_trie =
    \\Main:
    \\  +-- 0.0.0.0/0 3 0 5
    \\     |-- 0.0.0.0
    \\        /0 universe UNICAST
    \\     +-- 192.0.2.0/24 2 0 2
    \\        |-- 192.0.2.42
    \\           /32 host LOCAL
    \\     +-- 198.51.100.0/24 2 0 2
    \\        |-- 198.51.100.7
    \\           /32 host LOCAL
;

const sample_wireless =
    \\Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE
    \\ face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22
    \\ wlan0: 0000   52.  -58.  -256        0      0      0      0      0        0
;

fn sample(states: []const struct { []const u8, bool }) Snapshot {
    var snapshot: Snapshot = .{};
    for (states) |state| {
        var connection: Connection = .{ .name_len = state[0].len, .kind = kindOf(state[0]), .is_up = state[1] };
        @memcpy(connection.name_buffer[0..state[0].len], state[0]);
        snapshot.connections[snapshot.count] = connection;
        snapshot.count += 1;
    }
    parseWireless(sample_wireless, &snapshot);
    std.mem.sort(Connection, snapshot.connections[0..snapshot.count], {}, Snapshot.before);
    parseRoutes(sample_route, &snapshot);
    parseAddresses(sample_trie, &snapshot);
    return snapshot;
}

test "both connections up: Ethernet has the lower metric and the default route" {
    const snapshot = sample(&.{ .{ "eth0", true }, .{ "wlan0", true } });
    const wifi = snapshot.connections[0];
    const ethernet = snapshot.connections[1];
    try std.testing.expectEqualStrings("wlan0", wifi.name());
    try std.testing.expectEqual(Kind.wifi, wifi.kind);
    try std.testing.expectEqual(parseDotted("192.0.2.42"), wifi.address);
    try std.testing.expectEqual(24, wifi.prefix.?);
    try std.testing.expectEqual(parseDotted("192.0.2.1"), wifi.gateway);
    try std.testing.expectEqual(-58, wifi.signal.?);
    try std.testing.expectEqual(parseDotted("198.51.100.7"), ethernet.address);
    try std.testing.expectEqual(24, ethernet.prefix.?);
    try std.testing.expectEqual(1, snapshot.default_route.?);
}

test "an interface with two default routes shows the gateway that is used, whichever comes first" {
    const main = "wlan0 00000000 010200C0 0003 0 0 10 00000000 0 0 0\n";
    const backup = "wlan0 00000000 020200C0 0003 0 0 60 00000000 0 0 0\n";
    for ([_][]const u8{ "Iface\n" ++ main ++ backup, "Iface\n" ++ backup ++ main }) |text| {
        var snapshot: Snapshot = .{ .count = 1 };
        snapshot.connections[0] = .{ .name_len = 5, .is_up = true };
        @memcpy(snapshot.connections[0].name_buffer[0..5], "wlan0");
        parseRoutes(text, &snapshot);
        try std.testing.expectEqual(parseDotted("192.0.2.1"), snapshot.connections[0].gateway);
        try std.testing.expectEqual(0, snapshot.default_route.?);
    }
}

test "a link that goes down loses its values, and the default moves" {
    const snapshot = sample(&.{ .{ "eth0", false }, .{ "wlan0", true } });
    const ethernet = snapshot.connections[1];
    try std.testing.expect(!ethernet.is_up);
    try std.testing.expectEqual(null, ethernet.address);
    try std.testing.expectEqual(null, ethernet.gateway);
    try std.testing.expectEqual(0, snapshot.default_route.?);
}

test "no link up: no route" {
    const snapshot = sample(&.{ .{ "eth0", false }, .{ "wlan0", false } });
    try std.testing.expectEqual(null, snapshot.default_route);
    try std.testing.expectEqual(null, snapshot.connections[0].signal);
}

test "a tunnel whose state stays unknown is up while it has a carrier" {
    try std.testing.expect(isUp("up\n", "1\n"));
    try std.testing.expect(isUp("unknown\n", "1\n"));
    try std.testing.expect(!isUp("unknown\n", ""));
    try std.testing.expect(!isUp("down\n", "0\n"));
    try std.testing.expect(!isUp("dormant\n", "1\n"));
}

test "Wi-Fi is known by its name when Linux lists no signal" {
    try std.testing.expectEqual(Kind.wifi, kindOf("wlan0"));
    try std.testing.expectEqual(Kind.wifi, kindOf("wlx020000000001"));
    try std.testing.expectEqual(Kind.ethernet, kindOf("enx020000000002"));
    try std.testing.expectEqual(Kind.other, kindOf("tailscale0"));
}

test "Linux gives an interface its own address and netmask" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    try std.testing.expectEqual(parseDotted("127.0.0.1"), askLinux("lo", .address));
    try std.testing.expectEqual(parseDotted("255.0.0.0"), askLinux("lo", .netmask));
    try std.testing.expectEqual(null, askLinux("no-such-link", .address));
    var snapshot: Snapshot = .{ .count = 1 };
    snapshot.connections[0] = .{ .name_len = 2, .is_up = true };
    snapshot.connections[0].name_buffer[0..2].* = "lo".*;
    askAddresses(&snapshot);
    try std.testing.expectEqual(parseDotted("127.0.0.1"), snapshot.connections[0].address);
    try std.testing.expectEqual(8, snapshot.connections[0].prefix.?);
}

test "the simulated files in sample/ read as two connections" {
    var snapshot: Snapshot = .{};
    var buffer: [max_text]u8 = undefined;
    // The tests run in the app's folder, or in the repository's when its build runs them.
    for ([_][]const u8{ "sample", "apps/network/sample" }) |root| {
        if (snapshot.count == 0) read(std.testing.io, root, &snapshot, &buffer);
    }
    try std.testing.expectEqual(2, snapshot.count);
    try std.testing.expectEqual(Kind.wifi, snapshot.connections[0].kind);
}

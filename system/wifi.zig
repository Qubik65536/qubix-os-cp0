//! The Wi-Fi networks nearby, read from a scan in the format of `iw dev wlan0 scan`, for OS
//! setup and the lock screen.
//!
//! Each network starts at a line "BSS <address>(on wlan0)", which ends in "-- associated" for
//! the one this device is connected to. A network with the Privacy capability is secured: by a
//! password, unless its authentication suite is IEEE 802.1X, which is an enterprise network.
//! Networks that hide their name are left out; setup has a row to type one.
//!
//! The system doesn't scan by itself yet. A sample takes its place: the file that
//! QUBIX_WIFI_SCAN names, or iw-scan.txt under QUBIX_LINUX_ROOT, as the Network app reads them,
//! or else the few networks below.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

pub const max_networks = 6;
pub const max_name = 32;

pub const Security = enum {
    open,
    personal,
    /// Signing in with an account. Setup doesn't support it.
    enterprise,

    pub fn label(self: Security) []const u8 {
        return switch (self) {
            .open => "Open",
            .personal => "Personal",
            .enterprise => "Unsupported",
        };
    }
};

pub const Network = struct {
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    security: Security = .open,
    /// In dBm.
    signal: i32 = -100,
    associated: bool = false,

    pub fn name(self: *const Network) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

/// The networks of a scan, strongest first, each name once.
pub const Scan = struct {
    networks: [max_networks]Network = undefined,
    count: usize = 0,
    /// The network this device is connected to, also when it is not among the strongest.
    connected: ?Network = null,

    pub fn all(self: *const Scan) []const Network {
        return self.networks[0..self.count];
    }

    /// The network this device is connected to, if the scan saw it.
    pub fn associated(self: *const Scan) ?*const Network {
        return if (self.connected) |*network| network else null;
    }

    /// Keeps a network, in signal order. A weaker one with the same name, or one past the
    /// strongest few, is dropped.
    fn add(self: *Scan, network: Network) void {
        if (network.name_len == 0) return;
        if (network.associated) self.connected = network;
        for (self.networks[0..self.count], 0..) |*kept, index| {
            if (!std.mem.eql(u8, kept.name(), network.name())) continue;
            if (kept.signal >= network.signal) {
                kept.associated = kept.associated or network.associated;
                return;
            }
            var stronger = network;
            stronger.associated = stronger.associated or kept.associated;
            std.mem.copyForwards(Network, self.networks[index .. self.count - 1], self.networks[index + 1 .. self.count]);
            self.count -= 1;
            return self.add(stronger);
        }
        var at: usize = 0;
        while (at < self.count and self.networks[at].signal >= network.signal) at += 1;
        if (at == max_networks) return;
        const last = @min(self.count, max_networks - 1);
        std.mem.copyBackwards(Network, self.networks[at + 1 .. last + 1], self.networks[at..last]);
        self.networks[at] = network;
        self.count = last + 1;
    }
};

/// Reads the text of a scan.
pub fn parse(text: []const u8) Scan {
    var scan: Scan = .{};
    var current: ?Network = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (std.mem.startsWith(u8, line, "BSS ")) {
            if (current) |network| scan.add(network);
            current = .{ .associated = std.mem.indexOf(u8, line, "associated") != null };
            continue;
        }
        const network = if (current) |*found| found else continue;
        const field = std.mem.trimStart(u8, line, " \t");
        if (std.mem.cutPrefix(u8, field, "SSID: ")) |ssid| {
            if (network.name_len == 0) {
                network.name_len = @min(ssid.len, max_name);
                @memcpy(network.name_buffer[0..network.name_len], ssid[0..network.name_len]);
            }
        } else if (std.mem.cutPrefix(u8, field, "signal: ")) |value| {
            const number = value[0 .. std.mem.indexOfAny(u8, value, ". ") orelse value.len];
            network.signal = std.fmt.parseInt(i32, number, 10) catch network.signal;
        } else if (std.mem.startsWith(u8, field, "capability:")) {
            if (std.mem.indexOf(u8, field, "Privacy") != null and network.security == .open) network.security = .personal;
        } else if (std.mem.indexOf(u8, field, "Authentication suites:") != null) {
            if (std.mem.indexOf(u8, field, "802.1X") != null) network.security = .enterprise;
        }
    }
    if (current) |network| scan.add(network);
    return scan;
}

/// The networks of the sample when nothing names a scan: one of each kind.
pub const sample =
    \\BSS 02:00:00:00:00:01(on wlan0)
    \\    capability: ESS Privacy ShortSlotTime (0x0411)
    \\    signal: -52.00 dBm
    \\    SSID: Secured network
    \\BSS 02:00:00:00:00:02(on wlan0)
    \\    capability: ESS ShortSlotTime (0x0401)
    \\    signal: -61.00 dBm
    \\    SSID: Open network
    \\BSS 02:00:00:00:00:03(on wlan0)
    \\    capability: ESS Privacy ShortSlotTime (0x0411)
    \\    signal: -70.00 dBm
    \\    SSID: Enterprise network
    \\    RSN:     * Version: 1
    \\         * Authentication suites: IEEE 802.1X
    \\
;

/// Where the sample scan is: QUBIX_WIFI_SCAN, or iw-scan.txt under QUBIX_LINUX_ROOT. Null when
/// neither is set.
pub fn samplePath(environment: *const std.process.Environ.Map, buffer: []u8) ?[]const u8 {
    if (environment.get("QUBIX_WIFI_SCAN")) |path| if (path.len > 0) return path;
    const root = environment.get("QUBIX_LINUX_ROOT") orelse return null;
    if (root.len == 0) return null;
    return std.fmt.bufPrint(buffer, "{s}/iw-scan.txt", .{root}) catch null;
}

/// Reads a saved scan. A missing file is an error, so that setup can say so.
pub fn readFile(io: std.Io, path: []const u8) !Scan {
    var buffer: [16 * 1024]u8 = undefined;
    return parse(try kit.paths.readFile(io, .cwd(), path, &buffer));
}

/// The interface in /proc/net/wireless, which has two lines of headings first.
fn interfaceOf(table: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeScalar(u8, table, '\n');
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        return std.mem.trim(u8, line[0..colon], " ");
    }
    return null;
}

/// A network may have any bytes as its name. Only text can be shown.
fn shownName(name: []const u8) []const u8 {
    if (!std.unicode.utf8ValidateSlice(name)) return "";
    for (name) |byte| if (byte < ' ' or byte == 0x7f) return "";
    return name;
}

/// The name of the network this device is on, from Linux. Any user may ask, and it needs no
/// scan. Empty without a connection.
pub fn connectedName(io: std.Io, buffer: *[max_name]u8) []const u8 {
    if (builtin.os.tag != .linux) return "";
    const linux = std.os.linux;
    var table: [1024]u8 = undefined;
    const interface = interfaceOf(std.Io.Dir.cwd().readFile(io, "/proc/net/wireless", &table) catch return "") orelse return "";
    // struct iwreq with a struct iw_point, and SIOCGIWESSID, from linux/wireless.h.
    const Request = extern struct { interface: [16]u8 = @splat(0), name: [*]u8, length: u16, flags: u16 = 0 };
    const get_name = 0x8b1b;
    var request: Request = .{ .name = buffer, .length = buffer.len };
    if (interface.len >= request.interface.len) return "";
    @memcpy(request.interface[0..interface.len], interface);
    const opened = linux.socket(linux.AF.INET, linux.SOCK.DGRAM | linux.SOCK.CLOEXEC, 0);
    if (linux.errno(opened) != .SUCCESS) return "";
    const socket: i32 = @intCast(opened);
    defer _ = linux.close(socket);
    if (linux.errno(linux.ioctl(socket, get_name, @intFromPtr(&request))) != .SUCCESS) return "";
    return shownName(buffer[0..@min(request.length, buffer.len)]);
}

test "the wireless interface comes from Linux's table, and a name must be text" {
    const table =
        \\Inter-| sta-|   Quality        |   Discarded packets
        \\ face | tus | link level noise |  nwid  crypt   frag
        \\ wlan0: 0000   70.  -40.  -256        0      0      0
    ;
    try std.testing.expectEqualStrings("wlan0", interfaceOf(table).?);
    try std.testing.expectEqual(null, interfaceOf("Inter-| sta-|\n face | tus |\n"));
    try std.testing.expectEqualStrings("home \xe7\xbd\x91", shownName("home \xe7\xbd\x91"));
    try std.testing.expectEqualStrings("", shownName("a\x1b[2J"));
    try std.testing.expectEqualStrings("", shownName("\xff\xfe"));
}

test "a scan lists named networks, strongest first, each name once" {
    const scan = parse(
        \\BSS 02:00:00:00:00:01(on wlan0)
        \\    capability: ESS Privacy ShortSlotTime (0x0411)
        \\    signal: -70.00 dBm
        \\    SSID: office
        \\BSS 02:00:00:00:00:02(on wlan0) -- associated
        \\    signal: -58.00 dBm
        \\    SSID: home
        \\    capability: ESS Privacy (0x0011)
        \\BSS 02:00:00:00:00:03(on wlan0)
        \\    signal: -40.00 dBm
        \\    SSID:
        \\BSS 02:00:00:00:00:04(on wlan0)
        \\    capability: ESS Privacy (0x0011)
        \\    signal: -50.00 dBm
        \\    SSID: office
        \\BSS 02:00:00:00:00:05(on wlan0)
        \\    signal: -80.00 dBm
        \\    SSID: cafe
        \\
    );
    try std.testing.expectEqual(3, scan.count);
    try std.testing.expectEqualStrings("office", scan.networks[0].name());
    try std.testing.expectEqual(-50, scan.networks[0].signal);
    try std.testing.expectEqualStrings("home", scan.networks[1].name());
    try std.testing.expectEqual(Security.open, scan.networks[2].security);
    try std.testing.expectEqualStrings("home", scan.associated().?.name());
}

test "the sample has one network of each kind, and a full scan keeps the strongest" {
    const scan = parse(sample);
    try std.testing.expectEqual(3, scan.count);
    try std.testing.expectEqual(Security.personal, scan.networks[0].security);
    try std.testing.expectEqual(Security.open, scan.networks[1].security);
    try std.testing.expectEqual(Security.enterprise, scan.networks[2].security);
    try std.testing.expect(scan.associated() == null);

    var many: [2048]u8 = undefined;
    var out: std.Io.Writer = .fixed(&many);
    for (0..10) |index| try out.print("BSS 02:00:00:00:00:{d:0>2}(on wlan0)\n\tsignal: -{d}.00 dBm\n\tSSID: n{d}\n", .{ index, 90 - index, index });
    const full = parse(out.buffered());
    try std.testing.expectEqual(max_networks, full.count);
    try std.testing.expectEqualStrings("n9", full.networks[0].name());
    try std.testing.expectEqualStrings("n4", full.networks[max_networks - 1].name());
}

test "the network app's sample scan reads, with the network this device is on" {
    const io = std.testing.io;
    const scan = readFile(io, "apps/network/sample/iw-scan.txt") catch return error.SkipZigTest;
    try std.testing.expectEqual(max_networks, scan.count);
    try std.testing.expectEqualStrings("home", scan.associated().?.name());
    try std.testing.expectError(error.FileNotFound, readFile(io, "no/such/scan.txt"));
}

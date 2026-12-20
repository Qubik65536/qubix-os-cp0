//! The IP panel: each connection with its address, and the details of the selected one below.
//! It reads the files again every two seconds and keeps the selection on the same connection.
//! Enter opens the Wi-Fi channels chart, which a scan of nearby networks fills.

const std = @import("std");
const kit = @import("kit");
const channels = @import("channels.zig");
const connections = @import("connections.zig");
const scans = @import("scan.zig");

const Connection = connections.Connection;

const refresh_ms = 2000;
/// How often a running scan is looked at.
const busy_poll_ms = 200;
const visible_rows = 2;
const row_height = 24;
const details_top = 76;

pub const View = enum { ip, channels };

pub const Network = struct {
    io: std.Io,
    /// The folder that stands in for /, or "" for the real one.
    root: []const u8 = "",
    /// A saved scan to read instead of running iw, as QUBIX_WIFI_SCAN names it.
    scan_file: ?[]const u8 = null,
    snapshot: connections.Snapshot = .{},
    selected: usize = 0,
    view: View = .ip,
    wifi: channels.Channels = .{},
    since_refresh_ms: u32 = 0,
    buffer: [8192]u8 = undefined,

    /// The Wi-Fi interface to scan with.
    fn interface(self: *const Network) []const u8 {
        for (self.snapshot.all()) |*connection| if (connection.kind == .wifi) return connection.name();
        return "wlan0";
    }

    /// Scans for networks: from a saved scan in the emulator, or with iw on the device.
    pub fn scan(self: *Network) void {
        if (self.scan_file) |path| return self.wifi.readFile(self.io, path);
        if (self.root.len > 0) {
            var path: [256]u8 = undefined;
            const saved = std.fmt.bufPrint(&path, "{s}/iw-scan.txt", .{self.root}) catch return;
            return self.wifi.readFile(self.io, saved);
        }
        self.wifi.startScan(self.io, self.interface());
    }

    /// Reads the files again, keeping the selection on the connection it was on. The first time,
    /// it also scans for networks, for the Wi-Fi channel.
    pub fn refresh(self: *Network) void {
        var kept: [16]u8 = undefined;
        var kept_len: usize = 0;
        if (self.selected < self.snapshot.count) {
            const name = self.snapshot.connections[self.selected].name();
            @memcpy(kept[0..name.len], name);
            kept_len = name.len;
        }
        connections.read(self.io, self.root, &self.snapshot, &self.buffer);
        self.selected = self.snapshot.find(kept[0..kept_len]) orelse @min(self.selected, self.snapshot.count -| 1);
        self.since_refresh_ms = 0;
        if (!self.wifi.scanned and self.wifi.problem == .scanning and !self.wifi.isScanning()) self.scan();
    }

    pub fn handleKey(self: *Network, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        if (self.view == .channels) {
            if (event.is(.esc)) self.view = .ip;
            _ = self.wifi.handleKey(event);
            return .none;
        }
        if (event.is(.esc)) return .quit;
        if (event.is(.enter)) {
            self.view = .channels;
            // Fresh readings for the chart.
            if (!self.wifi.isScanning() and self.wifi.since_scan_ms >= refresh_ms) self.scan();
        }
        const up = event.is(.up) or (event.key == .character and event.key.character == 'f');
        const down = event.is(.down) or (event.key == .character and event.key.character == 'x');
        if (up) self.selected -|= 1;
        if (down and self.selected + 1 < self.snapshot.count) self.selected += 1;
        return .none;
    }

    fn scanInterval(self: *const Network) u32 {
        return if (self.view == .channels) channels.scan_every_ms else channels.scan_idle_ms;
    }

    pub fn tickInterval(self: *const Network) ?u32 {
        if (self.wifi.isScanning()) return busy_poll_ms;
        return @min(refresh_ms -| self.since_refresh_ms, self.scanInterval() -| self.wifi.since_scan_ms);
    }

    pub fn tick(self: *Network, elapsed_ms: u32) void {
        self.since_refresh_ms +|= elapsed_ms;
        self.wifi.since_scan_ms +|= elapsed_ms;
        _ = self.wifi.poll(self.interface());
        if (self.since_refresh_ms >= refresh_ms) self.refresh();
        if (!self.wifi.isScanning() and self.wifi.since_scan_ms >= self.scanInterval()) self.scan();
    }

    fn renderRow(self: *const Network, canvas: *kit.Canvas, theme: *const kit.Theme, index: usize, row: usize) void {
        const connection = &self.snapshot.connections[index];
        const rect: kit.Rect = .{ .x = 4, .y = 22 + @as(i32, @intCast(row)) * row_height, .w = 312, .h = row_height - 2 };
        var label: [16]u8 = undefined;
        const is_default = self.snapshot.default_route == index;
        const name = std.fmt.bufPrint(&label, "{s} {s}", .{ if (is_default) "*" else " ", connection.kind.label() }) catch unreachable;
        const is_selected = index == self.selected;
        kit.widgets.drawListItem(canvas, theme, rect, null, name, is_selected);
        var address: [16]u8 = undefined;
        const value = if (!connection.is_up) "Disconnected" else if (connection.address) |ip| connections.writeDotted(ip, &address) else "No address";
        const filled = is_selected and theme.selected == .fill;
        kit.mono.drawRightAligned(canvas, 308, rect.y + 7, value, if (filled) theme.text_on_main else theme.name);
    }

    fn renderValue(canvas: *kit.Canvas, theme: *const kit.Theme, y: i32, label: []const u8, value: []const u8) void {
        kit.mono.draw(canvas, 8, y, label, theme.text);
        kit.mono.drawRightAligned(canvas, 312, y, value, theme.name);
    }

    /// The link row: the channel and signal for Wi-Fi, when it is connected.
    fn writeLink(self: *const Network, connection: *const Connection, buffer: []u8) []const u8 {
        if (!connection.is_up) return "Disconnected";
        const channel = if (connection.kind == .wifi) self.wifi.linkChannel() else null;
        if (channel) |number| {
            if (connection.signal) |dbm| return std.fmt.bufPrint(buffer, "Channel {d}   {d} dBm", .{ number, dbm }) catch unreachable;
            return std.fmt.bufPrint(buffer, "Channel {d}", .{number}) catch unreachable;
        }
        if (connection.signal) |dbm| return std.fmt.bufPrint(buffer, "{d} dBm", .{dbm}) catch unreachable;
        return "Connected";
    }

    fn renderDetails(self: *const Network, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const connection = &self.snapshot.connections[self.selected];
        var title: [40]u8 = undefined;
        kit.mono.draw(canvas, 8, details_top, std.fmt.bufPrint(&title, "{s} / {s}", .{ connection.kind.label(), connection.name() }) catch unreachable, theme.highlight);
        // Without a default route nothing reaches other networks, which matters most.
        const state = if (self.snapshot.default_route == null)
            "No route"
        else if (!connection.is_up)
            "Link down"
        else if (self.snapshot.default_route == self.selected) "Default route" else "Connected";
        kit.mono.drawRightAligned(canvas, 312, details_top, state, theme.text);
        var mask: [16]u8 = undefined;
        var gateway: [16]u8 = undefined;
        var link: [32]u8 = undefined;
        renderValue(canvas, theme, details_top + 20, "Netmask", if (connection.prefix) |prefix| connections.writeDotted(connections.maskOf(prefix), &mask) else "--");
        renderValue(canvas, theme, details_top + 38, "Gateway", if (connection.gateway) |ip| connections.writeDotted(ip, &gateway) else "--");
        renderValue(canvas, theme, details_top + 56, "Link", self.writeLink(connection, &link));
    }

    pub fn render(self: *const Network, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.view == .channels) return self.wifi.render(canvas, context);
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        if (self.snapshot.count == 0) {
            kit.mono.draw(canvas, 8, 40, "No network interfaces found.", theme.name);
            kit.mono.draw(canvas, 8, 60, "Linux lists them in /sys/class/net.", theme.text);
        } else {
            const first = (self.selected + 1) -| visible_rows;
            for (first..@min(first + visible_rows, self.snapshot.count), 0..) |index, row| self.renderRow(canvas, theme, index, row);
            self.renderDetails(canvas, theme);
        }
        kit.widgets.drawTitleBar(canvas, theme, "network", context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "f/x", .action = "select" },
            .{ .key = "ent", .action = "channels" },
            .{ .key = "esc", .action = "back" },
        }, if (self.snapshot.count > visible_rows) .{ .count = self.snapshot.count, .current = self.selected } else null);
    }

    /// Puts the app in a state for a documentation picture, with the simulated files in "root":
    /// the IP panel with Wi-Fi selected, or the 2.4 GHz chart on the connected channel.
    pub fn showSample(self: *Network, io: std.Io, root: []const u8, view: View) void {
        self.* = .{ .io = io, .root = root };
        self.refresh();
        self.view = view;
    }
};

var test_canvas: kit.Canvas = .{};
var test_network: Network = undefined;
var escape_network: Network = undefined;

fn sampleRoot() []const u8 {
    std.Io.Dir.cwd().access(std.testing.io, "sample/iw-scan.txt", .{}) catch return "apps/network/sample";
    return "sample";
}

fn sampleNetwork() Network {
    var network: Network = .{ .io = std.testing.io };
    // The tests run in the app's folder, or in the repository's when its build runs them.
    for ([_][]const u8{ "sample", "apps/network/sample" }) |root| {
        if (network.snapshot.count > 0) break;
        network.root = root;
        network.refresh();
    }
    return network;
}

fn letterKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

test "the selection stays on the list and on its connection" {
    var network = sampleNetwork();
    try std.testing.expectEqual(2, network.snapshot.count);
    _ = network.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    _ = network.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(1, network.selected);
    network.refresh();
    try std.testing.expectEqualStrings("eth0", network.snapshot.connections[network.selected].name());
    _ = network.handleKey(.{ .key = .{ .named = .up }, .down = true });
    _ = network.handleKey(.{ .key = .{ .named = .up }, .down = true });
    try std.testing.expectEqual(0, network.selected);
    try std.testing.expectEqual(kit.Action.quit, network.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
}

const route_both =
    \\Iface    Destination    Gateway     Flags    RefCnt    Use    Metric    Mask        MTU    Window    IRTT
    \\wlan0    00000000    010200C0    0003    0    0    600    00000000    0    0    0
    \\eth0    00000000    016433C6    0003    0    0    100    00000000    0    0    0
    \\wlan0    000200C0    00000000    0001    0    0    600    00FFFFFF    0    0    0
    \\eth0    006433C6    00000000    0001    0    0    100    00FFFFFF    0    0    0
    \\
;

const route_wifi =
    \\Iface    Destination    Gateway     Flags    RefCnt    Use    Metric    Mask        MTU    Window    IRTT
    \\wlan0    00000000    010200C0    0003    0    0    600    00000000    0    0    0
    \\wlan0    000200C0    00000000    0001    0    0    600    00FFFFFF    0    0    0
    \\
;

const route_ethernet =
    \\Iface    Destination    Gateway     Flags    RefCnt    Use    Metric    Mask        MTU    Window    IRTT
    \\eth0    00000000    016433C6    0003    0    0    100    00000000    0    0    0
    \\eth0    006433C6    00000000    0001    0    0    100    00FFFFFF    0    0    0
    \\
;

/// Simulated files in a temporary folder, as Linux would show them with each link up or down.
fn writeState(directory: *std.testing.TmpDir, wifi_up: bool, ethernet_up: bool) !void {
    const io = std.testing.io;
    const dir = directory.dir;
    try dir.createDirPath(io, "sys/class/net/wlan0");
    try dir.createDirPath(io, "sys/class/net/eth0");
    try dir.createDirPath(io, "proc/net");
    try dir.writeFile(io, .{ .sub_path = "sys/class/net/wlan0/operstate", .data = if (wifi_up) "up\n" else "down\n" });
    try dir.writeFile(io, .{ .sub_path = "sys/class/net/eth0/operstate", .data = if (ethernet_up) "up\n" else "down\n" });
    const route = if (wifi_up and ethernet_up) route_both else if (wifi_up) route_wifi else if (ethernet_up) route_ethernet else route_wifi[0 .. std.mem.indexOfScalar(u8, route_wifi, '\n').? + 1];
    try dir.writeFile(io, .{ .sub_path = "proc/net/route", .data = route });
    var trie: [1024]u8 = undefined;
    const sample = try std.Io.Dir.cwd().readFile(io, try std.fmt.bufPrint(&trie, "{s}/proc/net/fib_trie", .{sampleRoot()}), &trie);
    try dir.writeFile(io, .{ .sub_path = "proc/net/fib_trie", .data = sample });
    var wireless: [1024]u8 = undefined;
    var path: [256]u8 = undefined;
    const wireless_text = try std.Io.Dir.cwd().readFile(io, try std.fmt.bufPrint(&path, "{s}/proc/net/wireless", .{sampleRoot()}), &wireless);
    try dir.writeFile(io, .{ .sub_path = "proc/net/wireless", .data = wireless_text });
    var scan: [8192]u8 = undefined;
    const scan_text = try std.Io.Dir.cwd().readFile(io, try std.fmt.bufPrint(&path, "{s}/iw-scan.txt", .{sampleRoot()}), &scan);
    try dir.writeFile(io, .{ .sub_path = "iw-scan.txt", .data = scan_text });
}

test "a link that drops clears its values; the star follows the default route" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var root_buffer: [512]u8 = undefined;
    try writeState(&directory, true, true);
    const root = root_buffer[0..try directory.dir.realPathFile(std.testing.io, ".", &root_buffer)];
    var network: Network = .{ .io = std.testing.io, .root = root };
    network.refresh();
    // Both up: Ethernet has the default route, Wi-Fi is selected, with its details.
    try std.testing.expectEqual(0, network.selected);
    try std.testing.expectEqual(1, network.snapshot.default_route.?);
    const wifi = &network.snapshot.connections[0];
    try std.testing.expectEqual(connections.parseDotted("192.0.2.42"), wifi.address);
    var link: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Channel 6   -58 dBm", network.writeLink(wifi, &link));
    // Ethernet drops: its values clear and the star moves to Wi-Fi.
    _ = network.handleKey(letterKey('x'));
    try writeState(&directory, true, false);
    network.refresh();
    try std.testing.expectEqualStrings("eth0", network.snapshot.connections[network.selected].name());
    const ethernet = &network.snapshot.connections[1];
    try std.testing.expectEqual(null, ethernet.address);
    try std.testing.expectEqual(null, ethernet.gateway);
    try std.testing.expectEqual(null, ethernet.prefix);
    try std.testing.expectEqualStrings("Disconnected", network.writeLink(ethernet, &link));
    try std.testing.expectEqual(0, network.snapshot.default_route.?);
    // Both down: no route.
    try writeState(&directory, false, false);
    network.refresh();
    try std.testing.expectEqual(null, network.snapshot.default_route);
    try std.testing.expectEqual(1, network.selected);
    try std.testing.expectEqual(null, network.snapshot.connections[0].signal);
    // Back up: the values return.
    try writeState(&directory, true, true);
    network.refresh();
    try std.testing.expectEqual(connections.parseDotted("198.51.100.7"), network.snapshot.connections[1].address);
    try std.testing.expectEqual(1, network.snapshot.default_route.?);
}

test "channels 6 and 11: the chart, the count and the strongest signal agree" {
    var network = sampleNetwork();
    _ = network.handleKey(namedKey(.enter));
    try std.testing.expectEqual(View.channels, network.view);
    // It opens on the connected network's channel.
    try std.testing.expectEqual(scans.Band.ghz_2_4, network.wifi.band);
    try std.testing.expectEqual(6, network.wifi.channel());
    try std.testing.expectEqual(5, network.wifi.reading().count);
    try std.testing.expectEqual(-52, network.wifi.reading().strongest.?);
    for (0..5) |_| _ = network.handleKey(letterKey('c'));
    try std.testing.expectEqual(11, network.wifi.channel());
    try std.testing.expectEqual(2, network.wifi.reading().count);
    try std.testing.expectEqual(-74, network.wifi.reading().strongest.?);
    // Channel 6 is the busiest, so it has the tallest bar.
    const most = scans.busiest(&network.wifi.scan, .ghz_2_4);
    try std.testing.expectEqual(5, most);
    try std.testing.expect(scans.barHeight(5, most, 40) > scans.barHeight(2, most, 40));
    // An empty channel shows zero and no signal.
    _ = network.handleKey(namedKey(.left));
    try std.testing.expectEqual(10, network.wifi.channel());
    try std.testing.expectEqual(scans.Reading{}, network.wifi.reading());
    // B changes bands and each band keeps its own channel.
    _ = network.handleKey(letterKey('b'));
    try std.testing.expectEqual(scans.Band.ghz_5, network.wifi.band);
    try std.testing.expectEqual(36, network.wifi.channel());
    _ = network.handleKey(letterKey('b'));
    try std.testing.expectEqual(10, network.wifi.channel());
    // The ends of a band hold.
    for (0..20) |_| _ = network.handleKey(letterKey('z'));
    try std.testing.expectEqual(1, network.wifi.channel());
    try std.testing.expectEqual(kit.Action.none, network.handleKey(namedKey(.esc)));
    try std.testing.expectEqual(View.ip, network.view);
}

test "a saved scan can come from QUBIX_WIFI_SCAN, and a missing one is told" {
    var network: Network = .{ .io = std.testing.io, .scan_file = "/no/such/scan.txt" };
    network.scan();
    try std.testing.expectEqual(channels.Problem.failed, network.wifi.problem.?);
    try std.testing.expect(!network.wifi.scanned);
}

test "every state renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var network = sampleNetwork();
        network.render(&test_canvas, context);
        network.view = .channels;
        network.render(&test_canvas, context);
        network.wifi.band = .ghz_5;
        network.render(&test_canvas, context);
        for (std.enums.values(channels.Problem)) |problem| {
            network.wifi.scanned = false;
            network.wifi.problem = problem;
            network.render(&test_canvas, context);
        }
        network.view = .ip;
        network.snapshot.connections[0].is_up = false;
        network.snapshot.default_route = null;
        network.render(&test_canvas, context);
        network.snapshot.count = 0;
        network.render(&test_canvas, context);
    }
}

/// Esc leads out of every view within two presses.
fn leadsOut(network: *const Network) !void {
    escape_network = network.*;
    for (0..2) |_| if (escape_network.handleKey(namedKey(.esc)) == .quit) return;
    return error.EscDoesNotLeadOut;
}

test "thousands of random keys keep every rule" {
    const keys = [_]kit.KeyEvent{
        namedKey(.up),  namedKey(.down), namedKey(.left), namedKey(.right), namedKey(.enter), namedKey(.esc),
        letterKey('f'), letterKey('x'),  letterKey('z'),  letterKey('c'),   letterKey('b'),   letterKey('B'),
        letterKey('c'), letterKey('z'),  letterKey('q'),
    };
    var prng: std.Random.DefaultPrng = .init(0x5eed);
    const random = prng.random();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    test_network = sampleNetwork();
    const network = &test_network;
    var quits: usize = 0;
    for (0..4000) |step| {
        if (step % 97 == 96) network.tick(channels.scan_every_ms);
        if (network.handleKey(keys[random.uintLessThan(usize, keys.len)]) == .quit) {
            quits += 1;
            test_network = sampleNetwork();
        }
        try std.testing.expect(network.selected < @max(network.snapshot.count, 1));
        const wifi = &network.wifi;
        try std.testing.expect(wifi.selected[@backingInt(wifi.band)] < wifi.band.channels().len);
        // The readings below the chart agree with the bar of the selected channel.
        const reading = wifi.reading();
        var counted: usize = 0;
        var strongest: ?i32 = null;
        for (wifi.scan.all()) |*found| {
            const place = found.place() orelse continue;
            if (place.band != wifi.band or place.channel != wifi.channel()) continue;
            counted += 1;
            strongest = @max(strongest orelse found.signal.?, found.signal.?);
        }
        try std.testing.expectEqual(counted, reading.count);
        try std.testing.expectEqual(strongest, reading.strongest);
        try std.testing.expectEqual(reading.count == 0, reading.strongest == null);
        network.render(&test_canvas, context);
        if (step % 50 == 0) try leadsOut(network);
    }
    try std.testing.expect(quits > 0);
}

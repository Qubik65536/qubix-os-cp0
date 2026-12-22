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
/// Connections in view above the details, in compact rows so that the details fit; more
/// scroll, with page dots.
const visible_rows = 2;

pub const View = enum { ip, channels };

pub const Network = struct {
    io: std.Io,
    /// The folder that stands in for /, or "" for the real one.
    root: []const u8 = "",
    /// A saved scan to read instead of running iw, as QUBIX_WIFI_SCAN names it.
    scan_file: ?[]const u8 = null,
    snapshot: connections.Snapshot = .{},
    selected: usize = 0,
    showing: View = .ip,
    wifi: channels.Channels = .{},
    since_refresh_ms: u32 = 0,
    buffer: [connections.max_text]u8 = undefined,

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
        const direction = channels.navOf(event);
        // A held key moves, but opens, changes bands and leaves only once.
        if (!event.down or (event.repeat and direction == null)) return .none;
        if (self.showing == .channels) {
            if (event.is(.esc)) self.showing = .ip;
            _ = self.wifi.handleKey(event);
            return .none;
        }
        if (event.is(.esc)) return .quit;
        if (event.is(.enter)) {
            self.showing = .channels;
            // Fresh readings for the chart.
            if (!self.wifi.isScanning() and self.wifi.since_scan_ms >= refresh_ms) self.scan();
        }
        if (direction == .up) self.selected -|= 1;
        if (direction == .down and self.selected + 1 < self.snapshot.count) self.selected += 1;
        return .none;
    }

    fn scanInterval(self: *const Network) u32 {
        return if (self.showing == .channels) channels.scan_every_ms else channels.scan_idle_ms;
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

    fn item(self: *const Network, ui: *kit.Ui, index: usize) kit.ui.ListItem {
        const connection = &self.snapshot.connections[index];
        const is_default = self.snapshot.default_route == index;
        var address: [16]u8 = undefined;
        const value = if (!connection.is_up) "Disconnected" else if (connection.address) |ip| connections.writeDotted(ip, &address) else "No Address";
        // A star marks the default route.
        return .{ .label = ui.print("{s} {s}", .{ if (is_default) "*" else " ", connection.kind.label() }), .value = ui.keepBytes(value) };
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

    /// The state of the selected connection, beside its name.
    fn stateText(self: *const Network) []const u8 {
        const connection = &self.snapshot.connections[self.selected];
        // Without a default route nothing reaches other networks, which matters most.
        if (self.snapshot.default_route == null) return "No Route";
        if (!connection.is_up) return "Link Down";
        return if (self.snapshot.default_route == self.selected) "Default Route" else "Connected";
    }

    /// The selected connection's name and state, then its netmask, gateway and link.
    fn details(self: *const Network, ui: *kit.Ui) *kit.ui.Element {
        const connection = &self.snapshot.connections[self.selected];
        var mask: [16]u8 = undefined;
        var gateway: [16]u8 = undefined;
        var link: [32]u8 = undefined;
        const values = [_][]const u8{
            ui.keepBytes(if (connection.prefix) |prefix| connections.writeDotted(connections.maskOf(prefix), &mask) else "--"),
            ui.keepBytes(if (connection.gateway) |ip| connections.writeDotted(ip, &gateway) else "--"),
            ui.keepBytes(self.writeLink(connection, &link)),
        };
        return ui.column().paddingX(.medium).paddingTop(.tiny).gap(.medium).children(.{
            ui.row().children(.{
                ui.textf("{s} / {s}", .{ connection.kind.label(), connection.name() }).color(.highlight),
                ui.spacer(),
                ui.text(self.stateText()),
            }),
            ui.descriptionList(&.{ "Netmask", "Gateway", "Link" }, ui.keep(values).?, .{}),
        });
    }

    pub fn view(self: *const Network, ui: *kit.Ui) void {
        if (self.showing == .channels) return self.wifi.view(ui);
        ui.title("Network");
        ui.hints(&.{
            .{ .key = "F/X", .action = "Select" },
            .{ .key = "Ent", .action = "Channels" },
            .{ .key = "Esc", .action = "Back" },
        });
        if (self.snapshot.count == 0) return ui.add(ui.emptyState("There are no network interfaces.", .{ .detail = "Linux lists them in /sys/class/net." }));
        if (self.snapshot.count > visible_rows) ui.pages(self.snapshot.count, self.selected);
        const rows: kit.ListState = .{ .selected = self.selected, .rows = visible_rows };
        const first = rows.first(self.snapshot.count);
        var items: [visible_rows]kit.ui.ListItem = undefined;
        const shown = @min(visible_rows, self.snapshot.count - first);
        for (0..shown) |offset| items[offset] = self.item(ui, first + offset);
        ui.add(.{ ui.listWindow(&rows, items[0..shown], self.snapshot.count, .{ .compact = true }), self.details(ui) });
    }

    /// The whole frame, for the snapshots, which draw Network outside the runtime.
    pub fn render(self: *const Network, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// Puts the app in a state for a documentation picture, with the simulated files in "root":
    /// the IP panel with Wi-Fi selected, or the 2.4 GHz chart on the connected channel.
    pub fn showSample(self: *Network, io: std.Io, root: []const u8, shown: View) void {
        self.* = .{ .io = io, .root = root };
        self.refresh();
        self.showing = shown;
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

test "a held key moves, but opens, changes bands and leaves only once" {
    var network = sampleNetwork();
    const held = struct {
        fn of(event: kit.KeyEvent) kit.KeyEvent {
            var again = event;
            again.repeat = true;
            return again;
        }
    }.of;
    // A letter typed with Shift is the same key.
    _ = network.handleKey(letterKey('X'));
    try std.testing.expectEqual(1, network.selected);
    _ = network.handleKey(held(letterKey('f')));
    try std.testing.expectEqual(0, network.selected);
    _ = network.handleKey(held(namedKey(.enter)));
    try std.testing.expectEqual(View.ip, network.showing);
    _ = network.handleKey(namedKey(.enter));
    _ = network.handleKey(held(letterKey('b')));
    try std.testing.expectEqual(scans.Band.ghz_2_4, network.wifi.band);
    _ = network.handleKey(held(letterKey('c')));
    try std.testing.expectEqual(7, network.wifi.channel());
    _ = network.handleKey(namedKey(.esc));
    try std.testing.expectEqual(kit.Action.none, network.handleKey(held(namedKey(.esc))));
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
    try std.testing.expectEqual(View.channels, network.showing);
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
    try std.testing.expectEqual(View.ip, network.showing);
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
        network.showing = .channels;
        network.render(&test_canvas, context);
        network.wifi.band = .ghz_5;
        network.render(&test_canvas, context);
        for (std.enums.values(channels.Problem)) |problem| {
            network.wifi.scanned = false;
            network.wifi.problem = problem;
            network.render(&test_canvas, context);
        }
        network.showing = .ip;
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

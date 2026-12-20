//! The IP panel: each connection with its address, and the details of the selected one below.
//! It reads the files again every two seconds and keeps the selection on the same connection.

const std = @import("std");
const kit = @import("kit");
const connections = @import("connections.zig");

const Connection = connections.Connection;

const refresh_ms = 2000;
const visible_rows = 2;
const row_height = 24;
const details_top = 76;

pub const Network = struct {
    io: std.Io,
    /// The folder that stands in for /, or "" for the real one.
    root: []const u8 = "",
    snapshot: connections.Snapshot = .{},
    selected: usize = 0,
    buffer: [8192]u8 = undefined,

    /// Reads the files again, keeping the selection on the connection it was on.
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
    }

    pub fn handleKey(self: *Network, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        if (event.is(.esc)) return .quit;
        const up = event.is(.up) or (event.key == .character and event.key.character == 'f');
        const down = event.is(.down) or (event.key == .character and event.key.character == 'x');
        if (up) self.selected -|= 1;
        if (down and self.selected + 1 < self.snapshot.count) self.selected += 1;
        return .none;
    }

    pub fn tickInterval(_: *const Network) ?u32 {
        return refresh_ms;
    }

    pub fn tick(self: *Network, _: u32) void {
        self.refresh();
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
        const link_text = if (!connection.is_up)
            "Disconnected"
        else if (connection.signal) |dbm|
            std.fmt.bufPrint(&link, "{d} dBm", .{dbm}) catch unreachable
        else
            "Connected";
        renderValue(canvas, theme, details_top + 56, "Link", link_text);
    }

    pub fn render(self: *const Network, canvas: *kit.Canvas, context: kit.Context) void {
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
            .{ .key = "esc", .action = "back" },
        }, if (self.snapshot.count > visible_rows) .{ .count = self.snapshot.count, .current = self.selected } else null);
    }
};

var test_canvas: kit.Canvas = .{};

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

test "every state renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var network = sampleNetwork();
        network.render(&test_canvas, context);
        network.snapshot.connections[0].is_up = false;
        network.snapshot.default_route = null;
        network.render(&test_canvas, context);
        network.snapshot.count = 0;
        network.render(&test_canvas, context);
    }
}

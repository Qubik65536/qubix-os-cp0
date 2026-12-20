//! Search: an inventory you narrow by typing, with counts and an empty state.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Item = struct { name: []const u8, count: u32 };
const items = [_]Item{
    .{ .name = "M3 screw", .count = 120 },
    .{ .name = "M3 nut", .count = 80 },
    .{ .name = "M3 washer", .count = 64 },
    .{ .name = "LoRa antenna", .count = 2 },
    .{ .name = "USB-C cable", .count = 3 },
    .{ .name = "SD card", .count = 5 },
};

fn matches(query: []const u8, buffer: *[items.len]Item) []const Item {
    var count: usize = 0;
    for (items) |item| {
        if (std.ascii.findIgnoreCase(item.name, query) == null) continue;
        buffer[count] = item;
        count += 1;
    }
    return buffer[0..count];
}

const Search = struct {
    query: kit.TextField = .init(20),
    /// Four rows show. Letters type, so only the arrows move.
    list: kit.ListState = .{ .rows = 4, .typing = true },

    pub fn handleKey(self: *Search, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        // The field takes characters, even with Alt, Space and Backspace. A new query starts
        // at the first match.
        if ((event.key == .character and !event.ctrl) or event.is(.space) or event.is(.backspace)) {
            var plain = event;
            plain.alt = false;
            if (self.query.handleKey(plain) == .changed or event.is(.backspace)) self.list.selected = 0;
            return .stay;
        }
        var buffer: [items.len]Item = undefined;
        const found = matches(self.query.text(), &buffer);
        if (self.list.handleKey(event, found.len)) |outcome| if (outcome == .cancel) return .leave;
        return .stay;
    }

    pub fn view(self: *const Search, ui: *kit.Ui) void {
        ui.title("stock");
        ui.hints(&.{
            .{ .key = "fn+f/x", .action = "move" },
            .{ .key = "bksp", .action = "delete" },
            .{ .key = "esc", .action = "back" },
        });
        var buffer: [items.len]Item = undefined;
        const found = matches(self.query.text(), &buffer);
        // Counts sit at the right end of each row.
        var rows: [items.len]kit.ui.ListItem = undefined;
        for (found, rows[0..found.len]) |item, *row| row.* = .{ .label = item.name, .value = ui.print("{d}", .{item.count}) };
        ui.add(.{
            ui.input(&self.query, "~$"),
            if (found.len > 0) ui.list(&self.list, rows[0..found.len], .{}) else ui.emptyState("nothing in stock by that name", .{}),
        });
    }
};

pub const demo = Demo.of(Search, .{
    .info = .{
        .name = "Search",
        .category = .recipes,
        .terms = &.{ "filter", "inventory", "stock", "find" },
        .use = "Text entry, a list and an empty state together: find a part in stock.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
});

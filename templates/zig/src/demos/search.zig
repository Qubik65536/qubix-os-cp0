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

    /// The field gets every key first, releases too, as in the catalogue's search. A new query
    /// starts at the first match, and the keys the field leaves move through the matches.
    pub fn handleKey(self: *Search, event: kit.KeyEvent) Reply {
        switch (self.query.handleKey(event)) {
            .changed => {
                self.list.selected = 0;
                return .stay;
            },
            .used => return .stay,
            .ignored => {},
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

/// A press and its release, as the keyboard sends them.
fn tap(search: *Search, event: kit.KeyEvent) Reply {
    const reply = search.handleKey(event);
    var release = event;
    release.down = false;
    _ = search.handleKey(release);
    return reply;
}

fn key(named: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = named }, .down = true };
}

fn typeText(search: *Search, text: []const u8) void {
    for (text) |letter| _ = tap(search, .{ .key = .{ .character = letter }, .down = true });
}

fn matchCount(search: *const Search) usize {
    var buffer: [items.len]Item = undefined;
    return matches(search.query.text(), &buffer).len;
}

test "the field takes spaces, two language switches, a word and Backspace; no match comes back" {
    var search: Search = .{};
    const everything = matchCount(&search);
    typeText(&search, "s");
    _ = tap(&search, key(.space));
    try std.testing.expectEqualStrings("s ", search.query.text());
    _ = tap(&search, key(.backspace));
    _ = tap(&search, key(.backspace));
    try std.testing.expectEqual(everything, matchCount(&search));
    // A word spelled in Pinyin keeps Esc, and a second Ctrl+Space is English again.
    _ = tap(&search, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    typeText(&search, "ni");
    try std.testing.expect(search.query.isComposing());
    try std.testing.expectEqual(Reply.stay, tap(&search, key(.esc)));
    try std.testing.expectEqualStrings("", search.query.text());
    _ = tap(&search, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.english, search.query.language());
    // Letters type, and the arrows move.
    _ = tap(&search, key(.down));
    try std.testing.expectEqual(1, search.list.selected);
    typeText(&search, "qqq");
    try std.testing.expectEqual(0, matchCount(&search));
    try std.testing.expectEqual(0, search.list.selected);
    for (0..3) |_| _ = tap(&search, key(.backspace));
    try std.testing.expectEqual(everything, matchCount(&search));
    try std.testing.expectEqual(Reply.leave, tap(&search, key(.esc)));
}

pub const demo = Demo.of(Search, .{
    .info = .{
        .name = "Search",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "TextField", "ui.input", "ui.list", "ListState", "ui.emptyState" },
        .terms = &.{ "filter", "inventory", "stock", "find" },
        .use = "Text entry, a list and an empty state together: find a part in stock.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
});

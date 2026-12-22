//! List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const names = [_][]const u8{ "Settings", "Files", "Terminal", "Network", "SSH", "Keyboard", "GPS", "Messages", "Listener", "NFC" };

/// The names that contain the query. Names that start with it come first.
fn matches(query: []const u8, buffer: *[names.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for ([_]bool{ true, false }) |at_start| {
        for (names) |name| {
            const at = std.ascii.findIgnoreCase(name, query) orelse continue;
            if ((at == 0) != at_start) continue;
            buffer[count] = name;
            count += 1;
        }
    }
    return buffer[0..count];
}

const List = struct {
    query: kit.TextField = .init(24),
    /// Four rows show. Letters type, so only the arrows move.
    list: kit.ListState = .{ .rows = 4, .typing = true },
    opened: ?[]const u8 = null,

    /// The field gets every key first, releases too, as in the catalogue's search. The keys it
    /// leaves move through what it found.
    pub fn handleKey(self: *List, event: kit.KeyEvent) Reply {
        if (self.opened != null) {
            if (event.phase() == .press and event.is(.esc)) self.opened = null;
            return .stay;
        }
        switch (self.query.handleKey(event)) {
            .changed => {
                self.list.selected = 0;
                return .stay;
            },
            .used => return .stay,
            .ignored => {},
        }
        var buffer: [names.len][]const u8 = undefined;
        const found = matches(self.query.text(), &buffer);
        switch (self.list.handleKey(event, found.len) orelse return .stay) {
            .select => {},
            .confirm => |index| self.opened = found[index],
            .cancel => return .leave,
        }
        return .stay;
    }

    pub fn view(self: *const List, ui: *kit.Ui) void {
        if (self.opened) |name| {
            ui.title(name);
            ui.hint("Esc", "Back");
            ui.add(ui.text("This is a placeholder. Esc returns with the query and the selection kept.").wrap().color(.name).padding(.medium));
            return;
        }
        var buffer: [names.len][]const u8 = undefined;
        const found = matches(self.query.text(), &buffer);
        ui.title("Find");
        ui.hints(&.{
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "Fn+F/X", .action = "Move" },
            .{ .key = "Esc", .action = "Back" },
        });
        ui.add(.{
            ui.input(&self.query, "~$"),
            if (found.len > 0) ui.list(&self.list, found, .{}) else ui.emptyState("No app has this in its name.", .{}),
        });
    }
};

/// A press and its release, as the keyboard sends them.
fn tap(list: *List, event: kit.KeyEvent) Reply {
    const reply = list.handleKey(event);
    var release = event;
    release.down = false;
    _ = list.handleKey(release);
    return reply;
}

fn key(named: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = named }, .down = true };
}

fn typeText(list: *List, text: []const u8) void {
    for (text) |letter| _ = tap(list, .{ .key = .{ .character = letter }, .down = true });
}

fn matchCount(list: *const List) usize {
    var buffer: [names.len][]const u8 = undefined;
    return matches(list.query.text(), &buffer).len;
}

test "the field takes spaces, two language switches, a word and Backspace; no match comes back" {
    var list: List = .{};
    const everything = matchCount(&list);
    typeText(&list, "s");
    _ = tap(&list, key(.space));
    try std.testing.expectEqualStrings("s ", list.query.text());
    _ = tap(&list, key(.backspace));
    _ = tap(&list, key(.backspace));
    try std.testing.expectEqual(everything, matchCount(&list));
    // A word spelled in Pinyin keeps Esc, and a second Ctrl+Space is English again.
    _ = tap(&list, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    typeText(&list, "ni");
    try std.testing.expect(list.query.isComposing());
    try std.testing.expectEqual(Reply.stay, tap(&list, key(.esc)));
    try std.testing.expectEqualStrings("", list.query.text());
    _ = tap(&list, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.english, list.query.language());
    // Letters type, and the arrows move.
    _ = tap(&list, key(.down));
    try std.testing.expectEqual(1, list.list.selected);
    typeText(&list, "qqq");
    try std.testing.expectEqual(0, matchCount(&list));
    try std.testing.expectEqual(0, list.list.selected);
    for (0..3) |_| _ = tap(&list, key(.backspace));
    try std.testing.expectEqual(everything, matchCount(&list));
    try std.testing.expectEqual(Reply.leave, tap(&list, key(.esc)));
}

pub const demo = Demo.of(List, .{
    .info = .{
        .name = "List",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.list", "ListState", "ui.input", "TextField" },
        .terms = &.{ "drawListItem", "drawTextField", "search", "filter" },
        .use = "Narrow down a long list by typing, as in Search.",
        .keys = "Type to filter; letters type, so Fn+F/X move. Enter opens.",
        .result = "Names that start with the text come first. The fifth match scrolls into view.",
    },
    .file = "list",
});

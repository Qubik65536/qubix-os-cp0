//! Search: type part of a name, then open the app with Enter.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;

const row_height = 26;
const visible_rows = 4;

pub const Search = struct {
    buffer: [24]u8 = undefined,
    length: usize = 0,
    selected: usize = 0,

    fn query(self: *const Search) []const u8 {
        return self.buffer[0..self.length];
    }

    /// Finds the apps whose names contain the query. Names that start with it come first.
    fn matches(self: *const Search, pages: apps.Pages, buffer: *[apps.max_apps]App) []const App {
        var count: usize = 0;
        for ([_]bool{ true, false }) |at_start| {
            for (pages) |page| for (page) |app| {
                const position = std.ascii.findIgnoreCase(app.name, self.query()) orelse continue;
                if ((position == 0) != at_start or count == buffer.len) continue;
                buffer[count] = app;
                count += 1;
            };
        }
        return buffer[0..count];
    }

    /// Returns the app to open, if the key opens one.
    pub fn handleKey(self: *Search, event: kit.KeyEvent, pages: apps.Pages) ?App {
        if (!event.down) return null;
        var buffer: [apps.max_apps]App = undefined;
        switch (event.key) {
            .character => |character| if (self.length < self.buffer.len and !event.ctrl and !event.alt) {
                self.buffer[self.length] = character;
                self.length += 1;
                self.selected = 0;
            },
            .named => |named| switch (named) {
                .backspace => {
                    self.length -|= 1;
                    self.selected = 0;
                },
                .up => self.selected -|= 1,
                .down => if (self.selected + 1 < self.matches(pages, &buffer).len) {
                    self.selected += 1;
                },
                .enter => {
                    const found = self.matches(pages, &buffer);
                    if (found.len > 0) return found[self.selected];
                },
                else => {},
            },
        }
        return null;
    }

    pub fn render(self: *const Search, canvas: *kit.Canvas, context: kit.Context, pages: apps.Pages) void {
        const theme = context.theme;
        kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", self.query());

        var buffer: [apps.max_apps]App = undefined;
        const found = self.matches(pages, &buffer);
        const first = (self.selected + 1) -| visible_rows;
        for (found[first..@min(first + visible_rows, found.len)], 0..) |*app, row| {
            const rect: kit.Rect = .{ .x = 4, .y = 48 + @as(i32, @intCast(row)) * row_height, .w = 312, .h = row_height };
            app.drawListItem(canvas, theme, rect, first + row == self.selected);
        }
        if (found.len == 0) kit.mono.draw(canvas, 12, 58, "no app has this in its name", theme.text);

        kit.widgets.drawTitleBar(canvas, theme, "find", context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }
};

const all_apps = apps.built_in[0].len + apps.built_in[1].len;

fn typeText(search: *Search, text: []const u8) void {
    for (text) |character| _ = search.handleKey(.{ .key = .{ .character = character }, .down = true }, &apps.built_in);
}

fn press(search: *Search, named: kit.NamedKey) ?App {
    return search.handleKey(.{ .key = .{ .named = named }, .down = true }, &apps.built_in);
}

test "names that start with the query come first" {
    var search: Search = .{};
    typeText(&search, "S");
    var buffer: [apps.max_apps]App = undefined;
    const found = search.matches(&apps.built_in, &buffer);
    try std.testing.expectEqualStrings("settings", found[0].name);
    try std.testing.expectEqualStrings("ssh", found[1].name);
    try std.testing.expectEqualStrings("files", found[2].name); // has an s at its end
}

test "enter opens the selected match" {
    var search: Search = .{};
    typeText(&search, "s");
    _ = press(&search, .down);
    try std.testing.expectEqualStrings("ssh", press(&search, .enter).?.name);
}

test "the selection stays on the list" {
    var search: Search = .{};
    for (0..20) |_| _ = press(&search, .down);
    try std.testing.expectEqual(all_apps - 1, search.selected);
    typeText(&search, "nfc");
    try std.testing.expectEqual(0, search.selected);
    typeText(&search, "q"); // nothing matches
    try std.testing.expect(press(&search, .enter) == null);
    for (0..9) |_| _ = press(&search, .backspace);
    try std.testing.expectEqual(0, search.length);
}

test "a long query is cut" {
    var search: Search = .{};
    for (0..60) |_| typeText(&search, "a");
    try std.testing.expectEqual(search.buffer.len, search.length);
}

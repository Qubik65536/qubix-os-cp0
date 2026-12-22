//! An example of a whole screen built with the Ui: Search, with a query, the apps that match
//! it, a title and hints. Type to filter, move with Fn+F and Fn+X, open with Enter.

const std = @import("std");
const app = @import("../app.zig");
const canvases = @import("../canvas.zig");
const events = @import("../event.zig");
const mono = @import("../font.zig").mono;
const themes = @import("../theme.zig");
const widgets = @import("../widgets.zig");
const TextField = @import("../text_field.zig").TextField;
const ListState = @import("keys.zig").ListState;
const Ui = @import("ui.zig").Ui;

const names = [_][]const u8{ "settings", "files", "terminal", "network", "ssh", "keyboard", "gps", "messages" };

/// The names that contain the query, those that start with it first.
fn matches(query: []const u8, buffer: *[names.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for ([_]bool{ true, false }) |at_start| for (names) |name| {
        const at = std.ascii.findIgnoreCase(name, query) orelse continue;
        if ((at == 0) != at_start) continue;
        buffer[count] = name;
        count += 1;
    };
    return buffer[0..count];
}

pub const Search = struct {
    query: TextField = .init(24),
    /// The letters type, so only the arrows move.
    results: ListState = .{ .rows = 4, .typing = true },
    opened: ?[]const u8 = null,

    pub fn handleKey(self: *Search, event: events.KeyEvent) app.Action {
        switch (self.query.handleKey(event)) {
            .changed => self.results.selected = 0,
            .used => {},
            .ignored => {
                var buffer: [names.len][]const u8 = undefined;
                const found = matches(self.query.text(), &buffer);
                if (self.results.handleKey(event, found.len)) |outcome| switch (outcome) {
                    .select => {},
                    .confirm => |index| self.opened = found[index],
                    .cancel => return .quit,
                };
            },
        }
        return .none;
    }

    pub fn view(self: *const Search, ui: *Ui) void {
        var buffer: [names.len][]const u8 = undefined;
        const found = matches(self.query.text(), &buffer);
        ui.title("Find");
        ui.hints(&.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } });
        ui.add(.{
            ui.input(&self.query, "~$"),
            if (found.len > 0) ui.list(&self.results, found, .{ .scroll_bar = true }) else ui.emptyState("no app has this in its name", .{}),
        });
    }
};

/// The same screen drawn with the widgets alone, to check that both give the same pixels.
fn renderByHand(search: *const Search, canvas: *canvases.Canvas, context: app.Context) void {
    const theme = context.theme;
    const rows = 4;
    search.query.draw(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$");
    var buffer: [names.len][]const u8 = undefined;
    const found = matches(search.query.text(), &buffer);
    const first = (search.results.selected + 1) -| rows;
    for (found[first..@min(first + rows, found.len)], first..) |name, position| {
        const rect: canvases.Rect = .{ .x = 4, .y = 48 + @as(i32, @intCast(position - first)) * 26, .w = 312, .h = 26 };
        widgets.drawListItem(canvas, theme, rect, null, name, position == search.results.selected);
    }
    if (found.len > rows) {
        const track = rows * 26;
        const count: i32 = @intCast(found.len);
        canvas.fill(.{ .x = 317, .y = 48 + @divTrunc(track * @as(i32, @intCast(first)), count), .w = 2, .h = @divTrunc(track * rows, count) }, theme.main);
    }
    if (found.len == 0) mono.draw(canvas, 12, 58, "no app has this in its name", theme.text);
    widgets.drawTitleBar(canvas, theme, "Find", context.status);
    widgets.drawHintBar(canvas, theme, &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } }, null);
}

var by_ui: canvases.Canvas = .{};
var by_hand: canvases.Canvas = .{};

test "the example draws what the widgets draw, in both themes, whatever is typed" {
    var prng: std.Random.DefaultPrng = .init(5);
    const random = prng.random();
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        const context: app.Context = .{ .theme = &theme, .status = .{} };
        var search: Search = .{};
        for (0..300) |_| {
            const keys = [_]events.Key{ .{ .character = 's' }, .{ .character = 'e' }, .{ .named = .backspace }, .{ .named = .down }, .{ .named = .up }, .{ .named = .enter } };
            const action = search.handleKey(.{ .key = keys[random.uintLessThan(usize, keys.len)], .down = true });
            try std.testing.expectEqual(app.Action.none, action);
            search.opened = null;
            by_ui.clear(theme.background);
            var ui: Ui = .begin(&by_ui, context);
            search.view(&ui);
            ui.end();
            by_hand.clear(theme.background);
            renderByHand(&search, &by_hand, context);
            try std.testing.expectEqualSlices(canvases.Color, &by_hand.pixels, &by_ui.pixels);
        }
    }
}

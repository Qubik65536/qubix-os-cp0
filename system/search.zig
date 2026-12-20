//! Search: type part of a name, then open an app or a setting with Enter.
//!
//! Apps and individual settings are found together. Names that start with the query come
//! first, apps before settings. Plain letters and digits type; Fn+F/X (up, down) move one
//! result and Fn+L/M (Page Up, Page Down) three.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;
const Setting = kit.settings.Setting;

const list_top = 48;
const row_height = 35;
const visible_rows = 3;
const page = visible_rows;
const name_left = 47;
const value_right = kit.width - 14;
/// Icons are 24 pixels square.
const icon_size = 24;

/// A result: an app to open, or a setting to open in Settings.
pub const Result = union(enum) {
    app: App,
    setting: Setting,

    fn name(self: *const Result) []const u8 {
        return switch (self.*) {
            .app => |*app| app.name,
            .setting => |setting| setting.label(),
        };
    }
};

pub const max_results = apps.max_apps + std.meta.fieldNames(Setting).len;

/// The second line of a setting: where Settings has it.
fn place(setting: Setting, buffer: *[32]u8) []const u8 {
    if (setting == .quick_controls) return "Settings";
    return std.fmt.bufPrint(buffer, "Settings / {s}", .{setting.group()}) catch unreachable;
}

fn drawResult(canvas: *kit.Canvas, theme: *const kit.Theme, result: *const Result, values: *const kit.settings.Values, row: usize, is_selected: bool) void {
    const rect: kit.Rect = .{ .x = 4, .y = list_top + @as(i32, @intCast(row)) * row_height, .w = kit.width - 8, .h = row_height };
    const filled = is_selected and theme.selected == .fill;
    canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
    if (is_selected and !filled) canvas.stroke(rect, 1, theme.main);
    const icon = switch (result.*) {
        .app => |*app| app.bitmap orelse app.icon.bitmap(),
        .setting => kit.Icon.settings.bitmap(),
    };
    icon.draw(canvas, rect.x + 11, rect.y + @divTrunc(rect.h - icon_size, 2), if (filled) theme.text_on_main else theme.icon);
    const first_line = rect.y + 5;
    const second_line = rect.y + 20;
    kit.mono.draw(canvas, rect.x + name_left, first_line, result.name(), if (filled) theme.text_on_main else theme.name);
    const detail_color = if (filled) theme.text_on_main else theme.text;
    switch (result.*) {
        .app => kit.mono.draw(canvas, rect.x + name_left, second_line, "App", detail_color),
        .setting => |setting| {
            var place_buffer: [32]u8 = undefined;
            kit.mono.draw(canvas, rect.x + name_left, second_line, place(setting, &place_buffer), detail_color);
            var value_buffer: [16]u8 = undefined;
            kit.mono.drawRightAligned(canvas, value_right, second_line, values.describeSetting(setting, &value_buffer), if (filled) theme.text_on_main else theme.highlight);
        },
    }
}

pub const Search = struct {
    buffer: [24]u8 = undefined,
    length: usize = 0,
    selected: usize = 0,

    pub fn query(self: *const Search) []const u8 {
        return self.buffer[0..self.length];
    }

    /// Finds the apps and settings whose names contain the query. Names that start with it
    /// come first.
    pub fn matches(self: *const Search, pages: apps.Pages, buffer: *[max_results]Result) []const Result {
        var count: usize = 0;
        for ([_]bool{ true, false }) |at_start| {
            for (pages) |group| for (group) |app| {
                const position = std.ascii.findIgnoreCase(app.name, self.query()) orelse continue;
                if ((position == 0) != at_start or count == apps.max_apps) continue;
                buffer[count] = .{ .app = app };
                count += 1;
            };
            for (std.enums.values(Setting)) |setting| {
                const position = std.ascii.findIgnoreCase(setting.label(), self.query()) orelse continue;
                if ((position == 0) != at_start) continue;
                buffer[count] = .{ .setting = setting };
                count += 1;
            }
        }
        return buffer[0..count];
    }

    /// Moves the selection, and stops at the first and the last result.
    fn move(self: *Search, pages: apps.Pages, steps: isize) void {
        var buffer: [max_results]Result = undefined;
        const count = self.matches(pages, &buffer).len;
        if (count == 0) return;
        const target = @as(isize, @intCast(self.selected)) + steps;
        self.selected = @intCast(std.math.clamp(target, 0, @as(isize, @intCast(count - 1))));
    }

    /// Returns the result to open, if the key opens one.
    pub fn handleKey(self: *Search, event: kit.KeyEvent, pages: apps.Pages) ?Result {
        if (!event.down) return null;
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
                .up => self.move(pages, -1),
                .down => self.move(pages, 1),
                .pgup => self.move(pages, -page),
                .pgdn => self.move(pages, page),
                .enter => {
                    var buffer: [max_results]Result = undefined;
                    const found = self.matches(pages, &buffer);
                    if (found.len > 0) return found[self.selected];
                },
                else => {},
            },
        }
        return null;
    }

    pub fn render(self: *const Search, canvas: *kit.Canvas, context: kit.Context, pages: apps.Pages, values: *const kit.settings.Values) void {
        const theme = context.theme;
        kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", self.query());

        var buffer: [max_results]Result = undefined;
        const found = self.matches(pages, &buffer);
        const first = (self.selected + 1) -| visible_rows;
        for (found[first..@min(first + visible_rows, found.len)], 0..) |*result, row| {
            drawResult(canvas, theme, result, values, row, first + row == self.selected);
        }
        if (found.len == 0) kit.mono.draw(canvas, 12, 58, "nothing has this in its name", theme.text);

        kit.widgets.drawTitleBar(canvas, theme, "find", context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "fn+l/m", .action = "page" },
            .{ .key = "ent", .action = "open" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }
};

const all_apps = apps.built_in_count;
const all_results = all_apps + std.meta.fieldNames(Setting).len;

fn typeText(search: *Search, text: []const u8) void {
    for (text) |character| _ = search.handleKey(.{ .key = .{ .character = character }, .down = true }, &apps.built_in);
}

fn press(search: *Search, named: kit.NamedKey) ?Result {
    return search.handleKey(.{ .key = .{ .named = named }, .down = true }, &apps.built_in);
}

fn names(search: *const Search, buffer: *[max_results]Result) [max_results][]const u8 {
    var found: [max_results][]const u8 = @splat("");
    for (search.matches(&apps.built_in, buffer), 0..) |*result, index| found[index] = result.name();
    return found;
}

test "names that start with the query come first, apps before settings" {
    var search: Search = .{};
    typeText(&search, "S");
    var buffer: [max_results]Result = undefined;
    const found = names(&search, &buffer);
    try std.testing.expectEqualStrings("settings", found[0]);
    try std.testing.expectEqualStrings("ssh", found[1]);
    try std.testing.expectEqualStrings("Screen timeout", found[2]);
    try std.testing.expectEqualStrings("files", found[3]); // has an s at its end
}

test "enter opens the selected match" {
    var search: Search = .{};
    typeText(&search, "s");
    _ = press(&search, .down);
    try std.testing.expectEqualStrings("ssh", press(&search, .enter).?.app.name);
    _ = press(&search, .down);
    try std.testing.expectEqual(Setting.screen_timeout, press(&search, .enter).?.setting);
}

test "the word quick finds Quick Controls" {
    var search: Search = .{};
    typeText(&search, "quick");
    try std.testing.expectEqual(Setting.quick_controls, press(&search, .enter).?.setting);
}

test "pages move three results and stop at both ends" {
    var search: Search = .{};
    _ = press(&search, .pgup);
    try std.testing.expectEqual(0, search.selected);
    _ = press(&search, .pgdn);
    try std.testing.expectEqual(3, search.selected);
    for (0..20) |_| _ = press(&search, .pgdn);
    try std.testing.expectEqual(all_results - 1, search.selected);
    _ = press(&search, .pgup);
    try std.testing.expectEqual(all_results - 4, search.selected);
    // A short list: one page reaches its end.
    typeText(&search, "ssh");
    _ = press(&search, .pgdn);
    try std.testing.expectEqual(0, search.selected);
    try std.testing.expectEqualStrings("ssh", search.query());
}

test "the selection stays on the list" {
    var search: Search = .{};
    for (0..all_results + 5) |_| _ = press(&search, .down);
    try std.testing.expectEqual(all_results - 1, search.selected);
    typeText(&search, "nfc");
    try std.testing.expectEqual(0, search.selected);
    typeText(&search, "q"); // nothing matches
    _ = press(&search, .down);
    try std.testing.expect(press(&search, .enter) == null);
    for (0..9) |_| _ = press(&search, .backspace);
    try std.testing.expectEqual(0, search.length);
}

test "digits type into the query" {
    var search: Search = .{};
    typeText(&search, "7");
    try std.testing.expectEqualStrings("7", search.query());
}

test "a long query is cut" {
    var search: Search = .{};
    for (0..60) |_| typeText(&search, "a");
    try std.testing.expectEqual(search.buffer.len, search.length);
}

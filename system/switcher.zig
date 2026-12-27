//! The app switcher: a strip of the open apps, each with its last frame, to bring one back or to
//! close one with Backspace.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;

const preview_width = 200;
const preview_height = 106;
const preview_top = 24;
const preview_left = (kit.width - preview_width) / 2;
/// Between the selected preview and each neighbour.
const gap = 8;
const info_top = 137;

const empty_hints: []const kit.widgets.Hint = &.{.{ .key = "Esc", .action = "Back" }};
const strip_hints: []const kit.widgets.Hint = &.{
    .{ .key = "Z/C", .action = "Move" },
    .{ .key = "Ent", .action = "Open" },
    .{ .key = "Bksp", .action = "Close" },
    .{ .key = "Esc", .action = "Back" },
};

/// An open app as the strip shows it.
pub const Entry = struct {
    id: u32,
    app: App,
    /// What opening it again takes: the same program with the same argument.
    program: kit.Program = .{ .path = "" },
    /// What it is doing: the file or setting it was opened with, or nothing.
    task: []const u8 = "",
    preview: ?*const [kit.preview_size]u8 = null,
    memory_kib: ?u32 = null,
    /// It keeps running out of the front, such as GPS while it records.
    running: bool = false,
};

/// What a key in the switcher asks for.
pub const Choice = union(enum) {
    /// Bring this program back.
    open: kit.Program,
    /// Close the switcher, and stay where the system is.
    close,
    /// End this open program, by its id. The strip stays, without it.
    end: u32,
};

fn colorAt(preview: *const [kit.preview_size]u8, x: usize, y: usize) kit.Color {
    const value = std.mem.readInt(u16, preview[(y * kit.width + x) * 2 ..][0..2], .little);
    const red: u8 = @intCast(value >> 11);
    const green: u8 = @intCast((value >> 5) & 0x3F);
    const blue: u8 = @intCast(value & 0x1F);
    return .{ .r = red << 3 | red >> 2, .g = green << 2 | green >> 4, .b = blue << 3 | blue >> 2 };
}

/// Halfway to the background, so that the neighbours stay behind the selection.
fn dim(color: kit.Color, background: kit.Color) kit.Color {
    return .{
        .r = @intCast((@as(u16, color.r) + background.r) / 2),
        .g = @intCast((@as(u16, color.g) + background.g) / 2),
        .b = @intCast((@as(u16, color.b) + background.b) / 2),
    };
}

/// Draws an app's last frame at 5/8 of its size, or its icon and name without one.
fn drawPreview(canvas: *kit.Canvas, theme: *const kit.Theme, entry: *const Entry, left: i32, is_selected: bool) void {
    const frame: kit.Rect = .{ .x = left - 2, .y = preview_top - 2, .w = preview_width + 4, .h = preview_height + 4 };
    if (frame.x >= kit.width or frame.x + frame.w <= 0) return;
    if (is_selected) canvas.stroke(frame, 2, theme.highlight) else canvas.stroke(.{ .x = frame.x + 1, .y = frame.y + 1, .w = frame.w - 2, .h = frame.h - 2 }, 1, theme.main);
    const preview = entry.preview orelse {
        canvas.fill(.{ .x = left, .y = preview_top, .w = preview_width, .h = preview_height }, theme.tile);
        const middle = left + preview_width / 2;
        if (entry.app.picture) |picture| {
            const tones: kit.picture.Tones = if (is_selected) .on(theme, .tile) else .over(theme.tile, theme.main, theme.text);
            picture.draw(canvas, middle - kit.picture.size / 2, preview_top + 28, tones);
        } else {
            const bitmap = entry.app.bitmap orelse entry.app.icon.bitmap();
            bitmap.draw(canvas, middle - 12, preview_top + 30, if (is_selected) theme.icon else theme.main);
        }
        var buffer: [apps.max_name]u8 = undefined;
        const title = entry.app.title(&buffer);
        const title_left = left + @divTrunc(preview_width - kit.mono.measure(title), 2);
        kit.mono.draw(canvas, title_left, preview_top + 66, title, if (is_selected) theme.name else theme.text);
        return;
    };
    for (0..preview_height) |y| for (0..preview_width) |x| {
        const at = left + @as(i32, @intCast(x));
        if (at < 0 or at >= kit.width) continue;
        const color = colorAt(preview, x * kit.width / preview_width, y * kit.height / preview_height);
        canvas.fill(.{ .x = at, .y = preview_top + @as(i32, @intCast(y)), .w = 1, .h = 1 }, if (is_selected) color else dim(color, theme.background));
    };
}

fn printMemory(buffer: *[16]u8, kib: u32) []const u8 {
    return (if (kib >= 1024)
        std.fmt.bufPrint(buffer, "{d} MB", .{(kib + 512) / 1024})
    else
        std.fmt.bufPrint(buffer, "{d} KB", .{kib})) catch unreachable;
}

pub const Switcher = struct {
    entries: [kit.max_open]Entry = undefined,
    count: usize = 0,
    selected: usize = 0,
    /// The program that was in front, which Esc brings back. Null when the switcher was opened
    /// from the system's own screens.
    origin: ?u32 = null,

    /// Opens on the program that was in front, or on the first one.
    pub fn init(entries: []const Entry, origin: ?u32) Switcher {
        var switcher: Switcher = .{ .count = entries.len, .origin = origin };
        @memcpy(switcher.entries[0..entries.len], entries);
        for (entries, 0..) |entry, index| if (entry.id == origin) {
            switcher.selected = index;
        };
        return switcher;
    }

    /// The strip after a program has ended. The selected one stays so. When it is the one that has ended, the next app
    /// takes its place, or the one before when it was last.
    pub fn update(self: *Switcher, entries: []const Entry) void {
        const id = if (self.count > 0) self.entries[self.selected].id else null;
        self.count = entries.len;
        @memcpy(self.entries[0..entries.len], entries);
        self.selected = for (entries, 0..) |entry, index| {
            if (entry.id == id) break index;
        } else @min(self.selected, entries.len -| 1);
    }

    /// Back to the program that was in front, if there was one.
    fn back(self: *const Switcher) Choice {
        for (self.entries[0..self.count]) |entry| if (entry.id == self.origin) return .{ .open = entry.program };
        return .close;
    }

    fn neighbour(self: *const Switcher, step: isize) usize {
        const count: isize = @intCast(self.count);
        return @intCast(@mod(@as(isize, @intCast(self.selected)) + step, count));
    }

    /// Moving repeats while a key is held. Opening, closing and leaving take a fresh press, so
    /// that a held Backspace closes one app.
    pub fn handleKey(self: *Switcher, event: kit.KeyEvent) ?Choice {
        if (!event.down or event.ctrl or event.alt) return null;
        if (event.repeat and !(event.is(.left) or event.is(.right) or event.key == .character)) return null;
        const step: isize = switch (event.key) {
            .named => |named| switch (named) {
                .left => -1,
                .right => 1,
                .enter => return if (self.count == 0) null else .{ .open = self.entries[self.selected].program },
                // The key has both: Del is printed on it in orange, for Fn.
                .backspace, .delete => return if (self.count == 0) null else .{ .end = self.entries[self.selected].id },
                .esc => return self.back(),
                else => return null,
            },
            .character => |character| switch (character) {
                'z' => -1,
                'c' => 1,
                else => return null,
            },
        };
        if (self.count > 0) self.selected = self.neighbour(step);
        return null;
    }

    pub fn render(self: *const Switcher, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        var title_buffer: [24]u8 = undefined;
        var title: []const u8 = "Switcher";
        if (self.count == 0) {
            kit.mono.draw(canvas, 12, 58, "No apps are open.", theme.text);
        } else {
            title = std.fmt.bufPrint(&title_buffer, "Switcher  {d}/{d}", .{ self.selected + 1, self.count }) catch unreachable;
            if (self.count > 1) {
                drawPreview(canvas, theme, &self.entries[self.neighbour(-1)], preview_left - gap - preview_width, false);
                drawPreview(canvas, theme, &self.entries[self.neighbour(1)], preview_left + preview_width + gap, false);
            }
            const entry = &self.entries[self.selected];
            drawPreview(canvas, theme, entry, preview_left, true);
            var name_buffer: [apps.max_name]u8 = undefined;
            kit.mono.draw(canvas, 6, info_top, entry.app.title(&name_buffer), theme.name);
            kit.mono.draw(canvas, @divTrunc(kit.width - kit.mono.measure(entry.task), 2), info_top, entry.task, theme.text);
            var right: i32 = kit.width - 6;
            if (entry.memory_kib) |kib| {
                var memory: [16]u8 = undefined;
                const shown = printMemory(&memory, kib);
                kit.mono.drawRightAligned(canvas, right, info_top, shown, theme.highlight);
                right -= kit.mono.measure(shown) + kit.mono.advance;
            }
            if (entry.running) kit.mono.drawRightAligned(canvas, right, info_top, "Running", theme.text);
        }
        kit.widgets.drawTitleBar(canvas, theme, title, context.status);
        kit.widgets.drawHintBarWith(canvas, theme, if (self.count == 0) empty_hints else strip_hints, null, .tight);
    }
};

fn press(switcher: *Switcher, character: u8) ?Choice {
    return switcher.handleKey(.{ .key = .{ .character = character }, .down = true });
}

fn pressNamed(switcher: *Switcher, named: kit.NamedKey) ?Choice {
    return switcher.handleKey(.{ .key = .{ .named = named }, .down = true });
}

const sample = [_]Entry{
    .{ .id = 3, .app = .{ .name = "settings" }, .program = .{ .path = "/bin/settings" } },
    .{ .id = 5, .app = .{ .name = "editor" }, .program = .{ .path = "/bin/editor", .argument = "/home/main.zig" }, .task = "main.zig" },
    .{ .id = 9, .app = .{ .name = "gps" }, .program = .{ .path = "/bin/gps" } },
};

fn expectOpens(expected: []const u8, choice: ?Choice) !void {
    try std.testing.expectEqualStrings(expected, choice.?.open.path);
}

test "the strip opens on the app that was in front, and wraps at both ends" {
    var switcher: Switcher = .init(&sample, 5);
    try std.testing.expectEqual(1, switcher.selected);
    _ = press(&switcher, 'z');
    _ = press(&switcher, 'z');
    try std.testing.expectEqual(2, switcher.selected);
    _ = press(&switcher, 'c');
    try std.testing.expectEqual(0, switcher.selected);
    try expectOpens("/bin/settings", pressNamed(&switcher, .enter));
}

test "the keys of the strip fit the bar" {
    var end: i32 = 4;
    for (strip_hints) |hint| end += kit.widgets.hintWidthWith(hint, .tight);
    // The gap after the last one may lie outside.
    try std.testing.expect(end - kit.widgets.BarSpacing.tight.hint <= kit.width);
}

test "esc returns to the app that was in front, or closes" {
    var switcher: Switcher = .init(&sample, 5);
    _ = press(&switcher, 'c');
    try expectOpens("/bin/editor", pressNamed(&switcher, .esc));
    var from_home: Switcher = .init(&sample, null);
    try std.testing.expectEqual(0, from_home.selected);
    try std.testing.expectEqual(Choice.close, pressNamed(&from_home, .esc).?);
}

test "an empty strip opens nothing" {
    var switcher: Switcher = .init(&.{}, null);
    _ = press(&switcher, 'c');
    try std.testing.expectEqual(null, pressNamed(&switcher, .enter));
    try std.testing.expectEqual(Choice.close, pressNamed(&switcher, .esc).?);
}

test "backspace closes the selected app, and the next one takes its place" {
    var switcher: Switcher = .init(&sample, 5);
    try std.testing.expectEqual(Choice{ .end = 5 }, pressNamed(&switcher, .backspace).?);
    // The kit ends it, and the system gives the strip without it.
    switcher.update(&.{ sample[0], sample[2] });
    try std.testing.expectEqualStrings("gps", switcher.entries[switcher.selected].app.name);
    try std.testing.expectEqual(Choice{ .end = 9 }, pressNamed(&switcher, .delete).?);
    switcher.update(sample[0..1]);
    try std.testing.expectEqualStrings("settings", switcher.entries[switcher.selected].app.name);
    // Editor was in front and is closed: Esc stays where the system is.
    try std.testing.expectEqual(Choice.close, pressNamed(&switcher, .esc).?);
    var empty: Switcher = .init(&.{}, null);
    try std.testing.expectEqual(null, pressNamed(&empty, .backspace));
}

test "an app that ends by itself leaves the strip, and the selection stays on its app" {
    var switcher: Switcher = .init(&sample, 9);
    switcher.update(sample[1..]);
    try expectOpens("/bin/gps", pressNamed(&switcher, .enter));
    // The selected one has ended itself: the one before takes its place.
    switcher.update(sample[1..2]);
    try expectOpens("/bin/editor", pressNamed(&switcher, .enter));
}

test "memory is shown in megabytes" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("18 MB", printMemory(&buffer, 18 * 1024 + 100));
    try std.testing.expectEqualStrings("900 KB", printMemory(&buffer, 900));
}

var test_canvas: kit.Canvas = .{};
var test_preview: [kit.preview_size]u8 = @splat(0x55);

test "an app with a picture shows it in the strip until it has a frame" {
    var picture: kit.picture.Picture = .{ .brightness = @splat(255), .opacity = @splat(255) };
    var entries = [_]Entry{ sample[0], sample[1] };
    entries[1].app = .{ .id = "official:stars", .name = "Star Chart", .picture = &picture };
    const theme = kit.BuiltInTheme.default.load();
    const top_left = ((preview_top + 28) * kit.width + kit.width / 2 - kit.picture.size / 2);
    const switcher: Switcher = .init(&entries, entries[1].id);
    test_canvas.setScale(1);
    switcher.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expectEqual(theme.name, test_canvas.pixels[top_left]);
    try std.testing.expectEqual(theme.tile, test_canvas.pixels[top_left - 1]);
}

test "every strip renders in both themes" {
    var entries = sample;
    entries[1].preview = &test_preview;
    entries[1].memory_kib = 18432;
    entries[2].running = true;
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        for (0..entries.len + 1) |count| {
            const switcher: Switcher = .init(entries[0..count], null);
            switcher.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        }
    }
}

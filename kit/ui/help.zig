//! Help: the keys of the screen in front, over it. Fn+H opens it in every app and screen that
//! draws with the Ui, and Esc or Fn+H closes it.
//!
//! It lists every hint of the screen, also those the hint bar has no room for, then the keys
//! that the app gives beside them, which it does while it builds the screen:
//!
//!     b.help(&.{ .{ .key = "Ctrl+S", .action = "Save" }, .{ .key = "Ctrl+Z", .action = "Undo" } });
//!
//! A screen with a help of its own, which handles the key .help itself, says so with
//! b.ownHelp(), and gets the key. A screen drawn without the Ui gets the key too, unless it calls
//! offer while it draws.
//!
//! The runtime (app.zig) gives every key and every frame to a Layer. While the help is open the
//! keys are its own; time and background work go on.

const std = @import("std");
const app = @import("../app.zig");
const canvases = @import("../canvas.zig");
const events = @import("../event.zig");
const mono = @import("../font.zig").mono;
const HeldKeys = @import("../held_keys.zig").HeldKeys;
const limits = @import("../limits.zig");
const themes = @import("../theme.zig");
const widgets = @import("../widgets.zig");
const bindings = @import("bindings.zig");
const components = @import("components.zig");
const keys = @import("keys.zig");
const ui_module = @import("ui.zig");

const Canvas = canvases.Canvas;
const Hint = widgets.Hint;
const Ui = ui_module.Ui;

/// The most keys a screen gives beside its hints.
pub const max_keys = 16;
/// Room for the text of all rows.
const max_text = 2048;
/// The rows in view. With the gap between the hints and the other keys they fill the screen.
const rows_in_view: usize = @intCast(@divTrunc(ui_module.body_height, components.compact_height));
const group_gap = 4;
/// Beside the name of a key in its badge, as Ui.keyBadge has it.
const badge_padding = 4;

/// The keys of the frame drawn last. The frame's own buffers are used again by the next one, so
/// the text is copied. Too large for the stack.
const Page = struct {
    text: [max_text]u8 = undefined,
    used: usize = 0,
    rows: [bindings.max_hints + max_keys]Hint = undefined,
    count: usize = 0,
    /// The hints come first, then the other keys.
    hint_count: usize = 0,
    /// The screen handles .help itself.
    own: bool = false,
    /// What the screen was drawn in, so that the help looks like it.
    theme: themes.Theme = undefined,
    status: widgets.DeviceStatus = .{},

    fn copy(self: *Page, text: []const u8) ?[]const u8 {
        if (self.used + text.len > max_text) return null;
        const kept = self.text[self.used..][0..text.len];
        @memcpy(kept, text);
        self.used += text.len;
        return kept;
    }

    fn add(self: *Page, hints: []const Hint) void {
        for (hints) |hint| {
            const key = self.copy(hint.key);
            const action = self.copy(hint.action);
            if (self.count == self.rows.len or key == null or action == null) return limits.reach(.help_keys, max_keys, hint.action);
            self.rows[self.count] = .{ .key = key.?, .action = action.? };
            self.count += 1;
        }
    }
};

var page: Page = .{};
/// Whether the app asked for the help with open.
var requested = false;

/// Takes the keys of a frame, from Ui.end: all its hints, the others, and whether the screen has
/// a help of its own.
pub fn note(context: app.Context, hints: []const Hint, others: []const Hint, own: bool) void {
    page.used = 0;
    page.count = 0;
    page.own = own;
    page.theme = context.theme.*;
    page.status = context.status;
    page.add(hints);
    page.hint_count = page.count;
    page.add(others);
}

/// Gives the help the keys of a screen that draws its bars itself, as Home does. Call it each time
/// the screen is drawn. With the Ui the hints are there already; see Ui.help.
pub fn offer(context: app.Context, hints: []const Hint, others: []const Hint) void {
    note(context, hints, others, false);
}

/// Opens the help of the screen, for an app with another way to it than Fn+H. Call it for a key,
/// in handleKey. A screen with a help of its own may call it too.
pub fn open() void {
    requested = true;
}

/// The help over an app: open or not, and how far it is scrolled.
pub const Layer = struct {
    is_open: bool = false,
    first: usize = 0,

    /// The first row when the last one is in view.
    fn lastFirst() usize {
        return page.count -| rows_in_view;
    }

    fn view(self: *const Layer, ui: *Ui) void {
        ui.title("Help");
        if (lastFirst() > 0) ui.hint("F/X", "Scroll");
        ui.hint("Esc", "Close");
        var badge_width: i32 = 0;
        for (page.rows[0..page.count]) |row| badge_width = @max(badge_width, mono.measure(row.key));
        badge_width += 2 * badge_padding;
        const first = @min(self.first, lastFirst());
        const end = @min(first + rows_in_view, page.count);
        const column = ui.column().grow();
        for (page.rows[first..end], first..) |row, index| {
            if (index == page.hint_count and index > first) _ = column.child(ui.box().height(group_gap));
            _ = column.child(ui.row().height(components.compact_height).alignment(.center).gap(.medium).children(.{
                ui.row().width(badge_width).child(ui.keyBadge(row.key)),
                ui.text(row.action).grow().ellipsis().color(.name),
            }));
        }
        if (lastFirst() > 0) _ = column.child(ui.scrollBar(first, rows_in_view, page.count).at(.top_right, .px(-3), .none).fillHeight());
        ui.add(column);
    }

    /// Paints the help of the screen drawn last.
    pub fn paint(self: *const Layer, canvas: *Canvas) void {
        canvas.clear(page.theme.background);
        var ui: Ui = .begin(canvas, .{ .theme = &page.theme, .status = page.status });
        ui.is_help = true;
        self.view(&ui);
        ui.end();
    }

    /// Draws the app's frame, with its view or its own render, and the help over it. A screen
    /// that has no keys to show, such as the lock screen, closes the help.
    pub fn draw(self: *Layer, subject: anytype, canvas: *Canvas, context: app.Context) void {
        page.count = 0;
        page.own = false;
        if (@hasDecl(std.meta.Child(@TypeOf(subject)), "view")) ui_module.draw(subject, canvas, context) else subject.render(canvas, context);
        if (page.count == 0) self.is_open = false;
        if (self.is_open) self.paint(canvas);
    }

    /// Opens over the app, which gets the releases of the keys it saw go down: what comes later
    /// is not its own. If one of them asks for something, such as to quit, that comes first.
    fn openOver(self: *Layer, subject: anytype, held: *HeldKeys) app.Action {
        const releases = held.handOver();
        var asked: app.Action = .none;
        for (releases.all()) |release| {
            // Its press went to the help.
            if (release.is(.help)) continue;
            const action = subject.handleKey(release);
            if (asked == .none) asked = action;
        }
        if (asked == .none) self.* = .{ .is_open = true };
        return asked;
    }

    /// Closes it. What is down went down on the help, so nothing behind it gets the rest of that key.
    pub fn close(self: *Layer, held: *HeldKeys) void {
        if (!self.is_open) return;
        self.is_open = false;
        _ = held.handOver();
    }

    fn ownKey(self: *Layer, held: *HeldKeys, event: events.KeyEvent) void {
        if (!event.down) return;
        if (event.is(.esc) or event.is(.help)) {
            if (event.repeat) return;
            return self.close(held);
        }
        switch (keys.nav(event) orelse return) {
            .up => self.first = @min(self.first, lastFirst()) -| 1,
            .down => self.first = @min(self.first + 1, lastFirst()),
            else => {},
        }
    }

    /// Gives a key that passed the filter of `held` to the help or to the app, and returns what
    /// the app asks for. The canvas and the context are those of the frames.
    pub fn handleKey(self: *Layer, subject: anytype, held: *HeldKeys, event: events.KeyEvent, canvas: *Canvas, context: app.Context) app.Action {
        if (self.is_open) {
            self.ownKey(held, event);
            return .none;
        }
        if (event.phase() == .press and event.is(.help) and !event.ctrl and !event.alt) {
            // Keys or time since the last frame may have led to another screen.
            self.draw(subject, canvas, context);
            if (page.count > 0 and !page.own) return self.openOver(subject, held);
        }
        requested = false;
        const action = subject.handleKey(event);
        if (!requested or action != .none) return action;
        return self.openOver(subject, held);
    }
};

// Too large for the stack.
var test_canvas: Canvas = .{};

/// A screen for the tests: more hints than the bar holds, other keys, and maybe a question.
const Sample = struct {
    others: []const Hint = &.{},
    asks: bool = false,
    word: ?*const @import("../text_field.zig").TextField = null,

    pub fn view(self: *const Sample, b: ui_module.screens.Builder) ui_module.screens.Screen {
        // Printed for this frame: the help keeps its own copy.
        b.help(&.{.{ .key = b.format("ctrl+{c}", .{'s'}), .action = "save" }});
        b.help(self.others);
        return .{
            .title = "sample",
            .body = b.text("Text"),
            .hints = .of(&.{
                .{ .key = "Ent", .action = "A Rather Long Action" },
                .{ .key = "Z/C", .action = "Another Long One" },
                .{ .key = "Esc", .action = "Back" },
            }),
            .focus = self.word,
            .modal = if (self.asks) .{ .content = b.text("Sure?"), .hints = .of(&.{.{ .key = "Ent", .action = "Yes" }}) } else null,
        };
    }

    pub fn handleKey(_: *const Sample, _: events.KeyEvent) app.Action {
        return .none;
    }
};

fn expectRows(expected: []const []const u8) !void {
    try std.testing.expectEqual(expected.len, page.count);
    for (expected, page.rows[0..page.count]) |action, row| try std.testing.expectEqualStrings(action, row.action);
}

fn typed(character: u8) events.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true };
}

fn named(key: events.NamedKey) events.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

test "the help lists every hint, also those without room in the bar, then the other keys" {
    const theme = themes.BuiltIn.default.load();
    const context: app.Context = .{ .theme = &theme, .status = .{} };
    var layer: Layer = .{};
    var held: HeldKeys = .{};
    const sample: Sample = .{};
    layer.draw(&sample, &test_canvas, context);
    try expectRows(&.{ "A Rather Long Action", "Another Long One", "Back", "save" });
    try std.testing.expectEqualStrings("ctrl+s", page.rows[3].key);
    try std.testing.expectEqual(3, page.hint_count);
    _ = layer.handleKey(&sample, &held, held.filter(named(.help)).?, &test_canvas, context);
    try std.testing.expect(layer.is_open);
    layer.draw(&sample, &test_canvas, context);
    // The second row's badge is as far left as the others, and nothing is left of the screen.
    const row = components.compact_height;
    for (0..4) |index| {
        const gap: i32 = if (index == 3) group_gap else 0;
        const y = widgets.content.y + ui_module.screen_padding.top + @as(i32, @intCast(index)) * row + gap + 4;
        try std.testing.expectEqual(theme.main, test_canvas.pixels[@intCast(y * canvases.width + ui_module.screen_padding.left)]);
    }
    // The page is the app's still, not the help's own.
    try std.testing.expectEqual(4, page.count);

    // A question's keys stand alone, and so do those of a word being spelled.
    const asking: Sample = .{ .asks = true };
    layer.draw(&asking, &test_canvas, context);
    try expectRows(&.{"Yes"});
    var field: @import("../text_field.zig").TextField = .init(8);
    _ = field.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = field.handleKey(typed('n'));
    const spelling: Sample = .{ .word = &field };
    layer.draw(&spelling, &test_canvas, context);
    try std.testing.expectEqual(field.hints().?.len + 1, page.count);
}

test "a help longer than the screen scrolls by the row and stops at both ends" {
    const theme = themes.BuiltIn.orange.load();
    const context: app.Context = .{ .theme = &theme, .status = .{} };
    _ = limits.take();
    const many: [max_keys]Hint = @splat(.{ .key = "K", .action = "Act" });
    const sample: Sample = .{ .others = &many };
    var layer: Layer = .{ .is_open = true };
    var held: HeldKeys = .{};
    layer.draw(&sample, &test_canvas, context);
    // The one key more than fits is left out, and the limit says so.
    try std.testing.expectEqual(3 + max_keys, page.count);
    try std.testing.expect(limits.take().contains(.help_keys));
    const last = page.count - rows_in_view;
    _ = layer.handleKey(&sample, &held, typed('f'), &test_canvas, context);
    try std.testing.expectEqual(0, layer.first);
    for (0..40) |_| {
        _ = layer.handleKey(&sample, &held, typed('x'), &test_canvas, context);
        layer.draw(&sample, &test_canvas, context);
    }
    try std.testing.expectEqual(last, layer.first);
    _ = layer.handleKey(&sample, &held, named(.up), &test_canvas, context);
    try std.testing.expectEqual(last - 1, layer.first);
    // A shorter screen behind it, and the next key goes on from what shows.
    const short: Sample = .{ .others = many[0..6] };
    layer.draw(&short, &test_canvas, context);
    _ = layer.handleKey(&short, &held, named(.up), &test_canvas, context);
    try std.testing.expectEqual(page.count - rows_in_view - 1, layer.first);
}

test "a screen with nothing to show closes the help and keeps the key" {
    const Bare = struct {
        got: usize = 0,

        pub fn view(_: *const @This(), ui: *Ui) void {
            ui.add(ui.text("Text"));
        }

        pub fn handleKey(self: *@This(), _: events.KeyEvent) app.Action {
            self.got += 1;
            return .none;
        }
    };
    const theme = themes.BuiltIn.default.load();
    const context: app.Context = .{ .theme = &theme, .status = .{} };
    var bare: Bare = .{};
    var held: HeldKeys = .{};
    var layer: Layer = .{ .is_open = true };
    layer.draw(&bare, &test_canvas, context);
    try std.testing.expect(!layer.is_open);
    _ = layer.handleKey(&bare, &held, held.filter(named(.help)).?, &test_canvas, context);
    try std.testing.expect(!layer.is_open and bare.got == 1);
}

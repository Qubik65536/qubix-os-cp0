//! Command: find an action by typing part of its name, and run the one selected.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");
const paging = @import("../ui.zig");

const commands = [_][]const u8{ "Open Editor", "Open Files", "Open Terminal" };

/// The commands whose name contains the query, whatever the case of its letters.
fn matching(query: []const u8, found: *[commands.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for (commands) |command| {
        if (std.ascii.findIgnoreCase(command, query) == null) continue;
        found[count] = command;
        count += 1;
    }
    return found[0..count];
}

const Command = struct {
    control: control.Control(enum { normal, disabled }) = .{},
    /// Letters type here, so only the arrows move through the matches.
    query: kit.TextField = .init(24),
    focus: kit.TabsState = .{ .vertical = true },
    /// The result line, such as "Ran Open Terminal".
    printed: [24]u8 = undefined,

    /// The field gets every key first, releases too, as Pinyin needs. A changed query starts
    /// again at the first match.
    pub fn handleKey(self: *Command, event: kit.KeyEvent) Reply {
        if (!self.control.disabled()) switch (self.query.handleKey(event)) {
            .changed => {
                self.focus.selected = 0;
                self.control.result = "";
                return .stay;
            },
            .used => return .stay,
            .ignored => {},
        };
        if (self.control.handleKey(event)) |reply| return reply;
        const to = paging.arrow(event);
        if (!event.is(.enter) and to == null) return .stay;
        if (self.control.refused()) return .stay;
        var buffer: [commands.len][]const u8 = undefined;
        const found = matching(self.query.text(), &buffer);
        if (found.len == 0) {
            self.control.result = "Nothing to run";
            return .stay;
        }
        if (to) |direction| switch (direction) {
            .up => self.focus.selected -|= 1,
            .down => self.focus.selected = @min(self.focus.selected + 1, found.len - 1),
            .left, .right => {},
        };
        self.control.result = if (event.is(.enter)) std.fmt.bufPrint(&self.printed, "Ran {s}", .{found[self.focus.selected]}) catch unreachable else "";
        return .stay;
    }

    pub fn view(self: *const Command, ui: *kit.Ui) void {
        var buffer: [commands.len][]const u8 = undefined;
        const found = matching(self.query.text(), &buffer);
        self.control.view(ui, if (found.len == 0) &.{} else &.{
            .{ .key = "fn+f/x", .action = "move" },
            .{ .key = "ent", .action = "run" },
        }, ui.column().fillWidth().gap(.px(kit.ui.screen_gap)).disabled(self.control.disabled()).children(.{
            ui.input(&self.query, ">"),
            if (found.len == 0)
                ui.emptyState("No command matches.", .{ .detail = "Backspace widens the search." })
            else
                ui.menu(&self.focus, found),
        }));
    }
};

/// A press and its release, as the keyboard sends them.
fn tap(command: *Command, event: kit.KeyEvent) void {
    _ = command.handleKey(event);
    var release = event;
    release.down = false;
    _ = command.handleKey(release);
}

fn typeText(command: *Command, text: []const u8) void {
    for (text) |letter| tap(command, .{ .key = .{ .character = letter }, .down = true });
}

test "typing filters, Backspace brings the matches back, and Enter runs only the selected one" {
    var command: Command = .{};
    typeText(&command, "fx");
    try std.testing.expectEqualStrings("fx", command.query.text());
    tap(&command, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("Nothing to run", command.control.result);
    tap(&command, .{ .key = .{ .named = .backspace }, .down = true });
    tap(&command, .{ .key = .{ .named = .backspace }, .down = true });
    typeText(&command, "open");
    tap(&command, .{ .key = .{ .named = .down }, .down = true });
    tap(&command, .{ .key = .{ .named = .down }, .down = true });
    tap(&command, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("Ran Open Terminal", command.control.result);
    // A new letter starts again at the first match.
    typeText(&command, " f");
    tap(&command, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("Ran Open Files", command.control.result);
}

pub const demo = Demo.of(Command, .{
    .info = .{
        .name = "Command",
        .category = .navigation,
        .kind = .recipe,
        .api = &.{ "TextField", "ui.input", "ui.menu", "ui.emptyState" },
        .terms = &.{ "command palette", "quick action", "run" },
        .use = "Reach any action by its name.",
        .keys = "Type to filter. Fn+F/X moves, Enter runs.",
        .result = "Type xyz for none; Backspace brings matches back.",
    },
    .file = "command",
});

//! Command: find an action by typing part of its name.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const commands = [_][]const u8{ "Open Editor", "Open Files", "Open Terminal" };

fn search(text: []const u8) kit.TextField {
    var field: kit.TextField = .init(24);
    field.setText(text);
    return field;
}

const Command = struct {
    control: control.Control(enum { normal, no_matches, disabled }) = .{},
    /// What was typed, in each state. The demo shows a search; the letters stay free.
    query: kit.TextField = search("open"),
    nothing: kit.TextField = search("xyz"),
    focus: kit.TabsState = .{},
    /// The result line, such as "Ran Open Terminal".
    printed: [24]u8 = undefined,

    pub fn handleKey(self: *Command, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.acts(event) or self.control.refused()) return .stay;
        if (self.control.state() == .no_matches) {
            self.control.result = "Nothing to run";
            return .stay;
        }
        _ = self.focus.handleKey(event, commands.len);
        self.control.result = if (event.is(.enter)) std.fmt.bufPrint(&self.printed, "Ran {s}", .{commands[self.focus.selected]}) catch unreachable else "";
        return .stay;
    }

    pub fn view(self: *const Command, ui: *kit.Ui) void {
        const empty = self.control.state() == .no_matches;
        self.control.view(ui, &.{
            .{ .key = "z/c", .action = "move" },
            .{ .key = "ent", .action = "run" },
        }, ui.column().fillWidth().gap(.px(kit.ui.screen_gap)).disabled(self.control.disabled()).children(.{
            ui.input(if (empty) &self.nothing else &self.query, ">"),
            if (empty)
                ui.emptyState("No command matches xyz.", .{ .detail = "Backspace widens the search." })
            else
                ui.menu(&self.focus, &commands),
        }));
    }
};

pub const demo = Demo.of(Command, .{
    .info = .{
        .name = "Command",
        .category = .navigation,
        .kind = .recipe,
        .api = &.{ "TextField", "ui.input", "ui.menu", "ui.emptyState" },
        .terms = &.{ "command palette", "quick action", "run" },
        .use = "Reach any action by name, without menus.",
        .keys = "Z/C moves, Enter runs.",
        .result = "With no match, a hint says how to widen the search.",
    },
    .file = "command",
});

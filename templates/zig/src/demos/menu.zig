//! Menu: the actions for one item. F/X moves, Enter picks.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const long = [_][]const u8{ "Open File", "Edit Label", "Move File" };
const short = [_][]const u8{ "View", "Edit", "Move" };

const Menu = struct {
    control: control.Control(enum { normal, compact, disabled }) = .{},
    focus: kit.TabsState = .{ .vertical = true },
    /// The result line, such as "Picked Edit Label".
    printed: [24]u8 = undefined,

    fn actions(self: *const Menu) []const []const u8 {
        return if (self.control.state() == .compact) &short else &long;
    }

    pub fn handleKey(self: *Menu, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.actsOnRows(event) or self.control.refused()) return .stay;
        _ = self.focus.handleKey(event, long.len);
        self.control.result = if (event.is(.enter)) std.fmt.bufPrint(&self.printed, "Picked {s}", .{self.actions()[self.focus.selected]}) catch unreachable else "";
        return .stay;
    }

    pub fn view(self: *const Menu, ui: *kit.Ui) void {
        self.control.view(ui, &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Pick" },
        }, ui.row().fillWidth().gap(.large).alignment(.start).children(.{
            // The item the actions apply to, level with the first of them.
            ui.row().height(kit.ui.compact_height).alignment(.center).child(ui.text("notes.txt").color(.name)),
            ui.menu(&self.focus, self.actions()).grow().disabled(self.control.disabled()),
        }));
    }
};

pub const demo = Demo.of(Menu, .{
    .info = .{
        .name = "Menu",
        .category = .navigation,
        .kind = .component,
        .api = &.{ "ui.menu", "TabsState" },
        .terms = &.{ "actions", "context menu", "app menu" },
        .use = "Show the actions for one item, such as a file.",
        .keys = "F/X moves, Enter picks.",
        .result = "The action applies to the item named beside the menu.",
    },
    .file = "menu",
});

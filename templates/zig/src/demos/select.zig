//! Select: a closed field that opens a list. Esc cancels a change not yet saved.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const long = [_][]const u8{ "Default", "Orange" };
const short = [_][]const u8{ "Def", "Org" };

const Select = struct {
    control: control.Control(enum { normal, short_names, disabled }) = .{},
    saved: usize = 0,
    open: bool = false,
    /// The choice in the open list, not yet saved.
    choice: kit.TabsState = .{ .vertical = true },

    fn names(self: *const Select) []const []const u8 {
        return if (self.control.state() == .short_names) &short else &long;
    }

    /// While open, F/X move, Enter saves and Esc cancels; Esc doesn't leave.
    fn handleOpen(self: *Select, event: kit.KeyEvent) void {
        if (event.is(.esc)) {
            self.open = false;
            self.control.result = "Cancelled";
        } else if (event.is(.enter)) {
            self.saved = self.choice.selected;
            self.open = false;
            self.control.result = "Saved";
        } else _ = self.choice.handleKey(event, long.len);
    }

    pub fn handleKey(self: *Select, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (self.open) {
            self.handleOpen(event);
            return .stay;
        }
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.choice.selected = self.saved;
        self.open = true;
        self.control.result = "";
        return .stay;
    }

    pub fn view(self: *const Select, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        const hints: []const kit.widgets.Hint = if (self.open) &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "save" },
            .{ .key = "esc", .action = "cancel" },
        } else &.{.{ .key = "ent", .action = "open" }};
        self.control.view(ui, hints, ui.row().gap(.large).alignment(.center).disabled(disabled).children(.{
            ui.text("Theme").color(.name),
            ui.select(self.names(), self.saved, .{ .open = if (self.open) &self.choice else null, .disabled = disabled }),
        }));
    }
};

test "F/X move an open choice, and Esc closes it with the saved one kept" {
    var select: Select = .{};
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    _ = select.handleKey(enter);
    _ = select.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(1, select.choice.selected);
    try std.testing.expectEqual(Reply.stay, select.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    try std.testing.expect(!select.open);
    try std.testing.expectEqual(0, select.saved);
    _ = select.handleKey(enter);
    _ = select.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    _ = select.handleKey(enter);
    try std.testing.expectEqual(1, select.saved);
}

pub const demo = Demo.of(Select, .{
    .info = .{
        .name = "Select",
        .category = .fields,
        .kind = .component,
        .api = &.{ "ui.select", "TabsState" },
        .terms = &.{ "dropdown", "combo box", "picker", "list box" },
        .use = "One of many choices, such as a theme.",
        .keys = "Enter opens, F/X moves, Enter saves. Esc cancels while open.",
        .result = "Cancelling keeps the saved choice. Esc leaves only when closed.",
    },
    .file = "select",
});

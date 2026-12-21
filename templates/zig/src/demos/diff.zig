//! Diff: what changed, with old and new values together.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// Each change: the setting, its old value and its new one.
const changes = [_][3][]const u8{
    .{ "timeout", "2 min", "5 min" },
    .{ "theme", "default", "orange" },
    .{ "sounds", "on", "off" },
};

const Diff = struct {
    control: control.Control(enum { normal, @"inline", disabled }) = .{},
    selected: usize = 0,

    pub fn handleKey(self: *Diff, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.selected = control.cycle(self.selected, changes.len, event);
        return .stay;
    }

    pub fn view(self: *const Diff, ui: *kit.Ui) void {
        // Inline puts both values in one column, the old one first.
        const together = self.control.state() == .@"inline";
        var joined: [changes.len][2][]const u8 = undefined;
        var rows: [changes.len][]const []const u8 = undefined;
        for (&changes, &joined, &rows) |*change, *pair, *row| {
            pair.* = .{ change[0], ui.print("{s} -> {s}", .{ change[1], change[2] }) };
            row.* = if (together) pair else change;
        }
        const columns: []const kit.ui.TableColumn = if (together)
            &.{ .{}, .{ .color = .name } }
        else
            // The wallpaper role, as the other languages' muted role is until the shared bindings.
            &.{ .{}, .{ .color = .wallpaper }, .{ .color = .highlight } };
        self.control.view(ui, &.{.{ .key = "z/c", .action = "line" }}, ui.table(columns, &rows, .{
            .selected = if (self.control.disabled()) null else self.selected,
            .disabled = self.control.disabled(),
        }).fillWidth());
    }
};

pub const demo = Demo.of(Diff, .{
    .info = .{
        .name = "Diff",
        .category = .data,
        .terms = &.{ "changes", "compare", "before after", "review" },
        .use = "Review changes before applying them, such as settings.",
        .keys = "Z/C selects a change. F/X: Normal, Inline and Disabled.",
        .result = "Old and new values stay on the same line in both layouts.",
    },
    .file = "diff",
});

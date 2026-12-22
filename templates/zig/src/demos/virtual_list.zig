//! Virtual list: a thousand rows, of which only those in view are made, with listWindow.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const total = 1000;
/// The rows in view, as compact rows under the states and above the result.
const rows = 4;

const VirtualList = struct {
    control: control.Control(enum { normal, jump_100, disabled }) = .{},
    list: kit.ListState = .{ .rows = rows },

    /// F/X move a row and Z/C a page, or 100 rows in Jump 100; Enter jumps to the other end.
    pub fn handleKey(self: *VirtualList, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const page: isize = if (self.control.state() == .jump_100) 100 else rows;
        const steps: isize = control.rowStep(event) + control.step(event) * page;
        if ((steps == 0 and !event.is(.enter)) or self.control.refused()) return .stay;
        if (event.is(.enter)) {
            self.list.selected = if (self.list.selected == total - 1) 0 else total - 1;
        } else _ = self.list.moveBy(steps, total);
        self.list.clamp(total);
        return .stay;
    }

    pub fn view(self: *const VirtualList, ui: *kit.Ui) void {
        // Only the rows in view are made; the others never exist.
        const first = self.list.first(total);
        var labels: [rows][]const u8 = undefined;
        for (&labels, first..) |*label, index| label.* = ui.print("Event {d:0>4}", .{index + 1});
        self.control.view(ui, &.{
            .{ .key = "F/X", .action = "Row" },
            .{ .key = "Z/C", .action = "Page" },
            .{ .key = "Ent", .action = "End" },
        }, ui.column().fillWidth().children(.{
            ui.listWindow(&self.list, &labels, total, .{ .compact = true, .scroll_bar = true, .disabled = self.control.disabled() }),
            ui.textf("Rows {d} to {d} of {d}", .{ first + 1, first + rows, total }).font(.small),
        }));
    }
};

test "Enter jumps to row 1000, a page back shows the four before it, and only four are made" {
    var list: VirtualList = .{};
    _ = list.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqual(total - 1, list.list.selected);
    try std.testing.expectEqual(total - rows, list.list.first(total));
    _ = list.handleKey(.{ .key = .{ .character = 'z' }, .down = true });
    try std.testing.expectEqual(total - 1 - rows, list.list.selected);
    try std.testing.expectEqual(total - 1 - rows - (rows - 1), list.list.first(total));
    _ = list.handleKey(.{ .key = .{ .character = 'f' }, .down = true });
    try std.testing.expectEqual(total - 2 - rows, list.list.selected);
}

pub const demo = Demo.of(VirtualList, .{
    .info = .{
        .name = "Virtual List",
        .category = .data,
        .kind = .component,
        .api = &.{ "ui.listWindow", "ListState", "ListState.moveBy" },
        .terms = &.{ "long list", "lazy", "thousand rows", "performance" },
        .use = "Make a long list only where it shows.",
        .keys = "F/X move a row, Z/C a page. Enter jumps to the end.",
        .result = "Four rows are made at any place. The bar shows where.",
    },
    .file = "virtual_list",
});

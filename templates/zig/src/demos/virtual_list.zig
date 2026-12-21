//! Virtual list: a thousand rows, of which only the visible ones are drawn.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const total = 1000;

const VirtualList = struct {
    control: control.Control(enum { normal, jump_100, disabled }) = .{},
    list: kit.ListState = .{ .rows = 4 },

    pub fn handleKey(self: *VirtualList, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        const amount: i32 = if (self.control.state() == .jump_100) 100 else 1;
        self.list.selected = @intCast(control.adjust(@intCast(self.list.selected), amount, 0, total - 1, event));
        return .stay;
    }

    pub fn view(self: *const VirtualList, ui: *kit.Ui) void {
        // Only the rows in view are made; the others never exist.
        const first = self.list.first(total);
        const rows = ui.column();
        for (first..first + self.list.rows) |index| {
            const label = ui.print("event {d:0>4}", .{index + 1});
            _ = rows.child(ui.listRow(.{ .label = label }, index == self.list.selected and !self.control.disabled()).height(kit.ui.compact_height));
        }
        self.control.view(ui, &.{.{ .key = "z/c", .action = "row" }}, ui.column().fillWidth().disabled(self.control.disabled()).children(.{
            rows,
            ui.textf("drew {d} of {d} rows", .{ self.list.rows, total }).font(.small),
        }));
    }
};

pub const demo = Demo.of(VirtualList, .{
    .info = .{
        .name = "Virtual list",
        .category = .data,
        .kind = .recipe,
        .api = &.{ "ListState", "ui.listRow" },
        .terms = &.{ "long list", "lazy", "thousand rows", "performance" },
        .use = "A very long list, such as a log, drawn only where it shows.",
        .keys = "Z/C moves a row.",
        .result = "Four rows are drawn at any position, from the first to 1000.",
    },
    .file = "virtual_list",
});

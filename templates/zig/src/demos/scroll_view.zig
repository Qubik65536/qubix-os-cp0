//! Scroll view: text longer than the screen, with a bar that shows where you are.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const lines = [_][]const u8{
    "Qubix keeps every key in reach.", "Home shows six tiles a page.",     "F X Z C move the selection.",    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",    "Hold Esc to go Home.",             "Fn+H shows help anywhere.",      "Themes give colours to roles.",
    "Apps draw into a framebuffer.",   "Events arrive on standard input.", "The kit does the rest for you.", "That is all for now.",
};
const visible = 5;
/// The first line of the last complete view, where scrolling stops.
const last = lines.len - visible;

const ScrollView = struct {
    control: control.Control(enum { normal, disabled }) = .{},
    first: usize = 0,

    /// F/X scroll a line and Z/C a page, as in a list.
    pub fn handleKey(self: *ScrollView, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const amount = control.rowStep(event) + control.step(event) * visible;
        if (amount == 0 or self.control.refused()) return .stay;
        self.first = @intCast(std.math.clamp(@as(i32, @intCast(self.first)) + amount, 0, last));
        self.control.result = if (self.first == last) "The End" else "";
        return .stay;
    }

    pub fn view(self: *const ScrollView, ui: *kit.Ui) void {
        const text = ui.column().grow().gap(.tiny);
        for (lines[self.first..][0..visible]) |line| _ = text.child(ui.text(line).color(.name));
        self.control.view(ui, &.{
            .{ .key = "F/X", .action = "Line" },
            .{ .key = "Z/C", .action = "Page" },
        }, ui.row().fillWidth().gap(.medium).disabled(self.control.disabled()).children(.{
            text,
            ui.scrollBar(self.first, visible, lines.len).background(.tile),
        }));
    }
};

pub const demo = Demo.of(ScrollView, .{
    .info = .{
        .name = "Scroll View",
        .category = .navigation,
        .kind = .recipe,
        .api = &.{"ui.scrollBar"},
        .terms = &.{ "scroll", "long text", "pager" },
        .use = "Read text longer than the screen, such as help.",
        .keys = "F/X scroll a line, Z/C a page.",
        .result = "It stops at the last full view. The bar shows the position.",
    },
    .file = "scroll_view",
});

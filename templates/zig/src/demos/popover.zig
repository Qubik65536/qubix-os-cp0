//! Popover: a short explanation next to what has the focus.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const rows = [_][]const u8{ "Screen timeout", "Key sounds", "Theme" };
/// Short enough for the popover: 16 characters of the small font.
const help = [_][]const u8{ "Dims the screen", "Click per key", "Screen colours" };

const Popover = struct {
    control: control.Control(enum { normal, extended, disabled }) = .{},
    focus: usize = 0,
    open: bool = false,

    pub fn handleKey(self: *Popover, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) {
            // Close the hint before leaving the page.
            if (!self.open) return .leave;
            self.open = false;
            return .stay;
        }
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.actsOnRows(event) or self.control.refused()) return .stay;
        self.focus = control.cycleRows(self.focus, rows.len, event);
        if (event.is(.enter)) self.open = !self.open;
        return .stay;
    }

    pub fn view(self: *const Popover, ui: *kit.Ui) void {
        const list = ui.column().grow().disabled(self.control.disabled());
        var focused = list;
        for (rows, 0..) |row, index| {
            const shown = ui.listRow(.{ .label = row }, index == self.focus);
            if (index == self.focus) focused = shown;
            _ = list.child(shown);
        }
        // The rows take half the width, so the popover has room beside them.
        self.control.view(ui, &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "explain" },
        }, ui.row().fillWidth().children(.{ list, ui.spacer() }));
        if (self.open) ui.popover(focused, ui.column().font(.small).children(.{
            ui.text(help[self.focus]),
            if (self.control.state() == .extended) ui.text("Fn+H for more").color(.text) else null,
        }));
    }
};

pub const demo = Demo.of(Popover, .{
    .info = .{
        .name = "Popover",
        .category = .views,
        .kind = .component,
        .api = &.{ "ui.popover", "ui.listRow" },
        .terms = &.{ "tooltip", "hint", "explain", "help" },
        .use = "A short explanation of one setting, next to it.",
        .keys = "F/X moves, Enter shows or hides the hint.",
        .result = "Esc closes the hint, then leaves.",
    },
    .file = "popover",
});

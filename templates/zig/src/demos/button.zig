//! Button: an action on Enter that takes a while, and a toggle that stays pressed.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// How long a save takes, in milliseconds, and how often the spinner moves meanwhile.
const save_ms = 1500;
const tick_ms = 100;

const Button = struct {
    control: control.Control(enum { normal, toggle, disabled }) = .{},
    /// Saves started since the demo opened: a second Enter during a save starts none.
    started: u32 = 0,
    /// Milliseconds into the save that runs, or null when none does.
    saving: ?u32 = null,
    pinned: bool = false,
    /// The result line, such as "Saved: 2 Started".
    printed: [32]u8 = undefined,

    pub fn handleKey(self: *Button, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        if (self.control.state() == .toggle) {
            self.pinned = !self.pinned;
            self.control.result = if (self.pinned) "Pinned" else "Unpinned";
        } else if (self.saving != null) {
            self.control.result = "Busy: Enter Ignored";
        } else {
            self.saving = 0;
            self.started += 1;
            self.control.result = std.fmt.bufPrint(&self.printed, "Save {d} Started", .{self.started}) catch unreachable;
        }
        return .stay;
    }

    /// Only a save that runs asks for time.
    pub fn tickInterval(self: *const Button) ?u32 {
        return if (self.saving != null) tick_ms else null;
    }

    pub fn tick(self: *Button, elapsed_ms: u32) void {
        const so_far = (self.saving orelse return) +| elapsed_ms;
        if (so_far < save_ms) {
            self.saving = so_far;
            return;
        }
        self.saving = null;
        self.control.result = std.fmt.bufPrint(&self.printed, "Saved: {d} Started", .{self.started}) catch unreachable;
    }

    pub fn view(self: *const Button, ui: *kit.Ui) void {
        if (self.control.state() == .toggle) {
            // Pressed shows in the label and the line under it, apart from the button's emphasis.
            return self.control.view(ui, &.{.{ .key = "Ent", .action = if (self.pinned) "Unpin" else "Pin" }}, ui.column().gap(.medium).alignment(.center).children(.{
                ui.button(if (self.pinned) "Pinned" else "Pin Track", .{}),
                ui.text(if (self.pinned) "Pressed" else "Not Pressed").color(.name),
            }));
        }
        const saving = self.saving != null;
        const angle: f32 = @as(f32, @floatFromInt(self.saving orelse 0)) / 1000.0 * 6.0;
        self.control.view(ui, if (saving) &.{} else &.{.{ .key = "Ent", .action = "Save" }}, ui.row().gap(.medium).alignment(.center).children(.{
            ui.button(if (saving) "Saving..." else "Save Draft", .{ .primary = true, .disabled = saving or self.control.disabled() }),
            if (saving) ui.spinner(angle, true) else null,
        }));
    }
};

test "a save takes its time, a second Enter starts none, and the count says so" {
    var button: Button = .{};
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    _ = button.handleKey(enter);
    try std.testing.expectEqual(tick_ms, button.tickInterval().?);
    _ = button.handleKey(enter);
    try std.testing.expectEqualStrings("Busy: Enter Ignored", button.control.result);
    try std.testing.expectEqual(1, button.started);
    for (0..save_ms / tick_ms) |_| button.tick(tick_ms);
    try std.testing.expectEqual(null, button.tickInterval());
    try std.testing.expectEqualStrings("Saved: 1 Started", button.control.result);
    _ = button.handleKey(enter);
    try std.testing.expectEqual(2, button.started);
}

pub const demo = Demo.of(Button, .{
    .info = .{
        .name = "Button",
        .category = .actions,
        .kind = .component,
        .api = &.{ "ui.button", "ui.spinner", "tickInterval" },
        .terms = &.{ "Toggle", "pressed", "busy", "action" },
        .use = "Start an action like Save, or toggle.",
        .keys = "Enter saves; press it again while it saves.",
        .result = "One save runs at a time, and the count says how many started.",
    },
    .file = "button",
});

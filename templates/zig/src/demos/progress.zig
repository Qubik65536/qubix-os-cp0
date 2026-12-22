//! Progress: how much of a known amount of work is done.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Progress = struct {
    control: control.Control(enum { normal, paused, disabled }) = .{},
    done: u8 = 60,

    pub fn handleKey(self: *Progress, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const step = control.step(event);
        if (step == 0 or self.control.refused()) return .stay;
        if (self.control.state() == .paused) {
            self.control.result = "It's paused: the value stays.";
            return .stay;
        }
        self.done = @intCast(std.math.clamp(self.done + step * 10, 0, 100));
        self.control.result = if (self.done == 100) "Copied" else "";
        return .stay;
    }

    pub fn view(self: *const Progress, ui: *kit.Ui) void {
        const paused = self.control.state() == .paused;
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "-/+" }}, ui.column().fillWidth().gap(.medium).children(.{
            ui.text("Copying holiday.mp4").color(.name),
            ui.progress(self.done, .{
                .caption = ui.print("{d}%{s}", .{ self.done, if (paused) "  Paused" else "" }),
                .muted = self.control.state() != .normal,
            }),
        }));
    }
};

pub const demo = Demo.of(Progress, .{
    .info = .{
        .name = "Progress",
        .category = .feedback,
        .kind = .component,
        .api = &.{"ui.progress"},
        .terms = &.{ "progress bar", "percent", "copy" },
        .use = "Show work of known size, such as copying a file.",
        .keys = "C advances, Z goes back.",
        .result = "Paused keeps the known value instead of resetting it.",
    },
    .file = "progress",
});

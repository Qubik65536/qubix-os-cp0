//! App lifecycle: what the runtime calls, and when. Events and frames are counted apart, because
//! the runtime draws one frame for the keys that arrive together.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Events", "Frames", "Ticks" };

/// Frames drawn since the catalogue started. A view takes its state as const, so the count
/// lives outside it: counting is the one thing this view changes, to show when frames happen.
var frames: u32 = 0;

const AppLifecycle = struct {
    /// Key presses, each one an event.
    events: u32 = 0,
    ticks: u32 = 0,
    running: bool = false,

    pub fn handleKey(self: *AppLifecycle, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        self.events += 1;
        if (event.is(.space)) self.running = !self.running;
        return .stay;
    }

    /// Asks for a tick each second, only while running.
    pub fn tickInterval(self: *const AppLifecycle) ?u32 {
        return if (self.running) 1000 else null;
    }

    pub fn tick(self: *AppLifecycle, _: u32) void {
        self.ticks += 1;
    }

    pub fn view(self: *const AppLifecycle, ui: *kit.Ui) void {
        frames +%= 1;
        ui.hints(&.{
            .{ .key = "spc", .action = if (self.running) "pause" else "run" },
            .{ .key = "esc", .action = "back" },
        });
        const values = [_][]const u8{
            ui.print("{d}", .{self.events}),
            ui.print("{d}", .{frames}),
            ui.print("{d} s{s}", .{ self.ticks, if (self.running) "" else ", paused" }),
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.descriptionList(&labels, &values, .{}),
            ui.text("Keys that come together make one frame. Paused, no tick comes and the app sleeps.").wrap(),
        }));
    }
};

// Too large for the stack.
var test_canvas: kit.Canvas = .{};

test "a burst of keys counts as events, and one frame follows it" {
    var lifecycle: AppLifecycle = .{};
    for (0..5) |_| _ = lifecycle.handleKey(.{ .key = .{ .character = 'a' }, .down = true });
    const before = frames;
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    lifecycle.view(&ui);
    ui.end();
    try std.testing.expectEqual(5, lifecycle.events);
    try std.testing.expectEqual(before + 1, frames);
    try std.testing.expectEqual(null, lifecycle.tickInterval());
}

pub const demo = Demo.of(AppLifecycle, .{
    .info = .{
        .name = "App lifecycle",
        .category = .runtime,
        .kind = .helper,
        .api = &.{ "run", "handleKey", "view", "tickInterval", "tick" },
        .terms = &.{ "render", "quit" },
        .use = "An app handles keys and draws frames. Ticks add time.",
        .keys = "Press keys fast, then Space runs or pauses the seconds.",
        .result = "Events can outnumber frames. Paused, nothing ticks.",
    },
    .file = "app_lifecycle",
});

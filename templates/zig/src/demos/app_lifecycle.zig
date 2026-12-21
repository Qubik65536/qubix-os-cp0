//! App lifecycle: what the runtime calls, and when.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Keys", "Ticks" };

const AppLifecycle = struct {
    keys: u32 = 0,
    ticks: u32 = 0,
    running: bool = false,

    pub fn handleKey(self: *AppLifecycle, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        self.keys += 1;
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
        ui.hints(&.{
            .{ .key = "spc", .action = if (self.running) "pause" else "run" },
            .{ .key = "esc", .action = "back" },
        });
        const values = [_][]const u8{
            ui.print("{d} keys", .{self.keys}),
            ui.print("{d} s{s}", .{ self.ticks, if (self.running) "" else ", paused" }),
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.descriptionList(&labels, &values, .{}),
            ui.text("A frame follows every event. With no tick asked for, the app sleeps.").wrap(),
        }));
    }
};

pub const demo = Demo.of(AppLifecycle, .{
    .info = .{
        .name = "App lifecycle",
        .category = .runtime,
        .kind = .helper,
        .api = &.{ "run", "handleKey", "view", "tickInterval", "tick" },
        .terms = &.{ "render", "quit" },
        .use = "An app handles keys and draws frames. Ticks add time.",
        .keys = "Space runs or pauses the seconds. Any key counts.",
        .result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
    },
    .file = "app_lifecycle",
});

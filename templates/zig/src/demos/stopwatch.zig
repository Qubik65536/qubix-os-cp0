//! Stopwatch: start, stop, laps and reset, driven by ticks.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// A time as minutes, seconds and tenths, printed into the frame.
fn time(ui: *kit.Ui, ms: u32) []const u8 {
    return ui.print("{d:0>2}:{d:0>2}.{d}", .{ ms / 60000, ms / 1000 % 60, ms / 100 % 10 });
}

const Stopwatch = struct {
    running: bool = false,
    elapsed_ms: u32 = 0,
    /// The newest lap first.
    laps: [3]u32 = undefined,
    lap_count: usize = 0,

    pub fn handleKey(self: *Stopwatch, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.space)) self.running = !self.running;
        if (event.is(.enter) and self.running) {
            var index: usize = @min(self.lap_count, self.laps.len - 1);
            while (index > 0) : (index -= 1) self.laps[index] = self.laps[index - 1];
            self.laps[0] = self.elapsed_ms;
            self.lap_count = @min(self.lap_count + 1, self.laps.len);
        }
        if (event.is(.backspace) and !self.running) {
            self.elapsed_ms = 0;
            self.lap_count = 0;
        }
        return .stay;
    }

    pub fn tickInterval(self: *const Stopwatch) ?u32 {
        return if (self.running) 100 else null;
    }

    pub fn tick(self: *Stopwatch, elapsed_ms: u32) void {
        self.elapsed_ms +|= elapsed_ms;
    }

    pub fn view(self: *const Stopwatch, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Spc", .action = if (self.running) "Stop" else "Start" },
            .{ .key = "Ent", .action = "Lap" },
            .{ .key = "Bksp", .action = "Reset" },
        });
        const laps = ui.column().gap(.small);
        for (self.laps[0..self.lap_count], 0..) |lap, index| _ = laps.child(ui.textf("Lap {d}  {s}", .{ self.lap_count - index, time(ui, lap) }));
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            // The clock font has digits and the colon only, so the tenths are in the system font.
            ui.row().alignment(.end).color(if (self.running) .highlight else .name).children(.{
                ui.textf("{d:0>2}:{d:0>2}", .{ self.elapsed_ms / 60000, self.elapsed_ms / 1000 % 60 }).font(.clock),
                ui.textf(".{d}", .{self.elapsed_ms / 100 % 10}),
            }),
            laps,
        }));
    }
};

pub const demo = Demo.of(Stopwatch, .{
    .info = .{
        .name = "Stopwatch",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "tickInterval", "tick" },
        .terms = &.{ "timer", "lap", "time" },
        .use = "Measure time with ticks: ten a second while running, none while stopped.",
        .keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
        .result = "Stopped, the time holds still. Reset only works when stopped.",
    },
    .file = "stopwatch",
});

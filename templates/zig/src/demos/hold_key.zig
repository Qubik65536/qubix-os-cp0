//! Hold key: telling a tap from a hold, as Esc and Tab do on the device.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const hold_ms = 600;

const HoldKey = struct {
    down: bool = false,
    held_ms: u32 = 0,
    verdict: []const u8 = "Hold or tap Enter.",

    pub fn handleKey(self: *HoldKey, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        if (!event.is(.enter)) return .stay;
        if (event.down and !self.down) {
            self.down = true;
            self.held_ms = 0;
            self.verdict = "Down...";
        } else if (!event.down and self.down) {
            self.down = false;
            if (self.held_ms < hold_ms) self.verdict = "Tap";
        }
        return .stay;
    }

    /// While the key is down, count time until it becomes a hold.
    pub fn tickInterval(self: *const HoldKey) ?u32 {
        return if (self.down and self.held_ms < hold_ms) 20 else null;
    }

    pub fn tick(self: *HoldKey, elapsed_ms: u32) void {
        self.held_ms += elapsed_ms;
        // A hold acts while the key is still down, as Tab locks before it is released.
        if (self.held_ms >= hold_ms) self.verdict = "Hold";
    }

    pub fn view(self: *const HoldKey, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Ent", .action = "Tap or Hold" },
            .{ .key = "Esc", .action = "Back" },
        });
        const held: u32 = @min(self.held_ms, hold_ms);
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text(self.verdict).color(.name),
            ui.progress(@intCast(held * 100 / hold_ms), .{ .caption = ui.print("{d} ms of {d}", .{ @min(self.held_ms, 9999), hold_ms }) }),
            ui.text("The hold happens at 600 ms, before you let go.").wrap(),
        }));
    }
};

pub const demo = Demo.of(HoldKey, .{
    .info = .{
        .name = "Hold Key",
        .category = .input,
        .kind = .recipe,
        .api = &.{ "KeyEvent.phase", "tickInterval", "ui.progress" },
        .terms = &.{ "hold", "tap", "long press", "key up" },
        .use = "One key, two actions: tap for one, hold for the other.",
        .keys = "Tap Enter, then hold it for a second.",
        .result = "A tap shows on release. A hold shows at 600 ms while the key is still down.",
    },
    .file = "hold_key",
});

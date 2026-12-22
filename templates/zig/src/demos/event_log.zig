//! Event log: a scrolling record of what happened, newest at the bottom.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const kinds = [_][]const u8{ "Door Opened", "Door Closed", "Motion" };
const max = 20;
const rows = 6;

const Entry = struct { second: u32, kind: usize };

const EventLog = struct {
    log: [max]Entry = undefined,
    count: usize = 0,
    scroll: usize = 0,
    clock_ms: u32 = 0,

    /// Logs an event, dropping the oldest when the log is full, and scrolls to it.
    fn add(self: *EventLog, kind: usize) void {
        if (self.count == max) {
            std.mem.copyForwards(Entry, self.log[0 .. max - 1], self.log[1..]);
            self.count -= 1;
        }
        self.log[self.count] = .{ .second = self.clock_ms / 1000, .kind = kind };
        self.count += 1;
        self.scroll = self.count -| rows;
    }

    pub fn handleKey(self: *EventLog, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.backspace)) {
            self.count = 0;
            self.scroll = 0;
        }
        switch (event.key) {
            .character => |character| if (character >= '1' and character <= '3') self.add(character - '1'),
            .named => {},
        }
        if (kit.nav(event)) |to| switch (to) {
            .up => self.scroll -|= 1,
            .down => self.scroll = @min(self.scroll + 1, self.count -| rows),
            else => {},
        };
        return .stay;
    }

    /// A clock for the timestamps, while the log is open.
    pub fn tickInterval(_: *const EventLog) ?u32 {
        return 1000;
    }

    pub fn tick(self: *EventLog, elapsed_ms: u32) void {
        self.clock_ms +|= elapsed_ms;
    }

    pub fn view(self: *const EventLog, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "1-3", .action = "Log" },
            .{ .key = "F/X", .action = "Scroll" },
            .{ .key = "Bksp", .action = "Clear" },
        });
        const lines = ui.column().padding(.small).gap(.medium);
        if (self.count == 0) _ = lines.child(ui.text("Press 1, 2 or 3 to log an event.").wrap());
        const end = @min(self.scroll + rows, self.count);
        for (self.log[self.scroll..end], self.scroll..) |entry, index| {
            const newest = index + 1 == self.count;
            _ = lines.child(ui.textf("{d:>4} s  {s}", .{ entry.second, kinds[entry.kind] }).color(if (newest) .highlight else .name));
        }
        ui.add(lines);
    }
};

pub const demo = Demo.of(EventLog, .{
    .info = .{
        .name = "Event Log",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "tickInterval", "tick" },
        .terms = &.{ "log", "history", "scroll", "timestamps" },
        .use = "Keep the last twenty events and scroll through them.",
        .keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
        .result = "The newest line is highlighted. After twenty, the oldest goes.",
    },
    .file = "event_log",
});

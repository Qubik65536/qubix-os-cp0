//! Parts counter: a small app. Count three kinds of parts and reset with a confirmation.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const parts = [_][]const u8{ "Screws", "Washers", "Nuts" };
/// The question has one answer; Esc keeps the counts.
const reset_focus: kit.TabsState = .{};

const PartsCounter = struct {
    counts: [parts.len]u32 = .{ 4, 2, 1 },
    list: kit.ListState = .{ .wrap = true },
    confirming: bool = false,

    pub fn handleKey(self: *PartsCounter, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (self.confirming) {
            if (event.is(.enter)) self.counts = @splat(0);
            if (event.is(.enter) or event.is(.esc)) self.confirming = false;
            return .stay;
        }
        if (event.is(.esc)) return .leave;
        if (event.is(.backspace)) self.confirming = true;
        const count = &self.counts[self.list.selected];
        if (kit.nav(event)) |to| switch (to) {
            .up, .down => _ = self.list.handleKey(event, parts.len),
            .left => count.* -|= 1,
            .right => count.* = @min(count.* + 1, 999),
            .enter, .back => {},
        };
        return .stay;
    }

    pub fn view(self: *const PartsCounter, ui: *kit.Ui) void {
        ui.title("parts");
        ui.hints(if (self.confirming) &.{
            .{ .key = "ent", .action = "reset" },
            .{ .key = "esc", .action = "keep" },
        } else &.{
            .{ .key = "f/x", .action = "part" },
            .{ .key = "z/c", .action = "-/+" },
            .{ .key = "bksp", .action = "reset" },
        });
        var items: [parts.len]kit.ui.ListItem = undefined;
        var total: u32 = 0;
        for (parts, self.counts, &items) |name, count, *item| {
            item.* = .{ .label = name, .value = ui.print("{d}", .{count}) };
            total += count;
        }
        ui.add(.{
            ui.list(&self.list, &items, .{}),
            ui.textf("{d} parts in total", .{total}).padding(.small),
        });
        if (self.confirming) ui.dialog("Reset all counts?", &.{"Reset"}, &reset_focus);
    }
};

pub const demo = Demo.of(PartsCounter, .{
    .info = .{
        .name = "Parts counter",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "ui.list", "ListState", "ui.dialog" },
        .terms = &.{ "counter", "confirm", "inventory" },
        .use = "A list, values that change in place, and a question before losing data.",
        .keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
        .result = "Cancelling keeps every count. The total follows each change.",
    },
    .file = "parts_counter",
});

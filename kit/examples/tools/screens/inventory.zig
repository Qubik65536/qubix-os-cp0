//! Two quantities on one screen. The selection decides which one Z and C change.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Inventory = struct {
    rows: [2]CounterRow = .{
        .{ .label = "Screws", .value = 12 },
        .{ .label = "Washers", .value = 7 },
    },
    selected: usize = 0,

    const keys = kit.Bindings(enum { up, down, less, more, back }).init(.{
        .up = .repeatable(.up, ""),
        .down = .repeatable(.down, ""),
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .back = .press(.esc, "back"),
    }).group(.up, .down, "select");

    pub fn handleKey(self: *Inventory, event: kit.KeyEvent) kit.Action {
        switch (keys.match(event) orelse return .none) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, self.rows.len - 1),
            .less => self.rows[self.selected].decrement(),
            .more => self.rows[self.selected].increment(),
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Inventory, b: kit.Builder) kit.Screen {
        var shown: [2]kit.Element = undefined;
        for (&shown, &self.rows, 0..) |*element, *row, index| element.* = row.view(b, index == self.selected);
        return .{
            .title = "inventory",
            .body = b.column(&shown).gap(.screen),
            .hints = keys.hints(),
        };
    }
};

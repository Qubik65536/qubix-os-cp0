//! Two quantities on one screen. The screen keeps its own focus: the selected row gets Z and C.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Inventory = struct {
    rows: [2]CounterRow = .{ .init("Screws", 12), .init("Washers", 7) },
    selected: usize = 0,

    const select_keys = kit.Bindings(enum { up, down }).init(.{
        .up = .repeatable(.up, ""),
        .down = .repeatable(.down, ""),
    }).group(.up, .down, "select");

    const back_keys = kit.Bindings(enum { back }).init(.{ .back = .press(.esc, "back") });

    pub fn handleKey(self: *Inventory, event: kit.KeyEvent) kit.Action {
        switch (self.rows[self.selected].count.handleKey(event)) {
            .changed, .used => return .none,
            .ignored => {},
        }
        if (select_keys.match(event)) |direction| switch (direction) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, self.rows.len - 1),
        };
        if (back_keys.match(event) != null) return .back;
        return .none;
    }

    pub fn view(self: *const Inventory, b: kit.Builder) kit.Screen {
        var shown: [2]kit.Element = undefined;
        for (&shown, &self.rows, 0..) |*element, *row, index| element.* = row.view(b, index == self.selected);
        return .{
            .title = "inventory",
            .body = b.column(&shown).gap(.screen),
            .hints = select_keys.hints().concat(self.rows[self.selected].count.hints()).concat(back_keys.hints()),
        };
    }
};

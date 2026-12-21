//! A labelled quantity that any screen can show. Its parent owns the selection and the keys.
const kit = @import("kit");

pub const CounterRow = struct {
    label: []const u8,
    value: u16 = 0,

    pub fn increment(self: *CounterRow) void {
        self.value +|= 1;
    }

    pub fn decrement(self: *CounterRow) void {
        self.value -|= 1;
    }

    /// A fresh row for this frame. The parent says whether it is the selected one.
    pub fn view(self: *const CounterRow, b: kit.Builder, selected: bool) kit.Element {
        return b.listRow(.{ .label = self.label, .value = b.format("{d}", .{self.value}) }, selected);
    }
};

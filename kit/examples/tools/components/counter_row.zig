//! A labelled quantity that any screen can show. Its parent owns the selection and decides
//! which keys reach it.
const kit = @import("kit");

pub const CounterRow = struct {
    label: []const u8,
    /// The quantity, with the keys and hints of a stepper: Z for less and C for more.
    count: kit.StepperState,

    pub fn init(label: []const u8, value: i32) CounterRow {
        return .{ .label = label, .count = .init(.{ .max = 9999, .value = value }) };
    }

    /// A fresh row for this frame. The parent says whether it is the selected one.
    pub fn view(self: *const CounterRow, b: kit.Builder, selected: bool) kit.Element {
        return b.listRow(.{ .label = self.label, .value = b.format("{d}", .{self.count.value}) }, selected);
    }
};

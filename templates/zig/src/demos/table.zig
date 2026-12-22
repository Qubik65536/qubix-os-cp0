//! Table: rows and aligned columns, sortable without losing alignment.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Row = struct { track: []const u8, peak: i32, average: i32 };
const by_name = [_]Row{
    .{ .track = "Bass", .peak = -8, .average = -18 },
    .{ .track = "Drum", .peak = -4, .average = -12 },
    .{ .track = "Lead", .peak = -6, .average = -15 },
};
const by_peak = [_]Row{ by_name[1], by_name[2], by_name[0] };

/// Numbers line up on the right.
const columns = [_]kit.ui.TableColumn{
    .{ .title = "Track" },
    .{ .title = "Peak", .alignment = .end },
    .{ .title = "Average", .alignment = .end },
};

const Table = struct {
    control: control.Control(enum { normal, by_peak, disabled }) = .{},
    selected: usize = 0,

    pub fn handleKey(self: *Table, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.rowStep(event) == 0 or self.control.refused()) return .stay;
        self.selected = control.cycleRows(self.selected, by_name.len, event);
        return .stay;
    }

    pub fn view(self: *const Table, ui: *kit.Ui) void {
        const sorted = if (self.control.state() == .by_peak) &by_peak else &by_name;
        var cells: [by_name.len][columns.len][]const u8 = undefined;
        var rows: [by_name.len][]const []const u8 = undefined;
        for (sorted, &cells, &rows) |row, *line, *shown| {
            line.* = .{ row.track, ui.print("{d}", .{row.peak}), ui.print("{d}", .{row.average}) };
            shown.* = line;
        }
        self.control.view(ui, &.{.{ .key = "F/X", .action = "Row" }}, ui.table(&columns, &rows, .{
            .selected = if (self.control.disabled()) null else self.selected,
            .compact = true,
            .disabled = self.control.disabled(),
        }).fillWidth());
    }
};

pub const demo = Demo.of(Table, .{
    .info = .{
        .name = "Table",
        .category = .data,
        .kind = .component,
        .api = &.{ "ui.table", "TableColumn" },
        .terms = &.{ "columns", "grid", "sort", "levels" },
        .use = "Show rows with several values each, such as track levels.",
        .keys = "F/X selects a row.",
        .result = "Numbers align on the right in both orders.",
    },
    .file = "table",
});

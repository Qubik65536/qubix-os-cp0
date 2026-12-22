//! Tree: folders that open in place, with empty folders shown as empty.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const State = enum { normal, empty_folder, disabled };
const folders = [_][]const u8{ "src", "docs" };

/// The visible rows: folders, and the files of open ones, indented.
fn rows(state: State, open: [folders.len]bool, buffer: *[8][]const u8) []const []const u8 {
    const files = [_][]const []const u8{ &.{ "  main.zig", "  ui.zig" }, if (state == .empty_folder) &.{"  (Empty)"} else &.{"  guide.md"} };
    var count: usize = 0;
    for (folders, files, open) |folder, inside, is_open| {
        buffer[count] = folder;
        count += 1;
        if (!is_open) continue;
        for (inside) |name| {
            buffer[count] = name;
            count += 1;
        }
    }
    return buffer[0..count];
}

const Tree = struct {
    control: control.Control(State) = .{},
    open: [folders.len]bool = .{ true, false },
    /// Four rows show; the list scrolls to the others.
    list: kit.ListState = .{ .rows = 4 },

    pub fn handleKey(self: *Tree, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.actsOnRows(event) or self.control.refused()) return .stay;
        var buffer: [8][]const u8 = undefined;
        const shown = rows(self.control.state(), self.open, &buffer);
        self.list.selected = control.cycleRows(self.list.selected, shown.len, event);
        if (event.is(.enter) and shown[self.list.selected][0] != ' ') {
            const folder: usize = if (std.mem.eql(u8, shown[self.list.selected], folders[0])) 0 else 1;
            self.open[folder] = !self.open[folder];
            self.list.clamp(rows(self.control.state(), self.open, &buffer).len);
        }
        return .stay;
    }

    pub fn view(self: *const Tree, ui: *kit.Ui) void {
        var buffer: [8][]const u8 = undefined;
        self.control.view(ui, &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Open" },
        }, ui.list(&self.list, rows(self.control.state(), self.open, &buffer), .{
            .compact = true,
            .disabled = self.control.disabled(),
        }).fillWidth());
    }
};

pub const demo = Demo.of(Tree, .{
    .info = .{
        .name = "Tree",
        .category = .data,
        .kind = .recipe,
        .api = &.{ "ui.list", "ListState" },
        .terms = &.{ "folders", "hierarchy", "outline", "files" },
        .use = "Show things in things, as folders.",
        .keys = "F/X moves, Enter opens or closes a folder.",
        .result = "An empty folder says so instead of showing nothing.",
    },
    .file = "tree",
});

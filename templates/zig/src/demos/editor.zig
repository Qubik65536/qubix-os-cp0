//! Editor: several lines of text with a cursor. Read only lets the cursor move but not change.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const width = 30;

/// A line of the editor: the text, padded with spaces to the width.
fn padded(comptime text: []const u8) [width]u8 {
    return (text ++ @as([width - text.len]u8, @splat(' '))).*;
}

const Editor = struct {
    control: control.Control(enum { normal, read_only, disabled }) = .{},
    text: [3][width]u8 = .{ padded("Buy milk"), padded("Call Ana"), padded("Fix bike") },
    line: usize = 0,
    column: usize = 8,

    fn moveLeft(self: *Editor) void {
        if (self.column > 0) {
            self.column -= 1;
        } else if (self.line > 0) {
            self.line -= 1;
            self.column = width - 1;
        }
    }

    fn moveRight(self: *Editor) void {
        if (self.column < width - 1) {
            self.column += 1;
        } else if (self.line < self.text.len - 1) {
            self.line += 1;
            self.column = 0;
        }
    }

    /// Inserts an a at the cursor and pushes the rest of the line right.
    fn insert(self: *Editor) void {
        const row = &self.text[self.line];
        std.mem.copyBackwards(u8, row[self.column + 1 ..], row[self.column .. width - 1]);
        row[self.column] = 'a';
        self.column = @min(self.column + 1, width - 1);
    }

    pub fn handleKey(self: *Editor, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.acts(event) or self.control.refused()) return .stay;
        switch (control.step(event)) {
            -1 => self.moveLeft(),
            1 => self.moveRight(),
            else => {},
        }
        if (!event.is(.enter)) return .stay;
        if (self.control.state() == .read_only) {
            self.control.result = "It's read only: nothing is inserted.";
        } else {
            self.insert();
            self.control.result = "An a is inserted.";
        }
        return .stay;
    }

    pub fn view(self: *const Editor, ui: *kit.Ui) void {
        const lines = ui.column().gap(.small).disabled(self.control.disabled());
        for (&self.text, 0..) |*row, index| {
            const shown = ui.text(row).color(.name);
            // The cursor is a line one character wide in front of its column.
            if (index == self.line and !self.control.disabled()) {
                _ = shown.child(ui.box().size(1, kit.mono.lineHeight()).background(.highlight).at(.top_left, .px(@as(i32, @intCast(self.column)) * kit.mono.advance), .none));
            }
            _ = lines.child(shown);
        }
        self.control.view(ui, &.{
            .{ .key = "Z/C", .action = "Cursor" },
            .{ .key = "Ent", .action = "Insert" },
        }, lines);
    }
};

pub const demo = Demo.of(Editor, .{
    .info = .{
        .name = "Editor",
        .category = .views,
        .kind = .simulation,
        .terms = &.{ "text area", "multiline", "cursor", "notes" },
        .use = "Edit several lines of text, as notes.",
        .keys = "Z/C moves the cursor, Enter inserts an a.",
        .result = "It pretends: Enter puts an a. Read only changes nothing.",
    },
    .file = "editor",
});

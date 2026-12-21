//! Theme files: one line per colour role. A missing or repeated role is an error.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const complete =
    \\main = #56728B
    \\text-on-main = #FFFFFF
    \\highlight = #FF7E30
    \\background = #081018
    \\tile = #182029
    \\selected-tile = #56728B
    \\icon = #7490A9
    \\name = #CFDAE2
    \\text = #94A9BA
    \\wallpaper = #2F4252
    \\selected = fill
;

const Sample = struct { name: []const u8, source: []const u8 };
const samples = [_]Sample{
    .{ .name = "complete", .source = complete },
    .{ .name = "no highlight", .source = complete[0..38] ++ complete[58..] },
    .{ .name = "main twice", .source = complete ++ "\nmain = #000000" },
    .{ .name = "not a colour", .source = "main = blue\n" ++ complete[15..] },
};

/// The file shows in two columns of six lines.
const per_column = 6;
const shown_lines = 2 * per_column;

const ThemeFiles = struct {
    chosen: usize = 0,

    pub fn handleKey(self: *ThemeFiles, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .up => self.chosen = (self.chosen + samples.len - 1) % samples.len,
            .right, .down => self.chosen = (self.chosen + 1) % samples.len,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const ThemeFiles, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "sample" },
            .{ .key = "esc", .action = "back" },
        });
        const sample = samples[self.chosen];
        // The file's lines in two columns, then the result of parsing it.
        const columns = ui.row().gap(.large);
        var column = ui.column();
        var lines = std.mem.tokenizeScalar(u8, sample.source, '\n');
        var index: usize = 0;
        while (lines.next()) |line| : (index += 1) {
            if (index == shown_lines) break;
            if (index % per_column == 0) {
                column = ui.column().grow().font(.small);
                _ = columns.child(column);
            }
            _ = column.child(ui.text(line));
        }
        const result = if (kit.Theme.parse(sample.source)) |_| "parse: ok" else |err| ui.print("parse: {t}", .{err});
        ui.add(ui.column().grow().padding(.small).gap(.medium).children(.{
            ui.text(sample.name).color(.highlight),
            columns,
            ui.spacer(),
            ui.text(result).color(.name),
        }));
    }
};

pub const demo = Demo.of(ThemeFiles, .{
    .info = .{
        .name = "Theme files",
        .category = .style,
        .kind = .helper,
        .api = &.{"Theme.parse"},
        .terms = &.{ "theme", ".theme", "MissingRole", "DuplicateRole" },
        .use = "A theme is a text file, so a new look needs no code. Errors show early.",
        .keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.",
        .result = "Only the complete file parses. The others name what is wrong.",
    },
    .file = "theme_files",
});

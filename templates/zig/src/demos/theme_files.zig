//! Theme files: one line per colour role. A missing or repeated role is an error.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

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

var chosen: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .up => chosen = (chosen + samples.len - 1) % samples.len,
        .right, .down => chosen = (chosen + 1) % samples.len,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const sample = samples[chosen];
    kit.mono.draw(canvas, ui.left, 28, sample.name, theme.highlight);
    var lines = std.mem.tokenizeScalar(u8, sample.source, '\n');
    // Two columns of the file's lines, then the result of parsing it.
    var index: i32 = 0;
    while (lines.next()) |line| : (index += 1) {
        if (index == 12) break;
        kit.small.draw(canvas, ui.left + @divTrunc(index, 6) * 152, 44 + @mod(index, 6) * 13, line, theme.text);
    }
    var buffer: [40]u8 = undefined;
    const result = if (kit.Theme.parse(sample.source)) |_| "parse: ok" else |err| std.fmt.bufPrint(&buffer, "parse: error.{t}", .{err}) catch unreachable;
    kit.mono.draw(canvas, ui.left, 130, result, theme.name);
    kit.widgets.drawTitleBar(canvas, theme, "theme files", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "sample" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Theme files",
        .category = .style,
        .terms = &.{ "Theme.parse", "theme", ".theme", "MissingRole", "DuplicateRole" },
        .use = "A theme is a text file, so a new look needs no code. Errors show early.",
        .keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.",
        .result = "Only the complete file parses. The others name what is wrong.",
    },
    .file = "theme_files",
    .handleKey = handleKey,
    .render = render,
};

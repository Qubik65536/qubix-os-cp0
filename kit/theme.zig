//! Themes: small files that give each job on the screen a colour.
//!
//! A line is `job = value`. Lines that start with # are comments. Every job must be there
//! once, so a theme can't be half finished without anyone noticing.

const std = @import("std");
const Color = @import("screen.zig").Color;

/// How the selected tile is drawn.
pub const Selected = enum {
    /// Filled with its colour, with corners in the highlight colour.
    fill,
    /// A frame in the main colour, and a square of it behind the icon.
    frame,
};

pub const Theme = struct {
    main: Color,
    text_on_main: Color,
    highlight: Color,
    background: Color,
    tile: Color,
    selected_tile: Color,
    icon: Color,
    name: Color,
    text: Color,
    wallpaper: Color,
    selected: Selected,

    pub fn parse(source: []const u8) !Theme {
        var theme: Theme = undefined;
        const jobs = comptime std.meta.fieldNames(Theme);
        var found: [jobs.len]bool = @splat(false);

        var lines = std.mem.tokenizeAny(u8, source, "\r\n");
        while (lines.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \t");
            if (trimmed.len == 0 or trimmed[0] == '#') continue;
            const equals = std.mem.indexOfScalar(u8, trimmed, '=') orelse return error.NoEqualsSign;
            const job = std.mem.trim(u8, trimmed[0..equals], " \t");
            const value = std.mem.trim(u8, trimmed[equals + 1 ..], " \t");
            const index = try theme.set(job, value);
            if (found[index]) return error.JobTwice;
            found[index] = true;
        }
        for (found) |is_there| if (!is_there) return error.JobMissing;
        return theme;
    }

    /// Sets one job by its name in the file, and gives back its position.
    fn set(self: *Theme, job: []const u8, value: []const u8) !usize {
        inline for (comptime std.meta.fieldNames(Theme), 0..) |field, index| {
            if (sameJob(field, job)) {
                if (@TypeOf(@field(self, field)) == Color) {
                    @field(self, field) = try Color.parse(value);
                } else {
                    @field(self, field) = std.meta.stringToEnum(Selected, value) orelse return error.UnknownStyle;
                }
                return index;
            }
        }
        return error.UnknownJob;
    }
};

/// Files write `text-on-main` where Zig needs `text_on_main`.
fn sameJob(field: []const u8, job: []const u8) bool {
    if (field.len != job.len) return false;
    for (field, job) |a, b| if (a != b and !(a == '_' and b == '-')) return false;
    return true;
}

/// The themes that come with the system.
pub const BuiltIn = enum {
    default,
    orange,

    pub fn load(self: BuiltIn) Theme {
        return switch (self) {
            // The tests below parse both, so a mistake in them can't get this far.
            inline else => |name| Theme.parse(@embedFile("assets/themes/" ++ @tagName(name) ++ ".theme")) catch unreachable,
        };
    }
};

const complete = @embedFile("assets/themes/default.theme");

test "both themes are complete" {
    _ = try Theme.parse(@embedFile("assets/themes/default.theme"));
    _ = try Theme.parse(@embedFile("assets/themes/orange.theme"));
}

test "the two fixed colours are exactly right" {
    const blue = try Color.parse("#56728B");
    const orange = try Color.parse("#FF7E30");
    try std.testing.expectEqual(blue, BuiltIn.default.load().main);
    try std.testing.expectEqual(orange, BuiltIn.default.load().highlight);
    try std.testing.expectEqual(orange, BuiltIn.orange.load().main);
}

test "a broken theme says what is wrong" {
    try std.testing.expectError(error.JobMissing, Theme.parse("main = #000000"));
    try std.testing.expectError(error.UnknownJob, Theme.parse("shadow = #000000"));
    try std.testing.expectError(error.NoEqualsSign, Theme.parse("main #000000"));
    try std.testing.expectError(error.NotAColor, Theme.parse("main = blue"));
    try std.testing.expectError(error.JobTwice, Theme.parse(complete ++ "\nmain = #000000"));
    try std.testing.expectError(error.UnknownStyle, Theme.parse("selected = glow"));
}

//! Themes: small files that give every colour role a colour.
//!
//! A role says what a colour is for, such as "highlight". A line is `role = value`, and lines
//! that start with # are comments. Every role must be there exactly once, so an incomplete
//! theme is an error and not a surprise on the screen.

const std = @import("std");
const Color = @import("canvas.zig").Color;

/// How the selected tile is drawn.
pub const SelectionStyle = enum {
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
    selected: SelectionStyle,

    pub fn parse(source: []const u8) !Theme {
        var theme: Theme = undefined;
        const roles = comptime std.meta.fieldNames(Theme);
        var seen: [roles.len]bool = @splat(false);

        var lines = std.mem.tokenizeAny(u8, source, "\r\n");
        while (lines.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \t");
            if (trimmed.len == 0 or trimmed[0] == '#') continue;
            const equals = std.mem.indexOfScalar(u8, trimmed, '=') orelse return error.MissingEqualsSign;
            const role = std.mem.trim(u8, trimmed[0..equals], " \t");
            const value = std.mem.trim(u8, trimmed[equals + 1 ..], " \t");
            const index = try theme.set(role, value);
            if (seen[index]) return error.DuplicateRole;
            seen[index] = true;
        }
        for (seen) |is_set| if (!is_set) return error.MissingRole;
        return theme;
    }

    /// Sets one role by its name in the file and returns its index.
    fn set(self: *Theme, role: []const u8, value: []const u8) !usize {
        inline for (comptime std.meta.fieldNames(Theme), 0..) |field, index| {
            if (isSameRole(field, role)) {
                if (@TypeOf(@field(self, field)) == Color) {
                    @field(self, field) = try Color.parse(value);
                } else {
                    @field(self, field) = std.meta.stringToEnum(SelectionStyle, value) orelse return error.UnknownSelectionStyle;
                }
                return index;
            }
        }
        return error.UnknownRole;
    }
};

/// Files write `text-on-main` where Zig needs `text_on_main`.
fn isSameRole(field: []const u8, role: []const u8) bool {
    if (field.len != role.len) return false;
    for (field, role) |a, b| if (a != b and !(a == '_' and b == '-')) return false;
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

test "the two brand colours are never changed" {
    const blue = try Color.parse("#56728B");
    const orange = try Color.parse("#FF7E30");
    try std.testing.expectEqual(blue, BuiltIn.default.load().main);
    try std.testing.expectEqual(orange, BuiltIn.default.load().highlight);
    try std.testing.expectEqual(orange, BuiltIn.orange.load().main);
}

test "a broken theme says what is wrong" {
    try std.testing.expectError(error.MissingRole, Theme.parse("main = #000000"));
    try std.testing.expectError(error.UnknownRole, Theme.parse("shadow = #000000"));
    try std.testing.expectError(error.MissingEqualsSign, Theme.parse("main #000000"));
    try std.testing.expectError(error.InvalidColor, Theme.parse("main = blue"));
    try std.testing.expectError(error.DuplicateRole, Theme.parse(complete ++ "\nmain = #000000"));
    try std.testing.expectError(error.UnknownSelectionStyle, Theme.parse("selected = glow"));
}

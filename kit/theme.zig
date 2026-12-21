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
    /// Text, icons and lines of a disabled control: dimmer than text, but readable on a tile.
    /// A theme without it uses its text colour.
    disabled: Color,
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
        for (seen, roles) |is_set, role| if (!is_set) {
            // Themes written before the disabled role read on, with readable disabled text.
            if (std.mem.eql(u8, role, "disabled")) {
                theme.disabled = theme.text;
                continue;
            }
            return error.MissingRole;
        };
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

/// The contrast of two colours, from 1 to 21, as WCAG measures it from their sRGB values.
fn contrast(a: Color, b: Color) f32 {
    const Luminance = struct {
        fn channel(value: u8) f32 {
            const c = @as(f32, @floatFromInt(value)) / 255;
            return if (c <= 0.03928) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
        }
        fn of(color: Color) f32 {
            return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
        }
    };
    const x = Luminance.of(a);
    const y = Luminance.of(b);
    return (@max(x, y) + 0.05) / (@min(x, y) + 0.05);
}

test "disabled text is readable on a tile and the background, and dimmer than text" {
    for ([_]BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        try std.testing.expect(contrast(theme.disabled, theme.tile) >= 3);
        try std.testing.expect(contrast(theme.disabled, theme.background) >= 3);
        try std.testing.expect(contrast(theme.disabled, theme.tile) < contrast(theme.text, theme.tile) / 1.5);
        // The wallpaper colour it replaces could hardly be read.
        try std.testing.expect(contrast(theme.wallpaper, theme.tile) < 2);
    }
}

test "a theme without the disabled role uses its text colour" {
    var older: [complete.len]u8 = undefined;
    var length: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, complete, '\n');
    while (lines.next()) |line| if (!std.mem.startsWith(u8, line, "disabled")) {
        @memcpy(older[length..][0..line.len], line);
        older[length + line.len] = '\n';
        length += line.len + 1;
    };
    const theme = try Theme.parse(older[0..length]);
    try std.testing.expectEqual(theme.text, theme.disabled);
}

test "a broken theme says what is wrong" {
    try std.testing.expectError(error.MissingRole, Theme.parse("main = #000000"));
    try std.testing.expectError(error.UnknownRole, Theme.parse("shadow = #000000"));
    try std.testing.expectError(error.MissingEqualsSign, Theme.parse("main #000000"));
    try std.testing.expectError(error.InvalidColor, Theme.parse("main = blue"));
    try std.testing.expectError(error.DuplicateRole, Theme.parse(complete ++ "\nmain = #000000"));
    try std.testing.expectError(error.UnknownSelectionStyle, Theme.parse("selected = glow"));
}

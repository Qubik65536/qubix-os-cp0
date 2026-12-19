//! The index of demos, in catalogue order within each category.
//!
//! To remove a demo, delete its file in src/demos and its line here. To add one, copy a demo
//! that is close to what you want, rename it, and list it here.

const std = @import("std");
const Demo = @import("demo.zig").Demo;

pub const all = [_]Demo{
    // Widgets
    @import("demos/title_bar.zig").demo,
    @import("demos/key_hints.zig").demo,
    @import("demos/page_dots.zig").demo,
    @import("demos/tiles.zig").demo,
    @import("demos/list.zig").demo,
    @import("demos/empty_state.zig").demo,
    // Input
    @import("demos/text_entry.zig").demo,
    @import("demos/key_events.zig").demo,
    @import("demos/modifiers.zig").demo,
    @import("demos/hold_key.zig").demo,
    // Drawing
    @import("demos/shapes.zig").demo,
    @import("demos/blending.zig").demo,
    @import("demos/clipping.zig").demo,
    @import("demos/rgb565.zig").demo,
    @import("demos/hit_test.zig").demo,
    @import("demos/frame_size.zig").demo,
    // Style
    @import("demos/palette.zig").demo,
    @import("demos/icons.zig").demo,
    @import("demos/fonts.zig").demo,
    @import("demos/wallpaper.zig").demo,
    @import("demos/alignment.zig").demo,
    @import("demos/theme_files.zig").demo,
    // Runtime
    @import("demos/motion.zig").demo,
    @import("demos/date_math.zig").demo,
    @import("demos/battery.zig").demo,
    @import("demos/caps.zig").demo,
    @import("demos/device_status.zig").demo,
    @import("demos/app_lifecycle.zig").demo,
    // Recipes
    @import("demos/parts_counter.zig").demo,
    @import("demos/stopwatch.zig").demo,
    @import("demos/arithmetic.zig").demo,
    @import("demos/search.zig").demo,
    @import("demos/form.zig").demo,
    @import("demos/event_log.zig").demo,
};

/// "Title bar" is in title_bar.zig: the guide shows the path, so it must be right.
fn fileName(buffer: []u8, name: []const u8) []const u8 {
    for (name, 0..) |character, index| buffer[index] = if (character == ' ') '_' else std.ascii.toLower(character);
    return buffer[0..name.len];
}

test "each demo's file is named after it, and names are unique" {
    for (all, 0..) |demo, index| {
        var buffer: [64]u8 = undefined;
        try std.testing.expectEqualStrings(fileName(&buffer, demo.info.name), demo.file);
        for (all[index + 1 ..]) |other| try std.testing.expect(!std.mem.eql(u8, demo.info.name, other.info.name));
    }
}

// Demos with tests of their own.
test {
    _ = @import("demos/arithmetic.zig");
}

//! The invented songs of the emulator, the tests and the pictures. Their covers are in sample_art.zig
//! and their music in sample_tune.zig. The last one has no cover, as many songs don't.

const Sample = @import("library.zig").Library.Sample;

pub const songs = [_]Sample{
    .{ .title = "Paper Lanterns", .artist = "The Quiet Rooms", .album = "Shoreline", .seconds = 214, .cover = 0 },
    .{ .title = "Low Tide", .artist = "The Quiet Rooms", .album = "Shoreline", .seconds = 187, .cover = 0 },
    .{ .title = "Night Bus", .artist = "Marlow Finch", .album = "Last Stop", .seconds = 241, .cover = 1 },
    .{ .title = "Copper Wire", .artist = "Marlow Finch", .album = "Last Stop", .seconds = 163, .cover = 1 },
    .{ .title = "Slow Weather", .artist = "Ada Quill", .album = "Steps", .seconds = 295, .cover = 2 },
    .{ .title = "Seventeen Steps", .artist = "Ada Quill", .album = "Steps", .seconds = 208, .cover = 2 },
    .{ .title = "Harbour Light", .artist = "Tin Orchard", .album = "Harbour Light", .seconds = 232, .cover = 3 },
    .{ .title = "Kitchen Tape", .artist = "Tin Orchard", .album = "Demos", .seconds = 154, .cover = null },
};

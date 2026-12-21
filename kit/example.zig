//! The example of the system's tour that an app was opened for, and how the app reports it done.
//!
//! The system opens an app for an example of its tour with QUBIX_EXAMPLE set to the example's
//! name, such as camera-zoom. Only the app sees whether the example's task was done, such as a
//! zoomed photo taken. When it sees that, it calls `done`, which writes "example done" on
//! standard output. The system reads that line and, when the app leaves, counts the example
//! done instead of tried. See system/tour.zig and child.zig.

const std = @import("std");

/// The line that reports it, as the system reads it.
pub const line = "example done";
/// The longest name kept. The system's names are much shorter.
const max_name = 64;

var name_buffer: [max_name]u8 = undefined;
var name_length: usize = 0;
var output_io: ?std.Io = null;
var reported = false;

/// Reads QUBIX_EXAMPLE, as kit.run does before the app starts. Without io nothing is written,
/// as in tests, whose standard output belongs to the test runner.
pub fn load(io: ?std.Io, environment: *const std.process.Environ.Map) void {
    output_io = io;
    reported = false;
    const value = environment.get("QUBIX_EXAMPLE") orelse "";
    name_length = if (value.len <= max_name) value.len else 0;
    @memcpy(name_buffer[0..name_length], value[0..name_length]);
}

/// The name of the example that the app was opened for, or null when there is none.
pub fn name() ?[]const u8 {
    return if (name_length == 0) null else name_buffer[0..name_length];
}

/// Whether this call is the one that reports: the first, while there is an example.
fn takeReport() bool {
    if (name() == null or reported) return false;
    reported = true;
    return true;
}

/// Reports that the app shows the result of its example. Once is enough: later calls write
/// nothing, and without an example nothing happens.
pub fn done() void {
    if (!takeReport()) return;
    const io = output_io orelse return;
    std.Io.File.stdout().writeStreamingAll(io, line ++ "\n") catch {};
}

test "an app opened for an example reports it once, and one without reports nothing" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    load(null, &environment);
    try std.testing.expectEqual(null, name());
    try std.testing.expect(!takeReport());

    try environment.put("QUBIX_EXAMPLE", "camera-zoom");
    load(null, &environment);
    try std.testing.expectEqualStrings("camera-zoom", name().?);
    try std.testing.expect(takeReport());
    try std.testing.expect(!takeReport());
    done();

    // An empty or overlong name is no example.
    try environment.put("QUBIX_EXAMPLE", "");
    load(null, &environment);
    try std.testing.expectEqual(null, name());
    const long: [max_name + 1]u8 = @splat('x');
    try environment.put("QUBIX_EXAMPLE", &long);
    load(null, &environment);
    try std.testing.expectEqual(null, name());
}

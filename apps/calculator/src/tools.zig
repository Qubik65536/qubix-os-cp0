//! Tools: what the calculator can do, each with an example to insert at the prompt, and the
//! search over them by name or example.

const std = @import("std");

pub const Tool = struct { name: []const u8, example: []const u8 };

/// What the first graph tool draws. It needs nothing that the user has defined.
pub const plot_body = "x^2";

/// One tool of each kind first, so an empty search shows the range of the calculator.
pub const all = [_]Tool{
    .{ .name = "Plot Graph", .example = "plot(" ++ plot_body ++ ")" },
    .{ .name = "Hexadecimal", .example = "hex(144)" },
    .{ .name = "Convert Units", .example = "2 MiB to MB" },
    .{ .name = "Scientific", .example = "sqrt(144)" },
    .{ .name = "Complex", .example = "abs(3+4i)" },
    .{ .name = "Define a Function", .example = "square(x) = x^2" },
    .{ .name = "Store a Variable", .example = "r = 2" },
    .{ .name = "Plot a Range", .example = "plot(sin(x), -pi, pi)" },
    .{ .name = "Binary", .example = "bin(10)" },
    .{ .name = "Octal", .example = "oct(64)" },
    .{ .name = "Two's Complement", .example = "hex(-1, 32)" },
    .{ .name = "Bitwise And", .example = "0xFF & 0x0F" },
    .{ .name = "Bitwise Or", .example = "0xF0 | 0x0F" },
    .{ .name = "Exclusive Or", .example = "5 xor 3" },
    .{ .name = "Bitwise Not", .example = "~5" },
    .{ .name = "Shift Left", .example = "1 << 4" },
    .{ .name = "Shift Right", .example = "256 >> 2" },
    .{ .name = "Data Size", .example = "32 MiB to KiB" },
    .{ .name = "Distance", .example = "5 km to mi" },
    .{ .name = "Speed", .example = "100 km/h to mi/h" },
    .{ .name = "Temperature", .example = "20 degC to degF" },
    .{ .name = "Energy", .example = "1 kWh to J" },
    .{ .name = "Polar Form", .example = "polar(3+4i)" },
    .{ .name = "From Polar", .example = "2 ang 90" },
    .{ .name = "Angle of Complex", .example = "arg(1+i)" },
    .{ .name = "Conjugate", .example = "conj(3+4i)" },
    .{ .name = "Power", .example = "2^10" },
    .{ .name = "Logarithm", .example = "log(1000)" },
    .{ .name = "Natural Log", .example = "ln(e^2)" },
    .{ .name = "Trigonometry", .example = "sin(30)" },
    .{ .name = "Degrees", .example = "deg" },
    .{ .name = "Radians", .example = "rad" },
    .{ .name = "Complex Results", .example = "cplx" },
    .{ .name = "Real Results Only", .example = "real" },
    .{ .name = "Round", .example = "round(2.5)" },
    .{ .name = "Last Result", .example = "ans * 2" },
};

fn contains(text: []const u8, query: []const u8) bool {
    return std.ascii.findIgnoreCase(text, query) != null;
}

/// The tools whose name or example has the query, in the order of the list. An empty query
/// matches every tool.
pub fn search(query: []const u8, found: *[all.len]u8) []const u8 {
    const wanted = std.mem.trim(u8, query, " ");
    var count: usize = 0;
    for (all, 0..) |tool, index| if (contains(tool.name, wanted) or contains(tool.example, wanted)) {
        found[count] = @intCast(index);
        count += 1;
    };
    return found[0..count];
}

test "tools are found by name or by example, ignoring case" {
    var found: [all.len]u8 = undefined;
    try std.testing.expectEqual(all.len, search("", &found).len);
    try std.testing.expectEqualStrings("Plot Graph", all[search("plot", &found)[0]].name);
    try std.testing.expectEqualStrings("Hexadecimal", all[search("HEX", &found)[0]].name);
    try std.testing.expectEqualStrings("Data Size", all[search("KiB", &found)[0]].name);
    try std.testing.expectEqualStrings("Exclusive Or", all[search(" xor", &found)[0]].name);
    try std.testing.expectEqual(0, search("nothing like it", &found).len);
}

test "every example runs in a new session, and each plot has a curve" {
    const Session = @import("expression.zig").Session;
    const graphs = @import("graph.zig");
    for (all) |tool| {
        var session: Session = .{};
        const outcome = session.run(tool.example) catch |err| {
            // The last result needs one before it.
            if (std.mem.startsWith(u8, tool.example, "ans")) continue;
            std.debug.print("{s}: {t}\n", .{ tool.example, err });
            return err;
        };
        if (outcome != .plot) continue;
        const graph: graphs.Graph = .open(&session, outcome.plot);
        try std.testing.expect(graph.at(&session, 1) != null);
    }
}

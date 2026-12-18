//! Draws the test pictures: one for each screen that must not change by accident.
//!
//!     zig build pictures   saves them in system/pictures, after a wanted change
//!     zig build test       compares them, and puts any that differ in zig-out/pictures
//!
//! Look at every new picture before you keep it.

const std = @import("std");
const kit = @import("kit");
const Home = @import("home.zig").Home;

const saved = "system/pictures";
const different = "zig-out/pictures";

const Picture = struct {
    name: []const u8,
    /// The messages that lead to this screen, as an app gets them.
    messages: []const u8,
};

const device = "clock 14:07\nbattery 82\nwifi 3\n";

const pictures = [_]Picture{
    .{ .name = "home", .messages = device },
    .{ .name = "home-orange", .messages = device ++ "theme orange\n" },
    .{ .name = "home-second-page", .messages = device ++ "key down right\nkey down right\nkey down right\n" },
    .{ .name = "home-second-page-orange", .messages = device ++ "theme orange\nkey down right\nkey down right\nkey down right\n" },
    .{ .name = "not-built-yet", .messages = device ++ "key down enter\n" },
    .{ .name = "full-battery", .messages = "clock 00:00\nbattery 100\ncharging on\nwifi 0\n" },
};

var screen: kit.Screen = undefined;
var bytes: [kit.size_in_bytes]u8 = undefined;

fn drawPicture(picture: Picture) !void {
    var home: Home = .{};
    var surroundings: kit.Surroundings = .init();
    var lines = std.mem.tokenizeScalar(u8, picture.messages, '\n');
    while (lines.next()) |line| {
        const message = try kit.Message.parse(line);
        surroundings.update(message);
        if (message == .key) _ = home.key(message.key);
    }
    home.draw(&screen, surroundings.look());
    screen.toBytes(&bytes);
}

fn writeChunk(out: *std.Io.Writer, kind: *const [4]u8, data: []const u8) !void {
    try out.writeInt(u32, @intCast(data.len), .big);
    try out.writeAll(kind);
    try out.writeAll(data);
    var sum = std.hash.Crc32.init();
    sum.update(kind);
    sum.update(data);
    try out.writeInt(u32, sum.final(), .big);
}

/// The picture as a PNG, with the colours the device really shows.
fn toPng(gpa: std.mem.Allocator) ![]u8 {
    const row_size = 1 + kit.width * 3; // every row starts with a 0: "stored as it is"
    const raw = try gpa.alloc(u8, row_size * kit.height);
    defer gpa.free(raw);
    for (0..kit.height) |y| {
        raw[y * row_size] = 0;
        for (0..kit.width) |x| {
            const value = std.mem.readInt(u16, bytes[(y * kit.width + x) * 2 ..][0..2], .little);
            const red: u8 = @intCast(value >> 11);
            const green: u8 = @intCast((value >> 5) & 0x3F);
            const blue: u8 = @intCast(value & 0x1F);
            raw[y * row_size + 1 + x * 3 ..][0..3].* = .{
                red << 3 | red >> 2,
                green << 2 | green >> 4,
                blue << 3 | blue >> 2,
            };
        }
    }

    var packed_data: std.Io.Writer.Allocating = try .initCapacity(gpa, 4096);
    defer packed_data.deinit();
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var compress: std.compress.flate.Compress = try .init(&packed_data.writer, window, .zlib, .default);
    try compress.writer.writeAll(raw);
    try compress.finish();

    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try out.writer.writeAll("\x89PNG\r\n\x1a\n");
    var header: [13]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], kit.width, .big);
    std.mem.writeInt(u32, header[4..8], kit.height, .big);
    header[8..13].* = .{ 8, 2, 0, 0, 0 }; // 8 bits for each of red, green and blue
    try writeChunk(&out.writer, "IHDR", &header);
    try writeChunk(&out.writer, "IDAT", packed_data.written());
    try writeChunk(&out.writer, "IEND", "");
    return out.toOwnedSlice();
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const save = arguments.len > 1 and std.mem.eql(u8, arguments[1], "save");
    const here = std.Io.Dir.cwd();

    var wrong: usize = 0;
    for (pictures) |picture| {
        try drawPicture(picture);
        const png = try toPng(gpa);
        defer gpa.free(png);

        var path_buffer: [128]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}.png", .{ saved, picture.name });
        if (save) {
            try here.createDirPath(io, saved);
            try here.writeFile(io, .{ .sub_path = path, .data = png });
            continue;
        }
        const expected = here.readFileAlloc(io, path, gpa, .limited(1 << 20)) catch |problem| {
            std.debug.print("{s}: can't read it ({t})\n", .{ path, problem });
            wrong += 1;
            continue;
        };
        defer gpa.free(expected);
        if (std.mem.eql(u8, expected, png)) continue;

        wrong += 1;
        try here.createDirPath(io, different);
        var new_buffer: [128]u8 = undefined;
        const new_path = try std.fmt.bufPrint(&new_buffer, "{s}/{s}.png", .{ different, picture.name });
        try here.writeFile(io, .{ .sub_path = new_path, .data = png });
        std.debug.print("{s} changed. The new one is {s}\n", .{ path, new_path });
    }
    if (wrong > 0) {
        std.debug.print("{d} of {d} pictures are different. If that is wanted: zig build pictures\n", .{ wrong, pictures.len });
        std.process.exit(1);
    }
}

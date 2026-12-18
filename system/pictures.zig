//! Draws the test pictures: one for each screen that must not change by accident.
//!
//!     zig build pictures   saves them after a wanted change
//!     zig build test       compares them, and puts any that differ in zig-out/pictures
//!
//! Each picture is saved in system/pictures as it is. Those that the documents show are also
//! saved in docs/pictures, three times larger. So the documents always show the real system.
//!
//! Look at every new picture before you keep it.

const std = @import("std");
const kit = @import("kit");
const Home = @import("home.zig").Home;

const different = "zig-out/pictures";

/// Where the pictures go, and how many pixels each pixel becomes.
const Copy = struct { folder: []const u8, scale: usize, for_documents: bool = false };
const copies = [_]Copy{
    .{ .folder = "system/pictures", .scale = 1 },
    .{ .folder = "docs/pictures", .scale = 3, .for_documents = true },
};

const Picture = struct {
    name: []const u8,
    /// The messages that lead to this screen, as an app gets them.
    messages: []const u8,
    shows: enum { system, colors } = .system,
    in_documents: bool = true,
};

const device = "clock 14:07\nbattery 82\nwifi 3\n";

const pictures = [_]Picture{
    .{ .name = "home", .messages = device },
    .{ .name = "home-orange", .messages = device ++ "theme orange\n", .in_documents = false },
    .{ .name = "home-second-page", .messages = device ++ "key down right\nkey down right\nkey down right\n" },
    .{ .name = "home-second-page-orange", .messages = device ++ "theme orange\nkey down right\nkey down right\nkey down right\n" },
    .{ .name = "not-built-yet", .messages = device ++ "key down enter\n", .in_documents = false },
    .{ .name = "colours", .messages = "", .shows = .colors },
    .{ .name = "colours-orange", .messages = "theme orange\n", .shows = .colors },
    .{ .name = "full-battery", .messages = "clock 00:00\nbattery 100\ncharging on\nwifi 0\n", .in_documents = false },
};

var screen: kit.Screen = undefined;
var bytes: [kit.size_in_bytes]u8 = undefined;

/// Every colour of a theme with the job it has.
fn drawColors(look: kit.Look) void {
    const theme = look.theme;
    screen.clear(theme.background);
    const jobs = comptime std.meta.fieldNames(@TypeOf(theme.*));
    comptime var count: i32 = 0;
    inline for (jobs) |job| {
        if (@FieldType(@TypeOf(theme.*), job) == kit.Color) {
            const x = 8 + @divTrunc(count, 5) * 158;
            const y = 8 + @mod(count, 5) * 32;
            const place: kit.Rect = .{ .x = x, .y = y, .w = 26, .h = 26 };
            screen.fill(place, @field(theme, job));
            screen.frame(place, 1, theme.text);
            kit.text.write(&screen, x + 36, y + 8, comptime written(job), theme.name);
            count += 1;
        }
    }
}

/// The name of a job as theme files write it.
fn written(comptime job: []const u8) []const u8 {
    comptime var name: [job.len]u8 = undefined;
    inline for (job, 0..) |letter, index| name[index] = if (letter == '_') '-' else letter;
    const done = name;
    return &done;
}

fn drawPicture(picture: Picture) !void {
    var home: Home = .{};
    var surroundings: kit.Surroundings = .init();
    var lines = std.mem.tokenizeScalar(u8, picture.messages, '\n');
    while (lines.next()) |line| {
        const message = try kit.Message.parse(line);
        surroundings.update(message);
        if (message == .key) _ = home.key(message.key);
    }
    switch (picture.shows) {
        .system => home.draw(&screen, surroundings.look()),
        .colors => drawColors(surroundings.look()),
    }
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
fn toPng(gpa: std.mem.Allocator, scale: usize) ![]u8 {
    const row_size = 1 + kit.width * scale * 3; // every row starts with a 0: "stored as it is"
    const raw = try gpa.alloc(u8, row_size * kit.height * scale);
    defer gpa.free(raw);
    for (0..kit.height * scale) |y| {
        raw[y * row_size] = 0;
        for (0..kit.width * scale) |x| {
            const index = (y / scale) * kit.width + x / scale;
            const value = std.mem.readInt(u16, bytes[index * 2 ..][0..2], .little);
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
    std.mem.writeInt(u32, header[0..4], @intCast(kit.width * scale), .big);
    std.mem.writeInt(u32, header[4..8], @intCast(kit.height * scale), .big);
    header[8..13].* = .{ 8, 2, 0, 0, 0 }; // 8 bits for each of red, green and blue
    try writeChunk(&out.writer, "IHDR", &header);
    try writeChunk(&out.writer, "IDAT", packed_data.written());
    try writeChunk(&out.writer, "IEND", "");
    return out.toOwnedSlice();
}

/// Saves one picture, or compares it with the saved one. Tells if it is as expected.
fn handle(io: std.Io, gpa: std.mem.Allocator, name: []const u8, copy: Copy, save: bool) !bool {
    const here = std.Io.Dir.cwd();
    const png = try toPng(gpa, copy.scale);
    defer gpa.free(png);

    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}.png", .{ copy.folder, name });
    if (save) {
        try here.createDirPath(io, copy.folder);
        try here.writeFile(io, .{ .sub_path = path, .data = png });
        return true;
    }
    const expected = here.readFileAlloc(io, path, gpa, .limited(1 << 20)) catch |problem| {
        std.debug.print("{s}: can't read it ({t})\n", .{ path, problem });
        return false;
    };
    defer gpa.free(expected);
    if (std.mem.eql(u8, expected, png)) return true;

    try here.createDirPath(io, different);
    var new_buffer: [128]u8 = undefined;
    const new_path = try std.fmt.bufPrint(&new_buffer, "{s}/{s}-{d}x.png", .{ different, name, copy.scale });
    try here.writeFile(io, .{ .sub_path = new_path, .data = png });
    std.debug.print("{s} changed. The new one is {s}\n", .{ path, new_path });
    return false;
}

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const save = arguments.len > 1 and std.mem.eql(u8, arguments[1], "save");

    var wrong: usize = 0;
    for (pictures) |picture| {
        try drawPicture(picture);
        for (copies) |copy| {
            if (copy.for_documents and !picture.in_documents) continue;
            if (!try handle(init.io, init.gpa, picture.name, copy, save)) wrong += 1;
        }
    }
    if (wrong > 0) {
        std.debug.print("{d} pictures are different. If that is wanted: zig build pictures\n", .{wrong});
        std.process.exit(1);
    }
}

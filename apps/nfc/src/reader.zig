//! Where tags come from: a simulated reader with tag images from files, or the NFC chip of the
//! CC1101 cap. The screen asks the reader for taps, reads and writes pages, and presents a
//! message as a temporary card.
//!
//! A tag image is a text file of hexadecimal bytes, four to a line for the four bytes of a
//! page, with # for comments. The simulator loads every *.tag file of its folder. A tag is
//! tapped by the t key, which puts the next image on the reader, or by writing an image's name
//! into the file "field" of the folder; an empty or missing "field" takes it away. An image that isn't there
//! yet is tapped once it is, and one that is still being copied again once there is more of it. Writes change
//! the image in memory only, so the files stay as they are.

const std = @import("std");
const kit = @import("kit");
const type2 = @import("type2.zig");
const st25r3916 = @import("st25r3916.zig");

pub const max_tags = 16;
pub const max_card = 1024;
const max_file = 16 * 1024;
const field_file = "field";

/// Reads a tag image. Returns the number of bytes, or nothing for a file that isn't one.
pub fn parseImage(text: []const u8, out: []u8) ?usize {
    var length: usize = 0;
    var high: ?u4 = null;
    var at: usize = 0;
    while (at < text.len) : (at += 1) {
        const character = text[at];
        if (character == '#') {
            while (at < text.len and text[at] != '\n') at += 1;
            continue;
        }
        if (std.ascii.isWhitespace(character)) {
            if (high != null) return null;
            continue;
        }
        const digit: u4 = @intCast(std.fmt.charToDigit(character, 16) catch return null);
        if (high) |first| {
            if (length == out.len) return null;
            out[length] = @as(u8, first) << 4 | digit;
            length += 1;
            high = null;
        } else high = digit;
    }
    return if (high == null) length else null;
}

pub const Image = struct {
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    memory: [type2.max_bytes]u8 = undefined,
    /// 0 for a file that isn't a tag image: the tag answers but can't be read.
    len: usize = 0,

    pub fn name(self: *const Image) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

pub const Change = st25r3916.Change;
pub const CardEvent = st25r3916.CardEvent;
pub const Tag = st25r3916.Tag;
pub const Kind = st25r3916.Kind;

/// How long the name of a tag image may be.
const max_name = 64;

/// The reader of the emulator and the tests.
pub const Simulator = struct {
    /// Whether the folder could be read.
    state: enum { read, missing, no_folder, unreadable } = .read,
    /// Images that were left out: their names are too long, or there were too many.
    long_names: usize = 0,
    /// Images that couldn't be read, such as those of another user, and the first of them.
    unread: usize = 0,
    unread_buffer: [max_name]u8 = undefined,
    unread_len: usize = 0,
    too_many: usize = 0,
    images: [max_tags]Image = undefined,
    count: usize = 0,
    present: ?usize = null,
    /// Counts taps and removals, so that the reader reports each once.
    generation: u32 = 0,
    reported: u32 = 0,
    folder: []const u8 = "",
    field_buffer: [max_name]u8 = undefined,
    field_len: usize = 0,
    /// "field" names an image that isn't there yet.
    is_awaited: bool = false,
    /// "field" has more than a name. Its start could be the name of another image.
    is_field_long: bool = false,
    /// A message presented as a card, until it ends.
    card_buffer: [max_card]u8 = undefined,
    card_len: ?usize = null,
    card_event: ?CardEvent = null,
    pages_written: usize = 0,
    /// A tag that takes writes but keeps them wrong, as in a weak field: the tests' failed check.
    garble_writes: bool = false,
    /// The field is off: a tag that is held here isn't seen.
    is_off: bool = false,

    pub fn add(self: *Simulator, file_name: []const u8, memory: []const u8) ?usize {
        if (self.count == max_tags) return null;
        const image = &self.images[self.count];
        image.name_len = @min(file_name.len, image.name_buffer.len);
        @memcpy(image.name_buffer[0..image.name_len], file_name[0..image.name_len]);
        image.len = @min(memory.len, image.memory.len);
        @memcpy(image.memory[0..image.len], memory[0..image.len]);
        self.count += 1;
        return self.count - 1;
    }

    fn find(self: *const Simulator, file_name: []const u8) ?usize {
        for (self.images[0..self.count], 0..) |*image, index| {
            if (std.mem.eql(u8, image.name(), file_name)) return index;
        }
        return null;
    }

    /// Reads the memory of a tag image: nothing of a file that isn't one, or that is too long to be one.
    fn readImage(io: std.Io, folder: std.Io.Dir, file_name: []const u8, memory: *[type2.max_bytes]u8) ?[]const u8 {
        const text = kit.paths.readFile(io, folder, file_name, &file_text) catch return null;
        return memory[0..if (text.len < file_text.len) parseImage(text, memory) orelse 0 else 0];
    }

    fn loadFile(self: *Simulator, io: std.Io, folder: std.Io.Dir, file_name: []const u8) ?usize {
        var memory: [type2.max_bytes]u8 = undefined;
        return self.add(file_name, readImage(io, folder, file_name, &memory) orelse return null);
    }

    /// The first image that couldn't be read.
    pub fn firstUnread(self: *const Simulator) []const u8 {
        return self.unread_buffer[0..self.unread_len];
    }

    /// Why there is no tag to tap, and so what to change. Null when there is one.
    pub fn problem(self: *const Simulator) ?[]const u8 {
        if (self.count > 0) return null;
        return switch (self.state) {
            .missing => "The folder isn't there.",
            .no_folder => "It is a file, not a folder.",
            .unreadable => "The folder can't be read.",
            .read => if (self.unread > 0)
                "The .tag files can't be read."
            else if (self.long_names > 0)
                std.fmt.comptimePrint("The names are longer than {d} bytes.", .{max_name})
            else
                "The folder has no .tag file.",
        };
    }

    /// Loads the tag images of a folder, in the order of their names.
    pub fn load(self: *Simulator, io: std.Io, path: []const u8) void {
        self.folder = path;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch |err| {
            self.state = switch (err) {
                error.FileNotFound => .missing,
                error.NotDir => .no_folder,
                else => .unreadable,
            };
            return;
        };
        defer folder.close(io);
        var names: [max_tags][max_name]u8 = undefined;
        var lengths: [max_tags]usize = undefined;
        var count: usize = 0;
        var entries = folder.iterate();
        while (entries.next(io) catch failed: {
            self.state = .unreadable;
            break :failed null;
        }) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".tag")) continue;
            if (entry.name.len > max_name) {
                self.long_names += 1;
                continue;
            }
            if (count == max_tags) {
                self.too_many += 1;
                continue;
            }
            @memcpy(names[count][0..entry.name.len], entry.name);
            lengths[count] = entry.name.len;
            count += 1;
        }
        // Sorted by hand: few names, and no allocator.
        for (@min(1, count)..count) |end| {
            var index = end;
            while (index > 0 and std.mem.lessThan(u8, names[index][0..lengths[index]], names[index - 1][0..lengths[index - 1]])) : (index -= 1) {
                std.mem.swap([max_name]u8, &names[index], &names[index - 1]);
                std.mem.swap(usize, &lengths[index], &lengths[index - 1]);
            }
        }
        for (0..count) |index| {
            const name = names[index][0..lengths[index]];
            if (self.loadFile(io, folder, name) != null) continue;
            if (self.unread == 0) {
                @memcpy(self.unread_buffer[0..name.len], name);
                self.unread_len = name.len;
            }
            self.unread += 1;
        }
    }

    pub fn tap(self: *Simulator, index: usize) void {
        self.present = index;
        self.generation +%= 1;
    }

    pub fn remove(self: *Simulator) void {
        if (self.present == null) return;
        self.present = null;
        self.generation +%= 1;
    }

    /// Takes the tag away and puts the next one on the reader. After the last, none.
    pub fn tapNext(self: *Simulator) void {
        const next = if (self.present) |index| index + 1 else 0;
        self.remove();
        if (next < self.count) self.tap(next);
    }

    /// A phone reads the card that is presented, with this result.
    pub fn phoneRead(self: *Simulator, event: CardEvent) void {
        if (self.card_len != null) self.card_event = event;
    }

    pub fn card(self: *const Simulator) ?[]const u8 {
        return self.card_buffer[0 .. self.card_len orelse return null];
    }

    /// The image that the "field" file names, while the folder doesn't have it.
    pub fn awaited(self: *const Simulator) ?[]const u8 {
        return if (self.is_awaited) self.field_buffer[0..self.field_len] else null;
    }

    fn isWhole(image: *const Image) bool {
        return if (type2.read(image.memory[0..image.len])) |layout| !layout.is_partial else |_| false;
    }

    /// Looks again at a tag from "field" that isn't whole: its file may still be on its way.
    fn renew(self: *Simulator, io: std.Io, folder: std.Io.Dir) void {
        const image = &self.images[self.present orelse return];
        if (isWhole(image) or !std.mem.eql(u8, image.name(), self.field_buffer[0..self.field_len])) return;
        var memory: [type2.max_bytes]u8 = undefined;
        const again = readImage(io, folder, image.name(), &memory) orelse return;
        if (std.mem.eql(u8, again, image.memory[0..image.len])) return;
        @memcpy(image.memory[0..again.len], again);
        image.len = again.len;
        self.generation +%= 1;
    }

    /// Taps the tag named in the folder's "field" file when that file changes.
    fn watchField(self: *Simulator, io: std.Io) void {
        if (self.folder.len == 0) return;
        var folder = std.Io.Dir.cwd().openDir(io, self.folder, .{}) catch return;
        defer folder.close(io);
        var buffer: [4 * max_name]u8 = undefined;
        const text = kit.paths.readFile(io, folder, field_file, &buffer) catch "";
        var wanted = std.mem.trim(u8, text, " \t\r\n");
        self.is_field_long = wanted.len > max_name or text.len == buffer.len;
        if (self.is_field_long) wanted = "";
        const is_known = std.mem.eql(u8, wanted, self.field_buffer[0..self.field_len]);
        if (is_known and !self.is_awaited) return self.renew(io, folder);
        if (!is_known) {
            @memcpy(self.field_buffer[0..wanted.len], wanted);
            self.field_len = wanted.len;
            // The tag from before is gone, whether the next one is there or not.
            self.remove();
        }
        self.is_awaited = false;
        if (wanted.len == 0) return;
        const index = self.find(wanted) orelse self.loadFile(io, folder, wanted) orelse {
            self.is_awaited = true;
            return;
        };
        self.tap(index);
    }
};

// Too large for the stack.
var file_text: [max_file]u8 = undefined;

pub const Reader = union(enum) {
    none,
    simulated: *Simulator,
    device: *st25r3916.Device,

    /// A tag that arrived or left since the last call. After an error the reader is off, until turnOn.
    pub fn update(self: Reader, io: std.Io) !?Change {
        switch (self) {
            .none => return null,
            .device => |device| return device.update(),
            .simulated => |simulator| {
                if (simulator.is_off) return null;
                simulator.watchField(io);
                if (simulator.generation == simulator.reported) return null;
                simulator.reported = simulator.generation;
                return if (simulator.present == null) .left else .arrived;
            },
        }
    }

    pub fn isPresent(self: Reader) bool {
        return switch (self) {
            .simulated => |simulator| simulator.present != null,
            .device => |device| device.tag != null,
            .none => false,
        };
    }

    /// The ID and the kind of the tag, also of one that can't be read. A tag image has only its memory.
    pub fn tag(self: Reader) ?Tag {
        return switch (self) {
            .device => |device| device.tag,
            .simulated, .none => null,
        };
    }

    /// Several tags are here at once, so none can be read.
    pub fn hasSeveral(self: Reader) bool {
        return switch (self) {
            .device => |device| device.hasSeveral(),
            .simulated, .none => false,
        };
    }

    /// Turns the field off, which powers tags and which phones notice.
    pub fn turnOff(self: Reader) void {
        switch (self) {
            .none => {},
            .device => |device| device.turnOff(),
            .simulated => |simulator| simulator.is_off = true,
        }
    }

    /// Turns the field on again. A tag that is still here arrives anew.
    pub fn turnOn(self: Reader) !void {
        switch (self) {
            .none => {},
            .device => |device| try device.turnOn(),
            .simulated => |simulator| {
                simulator.is_off = false;
                if (simulator.present != null) simulator.generation +%= 1;
            },
        }
    }

    /// Reads the whole memory of the tag on the reader.
    pub fn read(self: Reader, out: []u8) ![]u8 {
        switch (self) {
            .none => return error.NoReader,
            .device => |device| return device.read(out),
            .simulated => |simulator| {
                const image = &simulator.images[simulator.present orelse return error.TagLost];
                if (image.len == 0) return error.Unreadable;
                @memcpy(out[0..image.len], image.memory[0..image.len]);
                return out[0..image.len];
            },
        }
    }

    /// Writes one page of four bytes, as the Type 2 WRITE command does.
    pub fn writePage(self: Reader, page: usize, bytes: [type2.page_size]u8) !void {
        switch (self) {
            .none => return error.NoReader,
            .device => |device| return device.writePage(page, bytes),
            .simulated => |simulator| {
                const image = &simulator.images[simulator.present orelse return error.TagLost];
                if ((page + 1) * type2.page_size > image.len) return error.OutOfRange;
                @memcpy(image.memory[page * type2.page_size ..][0..type2.page_size], &bytes);
                if (simulator.garble_writes) image.memory[page * type2.page_size + 3] ^= 0xFF;
                simulator.pages_written += 1;
            },
        }
    }

    /// Presents a message as a card that a phone can read, until stopCard. The field is off. The
    /// card's ID is new each time: 08 says that it is a random one, and never the ID of a tag.
    pub fn startCard(self: Reader, io: std.Io, message: []const u8) !void {
        switch (self) {
            .none => return error.NoReader,
            .device => |device| {
                var id = [4]u8{ 0x08, 0, 0, 0 };
                io.random(id[1..]);
                try device.startCard(message, id);
            },
            .simulated => |simulator| {
                if (message.len > max_card) return error.TooLarge;
                @memcpy(simulator.card_buffer[0..message.len], message);
                simulator.card_len = message.len;
                simulator.card_event = null;
            },
        }
    }

    pub fn cardEvent(self: Reader) ?CardEvent {
        switch (self) {
            .device => |device| return device.cardEvent(),
            .simulated => |simulator| {
                defer simulator.card_event = null;
                return simulator.card_event;
            },
            .none => return null,
        }
    }

    /// Ends the card. The reader's field stays off until turnOn.
    pub fn stopCard(self: Reader) void {
        switch (self) {
            .device => |device| device.turnOff(),
            .simulated => |simulator| {
                simulator.card_len = null;
                simulator.card_event = null;
            },
            .none => {},
        }
    }
};

test "tag images are read, with comments, and broken ones are refused" {
    var out: [8]u8 = undefined;
    try std.testing.expectEqual(5, parseImage("# a comment\n04 12 34 b2 # more\n5F", &out).?);
    try std.testing.expectEqualSlices(u8, &.{ 0x04, 0x12, 0x34, 0xB2, 0x5F }, out[0..5]);
    try std.testing.expectEqual(null, parseImage("0", &out));
    try std.testing.expectEqual(null, parseImage("0 4", &out));
    try std.testing.expectEqual(null, parseImage("zz", &out));
    try std.testing.expectEqual(null, parseImage("00 00 00 00 00 00 00 00 00", &out));
}

// Too large for the stack.
var test_folder: Simulator = .{};

test "a folder without a tag to tap says what to change" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const image = "04 11 22 BF 33 44 55 66 44 00 00 00 E1 10 12 00";
    const long_name = &@as([62]u8, @splat('a')) ++ ".tag";
    for ([_][]const u8{ "empty", "long", "both", "many" }) |name| try directory.dir.createDirPath(io, name);
    try directory.dir.writeFile(io, .{ .sub_path = "file", .data = image });
    try directory.dir.writeFile(io, .{ .sub_path = "long/" ++ long_name, .data = image });
    try directory.dir.writeFile(io, .{ .sub_path = "both/" ++ long_name, .data = image });
    try directory.dir.writeFile(io, .{ .sub_path = "both/short.tag", .data = image });
    for (0..max_tags + 2) |index| {
        var name: [16]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name, "many/{d}.tag", .{index}), .data = image });
    }
    var home_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const home = home_buffer[0..try directory.dir.realPath(io, &home_buffer)];
    for ([_]struct { []const u8, usize, usize, usize, ?[]const u8 }{
        .{ "missing", 0, 0, 0, "The folder isn't there." },
        .{ "file", 0, 0, 0, "It is a file, not a folder." },
        .{ "empty", 0, 0, 0, "The folder has no .tag file." },
        .{ "long", 0, 1, 0, "The names are longer than 64 bytes." },
        .{ "both", 1, 1, 0, null },
        .{ "many", max_tags, 0, 2, null },
    }) |case| {
        const name, const count, const long_names, const too_many, const problem = case;
        errdefer std.debug.print("{s}\n", .{name});
        var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
        test_folder = .{};
        test_folder.load(io, try std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ home, name }));
        try std.testing.expectEqual(count, test_folder.count);
        try std.testing.expectEqual(long_names, test_folder.long_names);
        try std.testing.expectEqual(too_many, test_folder.too_many);
        if (problem) |words| try std.testing.expectEqualStrings(words, test_folder.problem().?) else try std.testing.expect(test_folder.problem() == null);
        test_folder.tapNext();
        try std.testing.expectEqual(count > 0, test_folder.present != null);
    }
    // A file that can't be read isn't a missing one, and the others still work. A folder with the name of a file stands in for it,
    // because root, who may run this, can read every file.
    try directory.dir.createDirPath(io, "blocked/a.tag");
    for ([_]bool{ false, true }) |has_other| {
        if (has_other) try directory.dir.writeFile(io, .{ .sub_path = "blocked/b.tag", .data = "no image" });
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        test_folder = .{};
        test_folder.load(io, try std.fmt.bufPrint(&buffer, "{s}/blocked", .{home}));
        try std.testing.expectEqual(1, test_folder.unread);
        try std.testing.expectEqualStrings("a.tag", test_folder.firstUnread());
        try std.testing.expectEqual(@intFromBool(has_other), test_folder.count);
        if (has_other) try std.testing.expect(test_folder.problem() == null) else try std.testing.expectEqualStrings("The .tag files can't be read.", test_folder.problem().?);
    }
    // A tag that comes later through "field" ends the problem.
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    test_folder = .{};
    test_folder.load(io, try std.fmt.bufPrint(&path_buffer, "{s}/empty", .{home}));
    const reader: Reader = .{ .simulated = &test_folder };
    try std.testing.expect(try reader.update(io) == null);
    try directory.dir.writeFile(io, .{ .sub_path = "empty/new.tag", .data = image });
    try directory.dir.writeFile(io, .{ .sub_path = "empty/field", .data = "new.tag" });
    try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
    try std.testing.expect(test_folder.problem() == null);
}

test "a tag that isn't there yet takes the last one away, and comes once it is whole" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var memory: [type2.max_bytes]u8 = undefined;
    const image = type2.blank(.ntag213, .{ 4, 1, 2, 3, 4, 5, 6 }, &memory);
    var hex: [type2.max_bytes * 3]u8 = undefined;
    for (image, 0..) |byte, index| _ = try std.fmt.bufPrint(hex[index * 3 ..], "{X:0>2} ", .{byte});
    const text = hex[0 .. image.len * 3];
    try directory.dir.writeFile(io, .{ .sub_path = "a.tag", .data = text });
    try directory.dir.writeFile(io, .{ .sub_path = "field", .data = "a.tag\n" });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    test_folder = .{};
    test_folder.load(io, path_buffer[0..try directory.dir.realPath(io, &path_buffer)]);
    const reader: Reader = .{ .simulated = &test_folder };
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
    try directory.dir.writeFile(io, .{ .sub_path = "field", .data = "b.tag" });
    try std.testing.expectEqual(Change.left, (try reader.update(io)).?);
    try std.testing.expectError(error.TagLost, reader.read(&out));
    try std.testing.expectEqualStrings("b.tag", test_folder.awaited().?);
    try std.testing.expectEqual(null, try reader.update(io));
    // Half of it, then all of it.
    try directory.dir.writeFile(io, .{ .sub_path = "b.tag", .data = text[0..90] });
    try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
    try std.testing.expectEqual(30, (try reader.read(&out)).len);
    try std.testing.expect(test_folder.awaited() == null);
    try std.testing.expectEqual(null, try reader.update(io));
    try directory.dir.writeFile(io, .{ .sub_path = "b.tag", .data = text });
    try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
    try std.testing.expectEqualSlices(u8, image, try reader.read(&out));
    // A whole one is written in memory only, and its file doesn't take that back.
    try reader.writePage(4, .{ 1, 2, 3, 4 });
    try std.testing.expectEqual(null, try reader.update(io));
    try std.testing.expectEqual(1, (try reader.read(&out))[16]);
    try directory.dir.deleteFile(io, "field");
    try std.testing.expectEqual(Change.left, (try reader.update(io)).?);
}

test "the file field names a tag with its whole name, and one that is too long names none" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    const name = &@as([max_name - 4]u8, @splat('a')) ++ ".tag";
    try dir.writeFile(io, .{ .sub_path = name, .data = "04 11 22 BF" });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    test_folder = .{};
    test_folder.load(io, path_buffer[0..try dir.realPath(io, &path_buffer)]);
    const reader: Reader = .{ .simulated = &test_folder };
    const many_spaces: [4 * max_name]u8 = @splat(' ');
    for ([_][]const u8{ name, name ++ "\n", " " ++ name ++ " \r\n" }) |field| {
        for ([_][]const u8{ name ++ "-of-another\n", name ++ "x", name ++ many_spaces ++ "x" }) |long| {
            try dir.writeFile(io, .{ .sub_path = "field", .data = field });
            try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
            try std.testing.expect(!test_folder.is_field_long);
            try dir.writeFile(io, .{ .sub_path = "field", .data = long });
            try std.testing.expectEqual(Change.left, (try reader.update(io)).?);
            try std.testing.expect(test_folder.is_field_long and test_folder.awaited() == null);
            try std.testing.expectEqual(null, try reader.update(io));
        }
    }
    try dir.writeFile(io, .{ .sub_path = "field", .data = "" });
    try std.testing.expectEqual(null, try reader.update(io));
    try std.testing.expect(!test_folder.is_field_long);
}

test "a pipe among the tag images is counted as unread, and none holds the reader up" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var home_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const home = home_buffer[0..try dir.realPath(io, &home_buffer)];
    try dir.writeFile(io, .{ .sub_path = "b.tag", .data = "04 11 22 BF" });
    var paths: [2][std.fs.max_path_bytes]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(io, &.{ try std.fmt.bufPrint(&paths[0], "{s}/a.tag", .{home}), try std.fmt.bufPrint(&paths[1], "{s}/late", .{home}) });
    try dir.symLink(io, "a.tag", "c.tag", .{});
    test_folder = .{};
    test_folder.load(io, home);
    try std.testing.expectEqual(1, test_folder.count);
    try std.testing.expectEqual(2, test_folder.unread);
    try std.testing.expectEqualStrings("a.tag", test_folder.firstUnread());
    const reader: Reader = .{ .simulated = &test_folder };
    try dir.writeFile(io, .{ .sub_path = "field", .data = "b.tag" });
    try std.testing.expectEqual(Change.arrived, (try reader.update(io)).?);
    // The file field names a pipe, and then is one.
    try dir.writeFile(io, .{ .sub_path = "field", .data = "late" });
    try std.testing.expectEqual(Change.left, (try reader.update(io)).?);
    try std.testing.expectEqualStrings("late", test_folder.awaited().?);
    try dir.deleteFile(io, "field");
    try dir.symLink(io, "late", "field", .{});
    try std.testing.expectEqual(null, try reader.update(io));
    try std.testing.expect(test_folder.awaited() == null);
    try pipes.expectNoWait();
}

test "taps and removals are reported once each" {
    var simulator: Simulator = .{};
    var memory: [type2.max_bytes]u8 = undefined;
    _ = simulator.add("a.tag", type2.blank(.ntag213, .{ 4, 0, 0, 0, 0, 0, 1 }, &memory));
    _ = simulator.add("b.tag", "");
    const reader: Reader = .{ .simulated = &simulator };
    try std.testing.expectEqual(null, try reader.update(std.testing.io));
    simulator.tapNext();
    try std.testing.expectEqual(Change.arrived, (try reader.update(std.testing.io)).?);
    try std.testing.expectEqual(null, try reader.update(std.testing.io));
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectEqual(180, (try reader.read(&out)).len);
    try reader.writePage(4, .{ 1, 2, 3, 4 });
    try std.testing.expectEqual(1, simulator.images[0].memory[16]);
    try std.testing.expectError(error.OutOfRange, reader.writePage(45, .{ 1, 2, 3, 4 }));
    simulator.tapNext();
    try std.testing.expectEqual(Change.arrived, (try reader.update(std.testing.io)).?);
    try std.testing.expectError(error.Unreadable, reader.read(&out));
    simulator.tapNext();
    try std.testing.expectEqual(Change.left, (try reader.update(std.testing.io)).?);
    try std.testing.expectError(error.TagLost, reader.read(&out));
    try std.testing.expectError(error.TagLost, reader.writePage(4, .{ 1, 2, 3, 4 }));
}

test "a card is presented until it is stopped, and a phone's read is reported once" {
    var simulator: Simulator = .{};
    const reader: Reader = .{ .simulated = &simulator };
    simulator.phoneRead(.read_complete); // nothing presented: nothing to read
    try std.testing.expectEqual(null, reader.cardEvent());
    try reader.startCard(std.testing.io, "hello");
    try std.testing.expectEqualStrings("hello", simulator.card().?);
    simulator.phoneRead(.read_partial);
    try std.testing.expectEqual(CardEvent.read_partial, reader.cardEvent().?);
    try std.testing.expectEqual(null, reader.cardEvent());
    reader.stopCard();
    try std.testing.expectEqual(null, simulator.card());
}

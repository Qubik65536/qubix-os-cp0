//! Where tags come from: a simulated reader with tag images from files, or the NFC chip of the
//! CC1101 cap. The screen asks the reader for taps, reads and writes pages, and presents a
//! message as a temporary card.
//!
//! A tag image is a text file of hexadecimal bytes, four to a line for the four bytes of a
//! page, with # for comments. The simulator loads every *.tag file of its folder. A tag is
//! tapped by the t key, which puts the next image on the reader, or by writing an image's name
//! into the file "field" of the folder; an empty or missing "field" takes it away. Writes change
//! the image in memory only, so the files stay as they are.

const std = @import("std");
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
    name_buffer: [64]u8 = undefined,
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

/// The reader of the emulator and the tests.
pub const Simulator = struct {
    images: [max_tags]Image = undefined,
    count: usize = 0,
    present: ?usize = null,
    /// Counts taps and removals, so that the reader reports each once.
    generation: u32 = 0,
    reported: u32 = 0,
    folder: []const u8 = "",
    field_buffer: [64]u8 = undefined,
    field_len: usize = 0,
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

    fn loadFile(self: *Simulator, io: std.Io, folder: std.Io.Dir, file_name: []const u8) ?usize {
        const text = folder.readFile(io, file_name, &file_text) catch return null;
        var memory: [type2.max_bytes]u8 = undefined;
        const length = parseImage(text, &memory) orelse 0;
        return self.add(file_name, memory[0..length]);
    }

    /// Loads the tag images of a folder, in the order of their names.
    pub fn load(self: *Simulator, io: std.Io, path: []const u8) void {
        self.folder = path;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
        defer folder.close(io);
        var names: [max_tags][64]u8 = undefined;
        var lengths: [max_tags]usize = undefined;
        var count: usize = 0;
        var entries = folder.iterate();
        while (entries.next(io) catch null) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".tag") or entry.name.len > 64 or count == max_tags) continue;
            @memcpy(names[count][0..entry.name.len], entry.name);
            lengths[count] = entry.name.len;
            count += 1;
        }
        // Sorted by hand: few names, and no allocator.
        for (1..count) |end| {
            var index = end;
            while (index > 0 and std.mem.lessThan(u8, names[index][0..lengths[index]], names[index - 1][0..lengths[index - 1]])) : (index -= 1) {
                std.mem.swap([64]u8, &names[index], &names[index - 1]);
                std.mem.swap(usize, &lengths[index], &lengths[index - 1]);
            }
        }
        for (0..count) |index| _ = self.loadFile(io, folder, names[index][0..lengths[index]]);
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

    /// A phone reads the card that is presented, to its end or not.
    pub fn phoneRead(self: *Simulator, complete: bool) void {
        if (self.card_len != null) self.card_event = if (complete) .read_complete else .read_partial;
    }

    pub fn card(self: *const Simulator) ?[]const u8 {
        return self.card_buffer[0 .. self.card_len orelse return null];
    }

    /// Taps the tag named in the folder's "field" file when that file changes.
    fn watchField(self: *Simulator, io: std.Io) void {
        if (self.folder.len == 0) return;
        var folder = std.Io.Dir.cwd().openDir(io, self.folder, .{}) catch return;
        defer folder.close(io);
        var buffer: [64]u8 = undefined;
        const text = folder.readFile(io, field_file, &buffer) catch "";
        const wanted = std.mem.trim(u8, text, " \t\r\n");
        if (std.mem.eql(u8, wanted, self.field_buffer[0..self.field_len])) return;
        @memcpy(self.field_buffer[0..wanted.len], wanted);
        self.field_len = wanted.len;
        if (wanted.len == 0) return self.remove();
        const index = self.find(wanted) orelse self.loadFile(io, folder, wanted) orelse return;
        self.remove();
        self.tap(index);
    }
};

// Too large for the stack.
var file_text: [max_file]u8 = undefined;

pub const Reader = union(enum) {
    none,
    simulated: *Simulator,
    device: *st25r3916.Device,

    /// A tag that arrived or left since the last call.
    pub fn update(self: Reader, io: std.Io) ?Change {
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
                if (simulator.garble_writes) image.memory[page * type2.page_size] ^= 0xFF;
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

test "taps and removals are reported once each" {
    var simulator: Simulator = .{};
    var memory: [type2.max_bytes]u8 = undefined;
    _ = simulator.add("a.tag", type2.blank(.ntag213, .{ 4, 0, 0, 0, 0, 0, 1 }, &memory));
    _ = simulator.add("b.tag", "");
    const reader: Reader = .{ .simulated = &simulator };
    try std.testing.expectEqual(null, reader.update(std.testing.io));
    simulator.tapNext();
    try std.testing.expectEqual(Change.arrived, reader.update(std.testing.io).?);
    try std.testing.expectEqual(null, reader.update(std.testing.io));
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectEqual(180, (try reader.read(&out)).len);
    try reader.writePage(4, .{ 1, 2, 3, 4 });
    try std.testing.expectEqual(1, simulator.images[0].memory[16]);
    try std.testing.expectError(error.OutOfRange, reader.writePage(45, .{ 1, 2, 3, 4 }));
    simulator.tapNext();
    try std.testing.expectEqual(Change.arrived, reader.update(std.testing.io).?);
    try std.testing.expectError(error.Unreadable, reader.read(&out));
    simulator.tapNext();
    try std.testing.expectEqual(Change.left, reader.update(std.testing.io).?);
    try std.testing.expectError(error.TagLost, reader.read(&out));
    try std.testing.expectError(error.TagLost, reader.writePage(4, .{ 1, 2, 3, 4 }));
}

test "a card is presented until it is stopped, and a phone's read is reported once" {
    var simulator: Simulator = .{};
    const reader: Reader = .{ .simulated = &simulator };
    simulator.phoneRead(true); // nothing presented: nothing to read
    try std.testing.expectEqual(null, reader.cardEvent());
    try reader.startCard(std.testing.io, "hello");
    try std.testing.expectEqualStrings("hello", simulator.card().?);
    simulator.phoneRead(false);
    try std.testing.expectEqual(CardEvent.read_partial, reader.cardEvent().?);
    try std.testing.expectEqual(null, reader.cardEvent());
    reader.stopCard();
    try std.testing.expectEqual(null, simulator.card());
}

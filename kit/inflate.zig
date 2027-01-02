//! Unpacks zlib data, for the rows of a PNG: RFC 1950 around RFC 1951. Zig has an unpacker too, which takes the device twice as long for a
//! photo, and a photo is what somebody waits for. The data is untrusted input: every length and distance is checked before it is used, and
//! no more is unpacked than somebody reads.

const std = @import("std");

/// How far back a repeat may reach.
const history = 32 * 1024;
/// The longest repeat.
const max_repeat = 258;
const max_code_bits = 15;
const max_symbols = 288;

/// What a code stands for.
const Entry = packed struct(u32) {
    /// The bits of the code. 0 where no code of the table begins like this.
    bits: u8 = 0,
    kind: enum(u4) { literal, repeat, end, long, invalid } = .invalid,
    /// How many bits follow that are added to the value.
    extra: u4 = 0,
    /// A byte, a length or a distance.
    value: u16 = 0,
};

fn plain(symbol: u16) Entry {
    return .{ .kind = .literal, .value = symbol };
}

/// Lengths of a repeat: 257 to 285 are codes for 3 to 258 bytes.
fn literalOrLength(symbol: u16) Entry {
    if (symbol < 256) return plain(symbol);
    if (symbol == 256) return .{ .kind = .end };
    if (symbol == 285) return .{ .kind = .repeat, .value = max_repeat };
    if (symbol > 285) return .{};
    const index = symbol - 257;
    const extra: u4 = @intCast(if (index < 8) 0 else index / 4 - 1);
    return .{ .kind = .repeat, .extra = extra, .value = if (index < 8) index + 3 else ((4 + index % 4) << extra) + 3 };
}

/// How far back a repeat begins: 1 to 32768 bytes.
fn distance(symbol: u16) Entry {
    if (symbol > 29) return .{};
    const extra: u4 = @intCast(if (symbol < 4) 0 else symbol / 2 - 1);
    return .{ .kind = .repeat, .extra = extra, .value = if (symbol < 4) symbol + 1 else ((2 + symbol % 2) << extra) + 1 };
}

/// The codes of a block. The next `index_bits` bits of the data find most of them at once, and the few longer ones are read bit by bit.
fn Table(comptime index_bits: u4, comptime meaning: fn (u16) Entry) type {
    return struct {
        const Self = @This();

        entries: [1 << index_bits]Entry = undefined,
        /// How many codes have each length, and the symbols in the order of their codes.
        counts: [max_code_bits + 1]u16 = undefined,
        symbols: [max_symbols]u16 = undefined,

        /// Makes the codes from their lengths. Like zlib it refuses a set that is too large, and one with codes left over, unless there is
        /// at most one code and that has 1 bit.
        fn build(self: *Self, lengths: []const u8) error{BadData}!void {
            self.counts = @splat(0);
            for (lengths) |length| self.counts[length] += 1;
            const used = lengths.len - self.counts[0];
            self.counts[0] = 0;
            var left: i32 = 1;
            var starts: [max_code_bits + 2]u16 = @splat(0);
            for (1..max_code_bits + 1) |length| {
                left = left * 2 - self.counts[length];
                if (left < 0) return error.BadData;
                starts[length + 1] = starts[length] + self.counts[length];
            }
            if (left > 0 and !(used == 0 or (used == 1 and self.counts[1] == 1))) return error.BadData;
            for (lengths, 0..) |length, symbol| if (length != 0) {
                self.symbols[starts[length]] = @intCast(symbol);
                starts[length] += 1;
            };

            self.entries = @splat(.{});
            var code: u16 = 0;
            var next: usize = 0;
            for (1..max_code_bits + 1) |length| {
                for (self.symbols[next..][0..self.counts[length]]) |symbol| {
                    // A code comes with its highest bit first, and everything else with its lowest.
                    const reversed = @bitReverse(code) >> @intCast(16 - length);
                    if (length <= index_bits) {
                        var entry = meaning(symbol);
                        entry.bits = @intCast(length);
                        var at: usize = reversed;
                        while (at < self.entries.len) : (at += @as(usize, 1) << @intCast(length)) self.entries[at] = entry;
                    } else self.entries[reversed % self.entries.len] = .{ .kind = .long };
                    code += 1;
                }
                next += self.counts[length];
                code <<= 1;
            }
        }

        /// The code at the start of these bits.
        inline fn find(self: *const Self, bits: u64) Entry {
            const entry = self.entries[@as(@Int(.unsigned, index_bits), @truncate(bits))];
            return if (entry.kind == .long) self.findLong(bits) else entry;
        }

        fn findLong(self: *const Self, bits: u64) Entry {
            var code: u32 = 0;
            var first: u32 = 0;
            var index: u32 = 0;
            for (1..max_code_bits + 1) |length| {
                code |= @intCast(bits >> @intCast(length - 1) & 1);
                const count = self.counts[length];
                if (code < first + count) {
                    var entry = meaning(self.symbols[index + code - first]);
                    entry.bits = @intCast(length);
                    return entry;
                }
                index += count;
                first = (first + count) << 1;
                code <<= 1;
            }
            return .{};
        }
    };
}

/// `Source` gives the data in pieces: `source.next()` returns the next one, or null after the last. A piece must stay as it is until the
/// one after it. Too large for the stack.
pub fn Inflate(comptime Source: type) type {
    return struct {
        const Self = @This();

        source: Source,
        input: []const u8 = "",
        /// Bits that were taken from the input and not used yet, and how many. The lowest comes first.
        bits: u64 = 0,
        count: u32 = 0,
        state: enum { header, block, stored, codes, done } = .header,
        is_last: bool = false,
        /// What is left of a block that isn't compressed.
        stored: usize = 0,
        /// What was unpacked: first what a repeat may reach back to, then what nobody has read yet.
        buffer: [3 * history]u8 = undefined,
        read_to: usize = 0,
        filled: usize = 0,
        sum: std.hash.Adler32 = .{},
        literals: Table(10, literalOrLength) = undefined,
        distances: Table(8, distance) = undefined,

        /// Starts over with other data. The large fields keep their bytes.
        pub fn start(self: *Self, source: Source) void {
            self.source = source;
            self.input = "";
            self.bits = 0;
            self.count = 0;
            self.state = .header;
            self.is_last = false;
            self.stored = 0;
            self.read_to = 0;
            self.filled = 0;
            self.sum = .{};
        }

        /// Takes as many bits as there is room for, at least 56 but at the end of the data.
        inline fn refill(self: *Self) !void {
            if (self.input.len >= 8) {
                self.bits |= std.mem.readInt(u64, self.input[0..8], .little) << @intCast(self.count);
                const taken = (63 - self.count) / 8;
                self.input = self.input[taken..];
                self.count += taken * 8;
                // Above the count there may be a part of the next byte, which comes again.
                return;
            }
            return self.refillSlowly();
        }

        fn refillSlowly(self: *Self) !void {
            // What may be above the count would be added to the next piece.
            self.bits &= (@as(u64, 1) << @intCast(self.count)) - 1;
            while (self.count <= 55) {
                if (self.input.len == 0) {
                    self.input = try self.source.next() orelse return;
                    continue;
                }
                self.bits |= @as(u64, self.input[0]) << @intCast(self.count);
                self.input = self.input[1..];
                self.count += 8;
            }
        }

        inline fn skip(self: *Self, count: u32) error{BadData}!void {
            if (count > self.count) return error.BadData;
            self.bits >>= @intCast(count);
            self.count -= count;
        }

        inline fn take(self: *Self, count: u4) error{BadData}!u16 {
            const value: u16 = @intCast(self.bits & ((@as(u64, 1) << count) - 1));
            try self.skip(count);
            return value;
        }

        fn readHeader(self: *Self) !void {
            try self.refill();
            const method = try self.take(8);
            const flags = try self.take(8);
            // Deflate with at most 32 KB of history, and no dictionary that both sides would have to know.
            if (method & 15 != 8 or method >> 4 > 7 or (method * 256 + flags) % 31 != 0 or flags & 32 != 0) return error.BadData;
        }

        fn readBlock(self: *Self) !void {
            try self.refill();
            self.is_last = try self.take(1) == 1;
            switch (try self.take(2)) {
                0 => {
                    try self.skip(self.count % 8);
                    try self.refill();
                    const length = try self.take(8) | try self.take(8) << 8;
                    const inverse = try self.take(8) | try self.take(8) << 8;
                    if (length != ~inverse) return error.BadData;
                    self.stored = length;
                    self.state = .stored;
                },
                1 => {
                    var lengths: [max_symbols]u8 = undefined;
                    for (&lengths, 0..) |*length, symbol| length.* = if (symbol < 144) 8 else if (symbol < 256) 9 else if (symbol < 280) 7 else 8;
                    try self.literals.build(&lengths);
                    try self.distances.build(&@as([32]u8, @splat(5)));
                    self.state = .codes;
                },
                2 => {
                    try self.readCodes();
                    self.state = .codes;
                },
                else => return error.BadData,
            }
        }

        /// The lengths of a block's own codes, which are packed with codes themselves.
        fn readCodes(self: *Self) !void {
            const literal_count = @as(usize, try self.take(5)) + 257;
            const distance_count = @as(usize, try self.take(5)) + 1;
            const length_count = @as(usize, try self.take(4)) + 4;
            if (literal_count > 286 or distance_count > 30) return error.BadData;
            const order = [19]u8{ 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
            var lengths: [286 + 30]u8 = @splat(0);
            for (order[0..length_count]) |symbol| {
                try self.refill();
                lengths[symbol] = @intCast(try self.take(3));
            }
            var packing: Table(7, plain) = undefined;
            try packing.build(lengths[0..order.len]);
            const total = literal_count + distance_count;
            var at: usize = 0;
            while (at < total) {
                try self.refill();
                const entry = packing.find(self.bits);
                if (entry.kind != .literal) return error.BadData;
                try self.skip(entry.bits);
                if (entry.value < 16) {
                    lengths[at] = @intCast(entry.value);
                    at += 1;
                    continue;
                }
                if (entry.value == 16 and at == 0) return error.BadData;
                const length = if (entry.value == 16) lengths[at - 1] else 0;
                const times = switch (entry.value) {
                    16 => 3 + try self.take(2),
                    17 => 3 + try self.take(3),
                    else => 11 + try self.take(7),
                };
                if (at + times > total) return error.BadData;
                @memset(lengths[at..][0..times], length);
                at += times;
            }
            // Without a code for its end a block would never end.
            if (lengths[256] == 0) return error.BadData;
            try self.literals.build(lengths[0..literal_count]);
            try self.distances.build(lengths[literal_count..total]);
        }

        /// Unpacks codes until the block ends or the buffer has only room for one more repeat.
        fn unpackCodes(self: *Self) !void {
            while (self.filled <= self.buffer.len - max_repeat) {
                // The longest code of a length with its bits, and that of a distance.
                if (self.count < 48) try self.refill();
                const entry = self.literals.find(self.bits);
                try self.skip(entry.bits);
                switch (entry.kind) {
                    .literal => {
                        self.buffer[self.filled] = @intCast(entry.value);
                        self.filled += 1;
                    },
                    .repeat => {
                        const length = entry.value + try self.take(entry.extra);
                        const back = self.distances.find(self.bits);
                        try self.skip(back.bits);
                        if (back.kind != .repeat) return error.BadData;
                        const far = @as(usize, back.value) + try self.take(back.extra);
                        if (far > self.filled) return error.BadData;
                        const to = self.buffer[self.filled..][0..length];
                        const from = self.buffer[self.filled - far ..][0..length];
                        // Nearer than its length, it repeats what it has just written.
                        if (far >= length) @memcpy(to, from) else for (to, from) |*byte, earlier| {
                            byte.* = earlier;
                        }
                        self.filled += length;
                    },
                    .end => {
                        self.state = if (self.is_last) .done else .block;
                        return;
                    },
                    .long, .invalid => return error.BadData,
                }
            }
        }

        fn unpackStored(self: *Self) !void {
            // Whole bytes wait among the bits.
            while (self.stored > 0 and self.count > 0 and self.filled < self.buffer.len) : (self.stored -= 1) {
                self.buffer[self.filled] = @intCast(try self.take(8));
                self.filled += 1;
            }
            if (self.count == 0) self.bits = 0;
            while (self.stored > 0 and self.filled < self.buffer.len) {
                if (self.input.len == 0) {
                    self.input = try self.source.next() orelse return error.BadData;
                    continue;
                }
                const length = @min(self.stored, self.input.len, self.buffer.len - self.filled);
                @memcpy(self.buffer[self.filled..][0..length], self.input[0..length]);
                self.input = self.input[length..];
                self.filled += length;
                self.stored -= length;
            }
            if (self.stored == 0) self.state = if (self.is_last) .done else .block;
        }

        /// Unpacks some more into the buffer, all of which was read. Nothing more comes once the state is done.
        fn fill(self: *Self) !void {
            if (self.filled > history) {
                std.mem.copyForwards(u8, self.buffer[0..history], self.buffer[self.filled - history .. self.filled]);
                self.filled = history;
            }
            self.read_to = self.filled;
            while (self.filled == self.read_to) switch (self.state) {
                .header => {
                    try self.readHeader();
                    self.state = .block;
                },
                .block => try self.readBlock(),
                .stored => try self.unpackStored(),
                .codes => try self.unpackCodes(),
                .done => return,
            };
            self.sum.update(self.buffer[self.read_to..self.filled]);
        }

        /// Fills `out` with the next bytes. Data that ends before that is broken.
        pub fn read(self: *Self, out: []u8) !void {
            var at: usize = 0;
            while (true) {
                const length = @min(out.len - at, self.filled - self.read_to);
                @memcpy(out[at..][0..length], self.buffer[self.read_to..][0..length]);
                self.read_to += length;
                at += length;
                if (at == out.len) return;
                try self.fill();
                if (self.filled == self.read_to) return error.BadData;
            }
        }

        /// After the last byte was read: the data must end here too, and its checksum match.
        pub fn finish(self: *Self) !void {
            if (self.filled == self.read_to) try self.fill();
            if (self.filled != self.read_to) return error.BadData;
            try self.skip(self.count % 8);
            try self.refill();
            var sum: u32 = 0;
            for (0..4) |_| sum = sum << 8 | try self.take(8);
            if (sum != self.sum.adler) return error.BadChecksum;
        }
    };
}

/// Data in pieces of a fixed size, for the tests.
const Pieces = struct {
    bytes: []const u8,
    size: usize,

    pub fn next(self: *Pieces) error{}!?[]const u8 {
        if (self.bytes.len == 0) return null;
        const length = @min(self.size, self.bytes.len);
        defer self.bytes = self.bytes[length..];
        return self.bytes[0..length];
    }
};

const flate = std.compress.flate;

// Too large for the stack.
var test_inflate: Inflate(Pieces) = undefined;
var test_window: [flate.max_window_len]u8 = undefined;
var test_packed: [512 * 1024]u8 = undefined;
var test_out: [300 * 1024]u8 = undefined;
var test_data: [300 * 1024]u8 = undefined;

fn pack(data: []const u8, options: flate.Compress.Options) ![]u8 {
    var writer: std.Io.Writer = .fixed(&test_packed);
    var compress: flate.Compress = try .init(&writer, &test_window, .zlib, options);
    try compress.writer.writeAll(data);
    try compress.finish();
    return writer.buffered();
}

/// Reads in pieces of `size`, as the rows of a picture.
fn unpack(data: []const u8, piece: usize, out: []u8, size: usize) !void {
    test_inflate.start(.{ .bytes = data, .size = piece });
    var at: usize = 0;
    while (at < out.len) {
        const length = @min(size, out.len - at);
        try test_inflate.read(out[at..][0..length]);
        at += length;
    }
    try test_inflate.finish();
}

/// Data of some kind: one byte, a pattern, text of few letters, noise, or a slope as in a photo.
fn makeData(random: std.Random, out: []u8) void {
    const kind = random.uintLessThan(u8, 5);
    for (out, 0..) |*byte, index| byte.* = switch (kind) {
        0 => 7,
        1 => @intCast(index % 37),
        2 => "qubix "[random.uintLessThan(usize, 6)],
        3 => random.int(u8),
        else => @intCast((index / 900 + random.uintLessThan(usize, 5)) % 256),
    };
}

test "what Zig packs comes back, at every level and in pieces of any size" {
    var prng: std.Random.DefaultPrng = .init(0x1951);
    const random = prng.random();
    for ([_]flate.Compress.Options{ .fastest, .default, .best }) |options| for (0..12) |_| {
        const data = test_data[0..random.uintAtMost(usize, if (random.boolean()) 2000 else test_data.len)];
        makeData(random, data);
        const bytes = try pack(data, options);
        for ([_]usize{ 1, 7, 8, 9, 5000, bytes.len }) |piece| {
            try unpack(bytes, piece, test_out[0..data.len], random.intRangeAtMost(usize, 1, 70_000));
            try std.testing.expectEqualSlices(u8, data, test_out[0..data.len]);
        }
    };
}

test "blocks that aren't compressed come back, also a long one" {
    var prng: std.Random.DefaultPrng = .init(0x1950);
    prng.random().bytes(&test_data);
    var writer: std.Io.Writer = .fixed(&test_packed);
    try writer.writeAll(&.{ 0x78, 0x01 });
    var at: usize = 0;
    while (at < 200_000) {
        const length: u16 = @intCast(@min(65_535, 200_000 - at));
        try writer.writeByte(if (at + length == 200_000) 1 else 0);
        try writer.writeInt(u16, length, .little);
        try writer.writeInt(u16, ~length, .little);
        try writer.writeAll(test_data[at..][0..length]);
        at += length;
    }
    try writer.writeInt(u32, std.hash.Adler32.hash(test_data[0..200_000]), .big);
    for ([_]usize{ 3, 64, 200_100 }) |piece| {
        try unpack(writer.buffered(), piece, test_out[0..200_000], 4921);
        try std.testing.expectEqualSlices(u8, test_data[0..200_000], test_out[0..200_000]);
    }
}

test "more or less data than was read, and a wrong checksum, are refused" {
    makeData(@constCast(&std.Random.DefaultPrng.init(3)).random(), test_data[0..1000]);
    const bytes = try pack(test_data[0..1000], .default);
    try unpack(bytes, 100, test_out[0..1000], 1000);
    try std.testing.expectError(error.BadData, unpack(bytes, 100, test_out[0..999], 1000));
    try std.testing.expectError(error.BadData, unpack(bytes, 100, test_out[0..1001], 1000));
    for (0..bytes.len) |length| try std.testing.expectError(error.BadData, unpack(bytes[0..length], 100, test_out[0..1000], 1000));
    bytes[bytes.len - 1] ^= 1;
    try std.testing.expectError(error.BadChecksum, unpack(bytes, 100, test_out[0..1000], 1000));
}

/// What Zig's own unpacker makes of the data, or null when it refuses it.
fn reference(data: []const u8, out: []u8) ?[]const u8 {
    var input: std.Io.Reader = .fixed(data);
    var other: flate.Decompress = .init(&input, .zlib, &test_window);
    other.reader.readSliceAll(out) catch return null;
    if (other.reader.takeByte()) |_| return null else |err| if (err != error.EndOfStream) return null;
    return if (other.container_metadata.zlib.adler == std.hash.Adler32.hash(out)) out else null;
}

test "broken data never breaks it, and what it takes is what Zig takes" {
    var prng: std.Random.DefaultPrng = .init(0xb10c);
    const random = prng.random();
    var other: [3000]u8 = undefined;
    var taken: usize = 0;
    for (0..4000) |_| {
        const data = test_data[0..random.uintAtMost(usize, other.len)];
        makeData(random, data);
        const bytes = try pack(data, if (random.boolean()) .fastest else .default);
        for (0..random.uintAtMost(usize, 3)) |_| bytes[random.uintLessThan(usize, bytes.len)] ^= @as(u8, 1) << random.int(u3);
        const out = test_out[0..data.len];
        unpack(bytes, random.intRangeAtMost(usize, 1, 600), out, 1000) catch continue;
        taken += 1;
        try std.testing.expectEqualSlices(u8, reference(bytes, other[0..data.len]) orelse return error.ZigRefusesIt, out);
    }
    try std.testing.expect(taken > 900);
}

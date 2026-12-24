//! NFC Forum Type 2 tag memory, as on NTAG213, 215 and 216: pages of four bytes, the tag ID
//! and lock bytes in pages 0 to 2, the capability container (CC) in page 3, then the data area
//! from page 4. The data area holds TLV blocks (type, length, value); the NDEF message is in
//! the block of type 3.

const std = @import("std");

pub const page_size = 4;
/// NTAG216, the largest of the three.
pub const max_pages = 231;
pub const max_bytes = max_pages * page_size;
const data_start = 4 * page_size;
const cc_magic = 0xE1;

const tlv_null = 0x00;
/// Where the lock bits are, and which memory is reserved. The maker writes them.
const tlv_lock_control = 0x01;
const tlv_memory_control = 0x02;
const tlv_ndef = 0x03;
const tlv_terminator = 0xFE;

pub const Chip = enum {
    ntag213,
    ntag215,
    ntag216,
    /// Another Type 2 tag, sized by its CC.
    other,

    pub fn name(self: Chip) []const u8 {
        return switch (self) {
            .ntag213 => "NTAG213",
            .ntag215 => "NTAG215",
            .ntag216 => "NTAG216",
            .other => "Type 2 Tag",
        };
    }

    /// The page with the dynamic lock bits, and how many pages each bit locks.
    fn dynamicLock(self: Chip) ?struct { page: usize, pages_per_bit: usize } {
        return switch (self) {
            .ntag213 => .{ .page = 40, .pages_per_bit = 2 },
            .ntag215 => .{ .page = 130, .pages_per_bit = 16 },
            .ntag216 => .{ .page = 226, .pages_per_bit = 16 },
            .other => null,
        };
    }
};

/// The data area of each chip in bytes, as its CC states it: 18, 62 and 109 times 8. The CC
/// counts in steps of 8 bytes, so NTAG215 and 216 state a little less than their 504 and 888.
pub fn chipOf(data_size: usize) Chip {
    return switch (data_size) {
        144 => .ntag213,
        496 => .ntag215,
        872 => .ntag216,
        else => .other,
    };
}

/// How many pages a reader needs of a tag, from its first four: up to the end of the data area,
/// and the page of the lock bits after it. Only the first four of a tag that isn't formatted.
pub fn usedPages(first: *const [16]u8) usize {
    if (first[12] != cc_magic) return 4;
    const data_size = @as(usize, first[14]) * 8;
    if (chipOf(data_size).dynamicLock()) |lock| return lock.page + 1;
    return @min((data_start + data_size) / page_size, max_pages);
}

pub const Ndef = struct {
    /// Where the TLV block starts, from the start of the data area.
    tlv: usize,
    /// Two bytes for a length under 255, four for a longer one.
    header: usize,
    length: usize,
};

pub const Layout = struct {
    uid: [7]u8,
    chip: Chip,
    /// The bytes of the data area, from the CC, but no more than the image holds.
    data_size: usize,
    read_only: bool,
    ndef: ?Ndef,
    /// Where a new NDEF block goes: after any control blocks before it.
    free_from: usize,
    /// Bytes that are no message and no known block, such as another app's data.
    has_other_data: bool = false,

    /// No message is on it, but other data may be.
    pub fn isEmpty(self: Layout) bool {
        return if (self.ndef) |ndef| ndef.length == 0 else true;
    }

    /// Nothing at all is on it, as far as its data area can be read.
    pub fn isBlank(self: Layout) bool {
        return self.isEmpty() and !self.has_other_data;
    }
};

pub const Error = error{ TooSmall, NotFormatted, BadVersion, Truncated };

/// Whether a lock bit protects a page from writing.
fn pageLocked(memory: []const u8, chip: Chip, page: usize) bool {
    // Static lock bytes 2 and 3 of page 2: bits 3 to 7 of the first lock pages 3 to 7, the
    // bits of the second pages 8 to 15.
    if (page >= 3 and page <= 7) return memory[10] >> @intCast(page) & 1 == 1;
    if (page >= 8 and page <= 15) return memory[11] >> @intCast(page - 8) & 1 == 1;
    const lock = chip.dynamicLock() orelse return false;
    const at = lock.page * page_size;
    if (page < 16 or at + 2 > memory.len) return false;
    const bit = (page - 16) / lock.pages_per_bit;
    if (bit >= 16) return false;
    return memory[at + bit / 8] >> @intCast(bit % 8) & 1 == 1;
}

/// Reads the layout of a tag's memory: its ID, its size, whether it can be written, and where
/// its NDEF message is.
pub fn read(memory: []const u8) Error!Layout {
    if (memory.len < data_start) return error.TooSmall;
    const cc = memory[12..16];
    if (cc[0] != cc_magic) return error.NotFormatted;
    // Version 1.x. A reader must refuse a newer major version.
    if (cc[1] >> 4 != 1) return error.BadVersion;
    const data_size = @min(@as(usize, cc[2]) * 8, memory.len - data_start);
    const chip = chipOf(@as(usize, cc[2]) * 8);
    var layout: Layout = .{
        .uid = .{ memory[0], memory[1], memory[2], memory[4], memory[5], memory[6], memory[7] },
        .chip = chip,
        .data_size = data_size,
        .read_only = cc[3] & 0x0F != 0,
        .ndef = null,
        .free_from = 0,
    };
    var page: usize = 4;
    while (page < 4 + data_size / page_size) : (page += 1) {
        if (pageLocked(memory, chip, page)) layout.read_only = true;
    }
    const data = memory[data_start..][0..data_size];
    var at: usize = 0;
    while (at < data.len) {
        const kind = data[at];
        if (kind == tlv_null) {
            at += 1;
            continue;
        }
        if (kind == tlv_terminator) {
            at += 1;
            break;
        }
        if (at + 2 > data.len) return error.Truncated;
        var header: usize = 2;
        var length: usize = data[at + 1];
        if (length == 0xFF) {
            if (at + 4 > data.len) return error.Truncated;
            header = 4;
            length = std.mem.readInt(u16, data[at + 2 ..][0..2], .big);
        }
        if (length > data.len - at - header) return error.Truncated;
        if (kind == tlv_ndef) {
            layout.ndef = .{ .tlv = at, .header = header, .length = length };
            layout.free_from = at;
            var rest = data[at + header + length ..];
            if (rest.len > 0 and rest[0] == tlv_terminator) rest = rest[1..];
            if (!std.mem.allEqual(u8, rest, 0)) layout.has_other_data = true;
            return layout;
        }
        if (kind != tlv_lock_control and kind != tlv_memory_control) layout.has_other_data = true;
        at += header + length;
        layout.free_from = at;
    }
    if (!std.mem.allEqual(u8, data[at..], 0)) layout.has_other_data = true;
    return layout;
}

/// The NDEF message of a tag, or nothing for a blank one.
pub fn message(memory: []const u8, layout: Layout) []const u8 {
    const ndef = layout.ndef orelse return "";
    return memory[data_start + ndef.tlv + ndef.header ..][0..ndef.length];
}

/// The longest message that fits in `space` bytes, with its TLV header.
pub fn capacity(space: usize) usize {
    if (space < 2) return 0;
    if (space < 0xFF + 4) return @min(space - 2, 0xFE);
    return @min(space - 4, 0xFFFE);
}

/// The room a layout leaves for a message.
pub fn room(layout: Layout) usize {
    return capacity(layout.data_size - layout.free_from);
}

/// The room for a message on each tag with its data area in full: NTAG216 has the most.
pub const max_message = capacity(872);

/// Pages to write, and in which order. The page with the length comes last, and a message that is
/// there is made empty first. So a write cut short leaves an empty message, never half of one.
pub const Plan = struct {
    pub const Write = struct { page: usize, bytes: [page_size]u8 };

    /// The memory once everything is written.
    image: [max_bytes]u8 = undefined,
    length: usize = 0,
    pages: [max_pages + 1]u8 = undefined,
    count: usize = 0,
    /// The first page to write, when it only makes the message empty.
    clearing: ?[page_size]u8 = null,

    fn pageOf(memory: []const u8, page: usize) [page_size]u8 {
        return memory[page * page_size ..][0..page_size].*;
    }

    pub fn write(self: *const Plan, index: usize) Write {
        const page: usize = self.pages[index];
        return .{ .page = page, .bytes = if (index == 0) self.clearing orelse pageOf(&self.image, page) else pageOf(&self.image, page) };
    }

    /// Takes a write back, the last one first. `before` is the memory as it was. The message
    /// stays empty until the first page has its old length again.
    pub fn undo(self: *const Plan, index: usize, before: []const u8) Write {
        const page: usize = self.pages[index];
        const is_length = index > 0 and index + 1 == self.count;
        return .{ .page = page, .bytes = if (is_length) self.clearing orelse pageOf(before, page) else pageOf(before, page) };
    }

    /// Whether a memory holds nothing but what it had before and pages of this plan.
    pub fn isPartOf(self: *const Plan, memory: []const u8, before: []const u8) bool {
        if (memory.len != before.len or memory.len != self.length) return false;
        for (0..memory.len / page_size) |page| {
            const found = pageOf(memory, page);
            if (std.mem.eql(u8, &found, &pageOf(before, page)) or std.mem.eql(u8, &found, &pageOf(&self.image, page))) continue;
            const clearing = self.clearing orelse return false;
            if (page != self.pages[0] or !std.mem.eql(u8, &found, &clearing)) return false;
        }
        return true;
    }
};

pub const PlanError = error{ ReadOnly, TooLarge };

/// Plans writing a message to a tag that isn't read-only. It takes the place of a message that is
/// there and covers what is behind it: unless the layout isBlank, ask first.
pub fn plan(memory: []const u8, layout: Layout, bytes: []const u8, result: *Plan) PlanError!void {
    if (layout.read_only) return error.ReadOnly;
    if (layout.data_size - layout.free_from < 2 or bytes.len > room(layout)) return error.TooLarge;
    result.length = memory.len;
    @memcpy(result.image[0..memory.len], memory);
    const data = result.image[data_start..][0..layout.data_size];
    const start = layout.free_from;
    const header: usize = if (bytes.len < 0xFF) 2 else 4;
    data[start] = tlv_ndef;
    if (header == 2) {
        data[start + 1] = @intCast(bytes.len);
    } else {
        data[start + 1] = 0xFF;
        std.mem.writeInt(u16, data[start + 2 ..][0..2], @intCast(bytes.len), .big);
    }
    @memcpy(data[start + header ..][0..bytes.len], bytes);
    var end = start + header + bytes.len;
    if (end < data.len) {
        data[end] = tlv_terminator;
        end += 1;
    }
    // Nothing of the old message stays behind the new one. What is behind the old one does.
    if (layout.ndef) |old| {
        var old_end = old.tlv + old.header + old.length;
        if (old_end < data.len and memory[data_start + old_end] == tlv_terminator) old_end += 1;
        if (old_end > end) @memset(data[end..old_end], 0);
    }

    const length_page = 4 + (start + 1) / page_size;
    result.count = 0;
    result.clearing = null;
    // A length that is there, or other data in its place, would count before the message is whole.
    if (memory[data_start + start + 1] != 0) {
        var cleared = Plan.pageOf(memory, length_page);
        cleared[(start + 1) % page_size] = 0;
        result.clearing = cleared;
        result.pages[0] = @intCast(length_page);
        result.count = 1;
    }
    for (4..4 + layout.data_size / page_size) |page| {
        if (page == length_page) continue;
        if (std.mem.eql(u8, &Plan.pageOf(&result.image, page), &Plan.pageOf(memory, page))) continue;
        result.pages[result.count] = @intCast(page);
        result.count += 1;
    }
    result.pages[result.count] = @intCast(length_page);
    result.count += 1;
}

/// A blank NTAG of each size, as it leaves the factory: CC set, an empty NDEF block.
pub fn blank(chip: Chip, uid: [7]u8, out: []u8) []u8 {
    const pages: usize = switch (chip) {
        .ntag213 => 45,
        .ntag215 => 135,
        .ntag216, .other => 231,
    };
    const size_byte: u8 = switch (chip) {
        .ntag213 => 0x12,
        .ntag215 => 0x3E,
        .ntag216, .other => 0x6D,
    };
    const memory = out[0 .. pages * page_size];
    @memset(memory, 0);
    // The check bytes of the ID: 0x88 is the cascade tag, as in ISO/IEC 14443-3.
    memory[0] = uid[0];
    memory[1] = uid[1];
    memory[2] = uid[2];
    memory[3] = 0x88 ^ uid[0] ^ uid[1] ^ uid[2];
    @memcpy(memory[4..8], uid[3..7]);
    memory[8] = uid[3] ^ uid[4] ^ uid[5] ^ uid[6];
    memory[12] = cc_magic;
    memory[13] = 0x10;
    memory[14] = size_byte;
    memory[16] = tlv_ndef;
    memory[18] = tlv_terminator;
    return memory;
}

const test_uid = [7]u8{ 0x04, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
var test_memory: [max_bytes]u8 = undefined;
var test_plan: Plan = .{};

fn put(memory: []u8, write: Plan.Write) void {
    memory[write.page * page_size ..][0..page_size].* = write.bytes;
}

fn applyPages(memory: []u8, result: *const Plan, count: usize) void {
    for (0..count) |index| put(memory, result.write(index));
}

test "blank tags of every size have their capacity" {
    for ([_]struct { Chip, usize }{ .{ .ntag213, 144 }, .{ .ntag215, 496 }, .{ .ntag216, 872 } }) |case| {
        const memory = blank(case[0], test_uid, &test_memory);
        const layout = try read(memory);
        try std.testing.expectEqual(case[0], layout.chip);
        try std.testing.expectEqual(case[1], layout.data_size);
        try std.testing.expect(layout.isBlank() and !layout.read_only);
        try std.testing.expectEqualSlices(u8, &test_uid, &layout.uid);
        try std.testing.expectEqual(0, message(memory, layout).len);
    }
    try std.testing.expectEqual(142, room(try read(blank(.ntag213, test_uid, &test_memory))));
    try std.testing.expectEqual(868, room(try read(blank(.ntag216, test_uid, &test_memory))));
}

test "a message is written, short and long, and read back" {
    for ([_]usize{ 1, 37, 142, 254, 255, 492 }) |size| {
        const memory = blank(if (size > 142) .ntag215 else .ntag213, test_uid, &test_memory);
        var bytes: [500]u8 = undefined;
        for (bytes[0..size], 0..) |*byte, index| byte.* = @truncate(index * 7 + 1);
        try plan(memory, try read(memory), bytes[0..size], &test_plan);
        applyPages(memory, &test_plan, test_plan.count);
        try std.testing.expectEqualSlices(u8, test_plan.image[0..memory.len], memory);
        const layout = try read(memory);
        try std.testing.expectEqualSlices(u8, bytes[0..size], message(memory, layout));
        try std.testing.expect(!layout.isBlank());
        // Never the ID, lock bytes or CC.
        for (test_plan.pages[0..test_plan.count]) |page| try std.testing.expect(page >= 4);
    }
}

test "only a data area that is known to be empty counts as blank" {
    for ([_]struct { []const u8, bool }{
        .{ &.{ 0x03, 0x00, 0xFE }, true },
        .{ &.{ 0x00, 0x00, 0x03, 0x00 }, true },
        .{ &.{}, true },
        // As the maker ships an NTAG213: a lock control block first.
        .{ &.{ 0x01, 0x03, 0xA0, 0x0C, 0x34, 0x03, 0x00, 0xFE }, true },
        // Data of its own kind, before or after the empty message, or behind the end.
        .{ &.{ 0xFD, 0x02, 0xAB, 0xCD, 0x03, 0x00, 0xFE }, false },
        .{ &.{ 0x03, 0x00, 0xFD, 0x02, 0xAB, 0xCD, 0xFE }, false },
        .{ &.{ 0x03, 0x00, 0xFE, 0x00, 0x00, 0x00, 0xAB }, false },
        .{ &.{ 0xFD, 0x02, 0xAB, 0xCD, 0xFE }, false },
    }) |case| {
        const memory = blank(.ntag213, test_uid, &test_memory);
        @memset(memory[16..24], 0);
        @memcpy(memory[16..][0..case[0].len], case[0]);
        const layout = try read(memory);
        try std.testing.expect(layout.isEmpty());
        try std.testing.expectEqual(case[1], layout.isBlank());
    }
}

test "a write cut short leaves an empty message, never half of one, and can be taken back" {
    // An NDEF block at each place in a page, then data behind it.
    for (0..4) |shift| for ([_][]const u8{ "", "An older message, which is a little longer", &@as([300]u8, @splat('x')) }) |old| for ([_]usize{ 1, 20, 254, 300 }) |size| {
        var before_buffer: [max_bytes]u8 = undefined;
        const before = blank(.ntag215, test_uid, &before_buffer);
        @memset(before[16..24], 0);
        before[16 + shift] = tlv_ndef;
        if (old.len > 0) {
            try plan(before, try read(before), old, &test_plan);
            applyPages(before, &test_plan, test_plan.count);
        }
        before[500] = 0xAB;
        var bytes: [300]u8 = undefined;
        @memset(&bytes, 'y');
        try plan(before, try read(before), bytes[0..size], &test_plan);
        try std.testing.expectEqual(old.len > 0, test_plan.clearing != null);
        const memory = test_memory[0..before.len];
        for (1..test_plan.count + 1) |written| {
            @memcpy(memory, before);
            applyPages(memory, &test_plan, written);
            try std.testing.expect(test_plan.isPartOf(memory, before));
            const is_whole = written == test_plan.count;
            try std.testing.expectEqualStrings(if (is_whole) bytes[0..size] else "", message(memory, try read(memory)));
            // Taken back, the last page first, it is empty until it is as it was.
            var left = written;
            while (left > 0) {
                left -= 1;
                put(memory, test_plan.undo(left, before));
                if (left > 0) try std.testing.expectEqual(0, message(memory, try read(memory)).len);
            }
            try std.testing.expectEqualSlices(u8, before, memory);
        }
        memory[16 + shift + 2] ^= 0xFF;
        try std.testing.expect(!test_plan.isPartOf(memory, before));
    };
}

test "a message takes the place of another, and nothing of the old one stays" {
    const memory = blank(.ntag213, test_uid, &test_memory);
    try plan(memory, try read(memory), "the door code is example", &test_plan);
    applyPages(memory, &test_plan, test_plan.count);
    try plan(memory, try read(memory), "hi", &test_plan);
    applyPages(memory, &test_plan, test_plan.count);
    const layout = try read(memory);
    try std.testing.expectEqualStrings("hi", message(memory, layout));
    try std.testing.expect(!layout.has_other_data);
    try std.testing.expectEqual(null, std.mem.indexOf(u8, memory, "code"));
}

test "read-only and too small tags are refused and stay unchanged" {
    var memory = blank(.ntag213, test_uid, &test_memory);
    var too_long: [143]u8 = undefined;
    try std.testing.expectError(error.TooLarge, plan(memory, try read(memory), &too_long, &test_plan));

    memory[15] = 0x0F; // CC: no writing
    try std.testing.expectError(error.ReadOnly, plan(memory, try read(memory), "x", &test_plan));
    memory = blank(.ntag213, test_uid, &test_memory);
    memory[11] = 0x01; // static lock of page 8
    try std.testing.expect((try read(memory)).read_only);
    memory = blank(.ntag213, test_uid, &test_memory);
    memory[40 * page_size + 1] = 0x08; // dynamic lock of pages 38 and 39
    try std.testing.expect((try read(memory)).read_only);
    memory = blank(.ntag215, test_uid, &test_memory);
    memory[130 * page_size] = 0x01;
    try std.testing.expect((try read(memory)).read_only);
}

test "control blocks before the message are kept, and broken memory is refused" {
    const memory = blank(.ntag213, test_uid, &test_memory);
    // A lock control block of three bytes, then the empty NDEF block.
    @memcpy(memory[16..24], &[_]u8{ 0x01, 0x03, 0xA0, 0x10, 0x44, 0x03, 0x00, 0xFE });
    const layout = try read(memory);
    try std.testing.expectEqual(5, layout.free_from);
    try plan(memory, layout, "hi", &test_plan);
    applyPages(memory, &test_plan, test_plan.count);
    try std.testing.expectEqualSlices(u8, &.{ 0x01, 0x03, 0xA0, 0x10, 0x44 }, memory[16..21]);
    try std.testing.expectEqualStrings("hi", message(memory, try read(memory)));

    try std.testing.expectError(error.TooSmall, read(memory[0..12]));
    memory[12] = 0;
    try std.testing.expectError(error.NotFormatted, read(memory));
    memory[12] = cc_magic;
    memory[13] = 0x20;
    try std.testing.expectError(error.BadVersion, read(memory));
    memory[13] = 0x10;
    @memcpy(memory[16..20], &[_]u8{ 0x03, 0xFF, 0x01, 0x00 });
    try std.testing.expectError(error.Truncated, read(memory));
}

test "random memory is read or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0x7192);
    const random = prng.random();
    var read_count: usize = 0;
    for (0..40_000) |round| {
        const length = random.uintAtMost(usize, 180);
        const memory = test_memory[0..length];
        if (round % 2 == 0) {
            random.bytes(memory);
        } else if (length > 16) {
            // A formatted header and random TLV blocks behind it.
            _ = blank(.ntag213, test_uid, &test_memory);
            random.bytes(test_memory[16..length]);
            test_memory[16] = random.uintLessThan(u8, 5);
        }
        const layout = read(memory) catch continue;
        read_count += 1;
        _ = message(memory, layout);
        plan(memory, layout, "hello", &test_plan) catch continue;
    }
    try std.testing.expect(read_count > 1000);
}

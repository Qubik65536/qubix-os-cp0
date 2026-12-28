//! NFC Forum Type 2 tag memory, as on NTAG213, 215 and 216: pages of four bytes, the tag ID
//! and lock bytes in pages 0 to 2, the capability container (CC) in page 3, then the data area
//! from page 4. The data area holds TLV blocks (type, length, value); the NDEF message is in
//! the block of type 3.
//!
//! A tag may keep lock bytes and reserved bytes in the middle of its data area. Control blocks say
//! where, and the data goes on behind them (sections 2.2 and 2.3 of the Type 2 Tag specification 1.1
//! of the NFC Forum). Such a tag is read, but never written.

const std = @import("std");

pub const page_size = 4;
/// NTAG216, the largest of the three.
pub const max_pages = 231;
pub const max_bytes = max_pages * page_size;
const data_start = 4 * page_size;
/// Lock bytes and reserved bytes are never before page 16.
const control_start = 16 * page_size;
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

/// One bit for each byte of the memory.
const Bytes = std.bit_set.Static(max_bytes);

/// Memory that a control block keeps from the data.
const Area = struct {
    start: usize,
    length: usize,

    /// Reads the value of a control block: a position, a size, and how many bytes the position
    /// counts in. Null for one that the specification doesn't allow.
    fn parse(kind: u8, value: [3]u8) ?Area {
        const bytes_per_page = value[2] & 0x0F;
        if (bytes_per_page == 0) return null;
        // Of a lock block the other half says how much each bit locks.
        if (kind == tlv_lock_control and value[2] >> 4 == 0) return null;
        const start = (@as(usize, value[0] >> 4) << @intCast(bytes_per_page)) + (value[0] & 0x0F);
        if (start < control_start) return null;
        const size: usize = if (value[1] == 0) 256 else value[1];
        return .{ .start = start, .length = if (kind == tlv_lock_control) (size + 7) / 8 else size };
    }
};

/// The bytes of the data area one after another, without those that a control block keeps.
const Walk = struct {
    memory: []const u8,
    skipped: *const Bytes,
    at: usize = data_start,
    /// How much of the data area is still to come.
    left: usize,

    fn next(self: *Walk) ?u8 {
        while (self.at < self.memory.len and self.skipped.isSet(self.at)) self.at += 1;
        if (self.left == 0 or self.at >= self.memory.len) return null;
        defer self.at += 1;
        self.left -= 1;
        return self.memory[self.at];
    }

    /// The length of a block, behind its type.
    fn length(self: *Walk) ?usize {
        const short = self.next() orelse return null;
        if (short != 0xFF) return short;
        const high = self.next() orelse return null;
        return @as(usize, high) << 8 | (self.next() orelse return null);
    }
};

/// Which bytes of the memory hold no data.
const Map = struct {
    skipped: Bytes = .empty,
    /// Every control block says something that the specification allows.
    is_sure: bool = true,

    /// Reads the control blocks. They come before the message.
    fn read(memory: []const u8, data_size: usize) Map {
        var map: Map = .{};
        var walk: Walk = .{ .memory = memory, .skipped = &map.skipped, .left = data_size };
        var is_behind = false;
        while (walk.next()) |kind| {
            if (kind == tlv_null) continue;
            const is_control = kind == tlv_lock_control or kind == tlv_memory_control;
            if (kind == tlv_terminator or (is_behind and !is_control)) break;
            const length = walk.length() orelse break;
            var value: [3]u8 = @splat(0);
            for (0..length) |index| {
                const byte = walk.next() orelse break;
                if (index < value.len) value[index] = byte;
            }
            if (kind == tlv_ndef) is_behind = true;
            if (!is_control) continue;
            const area = if (length == value.len) Area.parse(kind, value) else null;
            // Behind the message it may also be what is left of an older one.
            if (is_behind and area == null) break;
            if (is_behind or area == null or area.?.start < walk.at) {
                map.is_sure = false;
                continue;
            }
            const area_end = @min(area.?.start + area.?.length, max_bytes);
            if (area.?.start < area_end) map.skipped.setRangeValue(.{ .start = area.?.start, .end = area_end }, true);
        }
        return map;
    }

    /// Where the data area ends in the memory. The size in the CC doesn't count the kept bytes.
    fn end(self: *const Map, data_size: usize) usize {
        var at: usize = data_start;
        var left = data_size;
        while (left > 0 and at < max_bytes) : (at += 1) {
            if (!self.skipped.isSet(at)) left -= 1;
        }
        return at;
    }

    /// Whether kept bytes lie between the first and the last one of the data area.
    fn hasGap(self: *const Map, data_size: usize) bool {
        for (data_start..self.end(data_size)) |at| if (self.skipped.isSet(at)) return true;
        return false;
    }
};

/// How many pages a reader needs of a tag, from those it has read so far, at least four: up to the
/// end of the data area, and the page of the lock bits after it. Only the first four of a tag
/// that isn't formatted.
pub fn usedPages(memory: []const u8) usize {
    if (memory[12] != cc_magic) return 4;
    const data_size = @as(usize, memory[14]) * 8;
    const map: Map = .read(memory, data_size);
    const pages = @min((map.end(data_size) + page_size - 1) / page_size, max_pages);
    return if (chipOf(data_size).dynamicLock()) |lock| @max(pages, lock.page + 1) else pages;
}

pub const Ndef = struct {
    /// Where the TLV block starts, from the start of the data area. Kept bytes don't count.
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
    /// The data area has lock bytes or reserved bytes in it, or a control block that makes no
    /// sense. Writing could change what must stay, so the tag is only read.
    is_reserved: bool = false,
    /// The image ends before the data area or its lock bits do, as a file that was cut short does, or a tag with
    /// more pages than are read. What is missing can't be planned or checked, so the tag is only read.
    is_partial: bool = false,
    /// The lock bytes and reserved bytes.
    skipped: Bytes = .empty,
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

/// The data area in one piece, without the bytes that control blocks keep.
fn gather(memory: []const u8, skipped: *const Bytes, data_size: usize, out: *[max_bytes]u8) []const u8 {
    var walk: Walk = .{ .memory = memory, .skipped = skipped, .left = data_size };
    var length: usize = 0;
    while (walk.next()) |byte| : (length += 1) out[length] = byte;
    return out[0..length];
}

/// Reads the layout of a tag's memory: its ID, its size, whether it can be written, and where
/// its NDEF message is.
pub fn read(memory: []const u8) Error!Layout {
    if (memory.len < data_start) return error.TooSmall;
    const cc = memory[12..16];
    if (cc[0] != cc_magic) return error.NotFormatted;
    // Version 1.x. A reader must refuse a newer major version.
    if (cc[1] >> 4 != 1) return error.BadVersion;
    const stated_size = @as(usize, cc[2]) * 8;
    const chip = chipOf(stated_size);
    const map: Map = .read(memory, stated_size);
    var data_buffer: [max_bytes]u8 = undefined;
    const data = gather(memory, &map.skipped, stated_size, &data_buffer);
    var layout: Layout = .{
        .uid = .{ memory[0], memory[1], memory[2], memory[4], memory[5], memory[6], memory[7] },
        .chip = chip,
        .data_size = data.len,
        .read_only = cc[3] & 0x0F != 0,
        .is_reserved = !map.is_sure or map.hasGap(stated_size),
        .is_partial = data.len < stated_size or memory.len < usedPages(memory) * page_size,
        .skipped = map.skipped,
        .ndef = null,
        .free_from = 0,
    };
    var page: usize = 4;
    while (page < 4 + data.len / page_size) : (page += 1) {
        if (pageLocked(memory, chip, page)) layout.read_only = true;
    }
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

/// The NDEF message of a tag, or nothing for a blank one. It goes to `out`, as other bytes may lie
/// between its parts.
pub fn message(memory: []const u8, layout: Layout, out: *[max_bytes]u8) []const u8 {
    const ndef = layout.ndef orelse return "";
    return gather(memory, &layout.skipped, layout.data_size, out)[ndef.tlv + ndef.header ..][0..ndef.length];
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

    /// Whether a memory is exactly what the first `count` writes make of the one before.
    pub fn isAfter(self: *const Plan, memory: []const u8, before: []const u8, count: usize) bool {
        if (memory.len != before.len or memory.len != self.length or count > self.count) return false;
        var expected: [max_bytes]u8 = undefined;
        @memcpy(expected[0..before.len], before);
        for (0..count) |index| {
            const next = self.write(index);
            expected[next.page * page_size ..][0..page_size].* = next.bytes;
        }
        return std.mem.eql(u8, memory, expected[0..before.len]);
    }

    /// Whether a memory is all that this plan makes, byte for byte.
    pub fn isDone(self: *const Plan, memory: []const u8) bool {
        return std.mem.eql(u8, memory, self.image[0..self.length]);
    }
};

pub const PlanError = error{ ReadOnly, Reserved, Partial, TooLarge };

/// Plans writing a message to a whole tag that isn't read-only and keeps no bytes in its data area. It takes the place of a message that is
/// there and covers what is behind it: unless the layout isBlank, ask first.
pub fn plan(memory: []const u8, layout: Layout, bytes: []const u8, result: *Plan) PlanError!void {
    if (layout.read_only) return error.ReadOnly;
    if (layout.is_reserved) return error.Reserved;
    if (layout.is_partial) return error.Partial;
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
var test_message: [max_bytes]u8 = undefined;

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
        try std.testing.expectEqual(0, message(memory, layout, &test_message).len);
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
        try std.testing.expectEqualSlices(u8, bytes[0..size], message(memory, layout, &test_message));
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
            // It is this step of the write and no other.
            for (0..test_plan.count + 1) |count| try std.testing.expectEqual(count == written, test_plan.isAfter(memory, before, count));
            try std.testing.expectEqual(written == test_plan.count, test_plan.isDone(memory));
            const is_whole = written == test_plan.count;
            try std.testing.expectEqualStrings(if (is_whole) bytes[0..size] else "", message(memory, try read(memory), &test_message));
            // Taken back, the last page first, it is empty until it is as it was.
            var left = written;
            while (left > 0) {
                left -= 1;
                put(memory, test_plan.undo(left, before));
                if (left > 0) try std.testing.expectEqual(0, message(memory, try read(memory), &test_message).len);
            }
            try std.testing.expectEqualSlices(u8, before, memory);
        }
        memory[500] ^= 0xFF;
        for (0..test_plan.count + 1) |count| try std.testing.expect(!test_plan.isAfter(memory, before, count));
    };
}

test "a message takes the place of another, and nothing of the old one stays" {
    const memory = blank(.ntag213, test_uid, &test_memory);
    try plan(memory, try read(memory), "the door code is example", &test_plan);
    applyPages(memory, &test_plan, test_plan.count);
    try plan(memory, try read(memory), "hi", &test_plan);
    applyPages(memory, &test_plan, test_plan.count);
    const layout = try read(memory);
    try std.testing.expectEqualStrings("hi", message(memory, layout, &test_message));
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

test "an image that ends too early is read but not written, and one with all that counts is" {
    for ([_]struct { Chip, usize }{ .{ .ntag213, 41 }, .{ .ntag215, 131 }, .{ .ntag216, 227 } }) |case| {
        const whole = blank(case[0], test_uid, &test_memory);
        // Without the pages behind the lock bits, as a reader gives it.
        for (data_start + 4..whole.len + 1) |length| {
            const memory = whole[0..length];
            const layout = try read(memory);
            try std.testing.expectEqual(length < case[1] * page_size, layout.is_partial);
            var bytes: [max_message]u8 = @splat('n');
            const planned = plan(memory, layout, bytes[0..room(layout)], &test_plan);
            if (layout.is_partial) {
                try std.testing.expectError(error.Partial, planned);
                continue;
            }
            try planned;
            var written: [max_bytes]u8 = undefined;
            @memcpy(written[0..length], memory);
            applyPages(written[0..length], &test_plan, test_plan.count);
            try std.testing.expect(test_plan.isDone(written[0..length]));
        }
    }
}

test "a tag that states more than is read of it is read but not written" {
    // What the CC states in steps of 8 bytes. 113 of them are the last that fit in the pages that are read.
    for ([_]struct { u8, bool }{ .{ 0x12, false }, .{ 0x3E, false }, .{ 0x6D, false }, .{ 0x71, false }, .{ 0x72, true }, .{ 0x80, true }, .{ 0xFF, true } }) |case| {
        const memory = blank(.ntag216, test_uid, &test_memory);
        memory[14] = case[0];
        for ([_][]const u8{ "", "hi" }) |old| {
            @memcpy(memory[18..][0..old.len], old);
            memory[17] = @intCast(old.len);
            memory[18 + old.len] = tlv_terminator;
            const layout = try read(memory);
            errdefer std.debug.print("{X}\n", .{case[0]});
            try std.testing.expectEqual(case[1], layout.is_partial);
            try std.testing.expectEqual(@min(max_bytes - data_start, @as(usize, case[0]) * 8), layout.data_size);
            try std.testing.expectEqualStrings(old, message(memory, layout, &test_message));
            try std.testing.expect(usedPages(memory) <= max_pages);
            const planned = plan(memory, layout, "hello", &test_plan);
            if (case[1]) try std.testing.expectError(error.Partial, planned) else try planned;
        }
    }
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
    try std.testing.expectEqualStrings("hi", message(memory, try read(memory), &test_message));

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

/// For the tests: a tag of 120 bytes with 96 for data, a lock byte at 119 and seven reserved bytes
/// from 80 on.
pub fn reservedTag(out: []u8) []u8 {
    const memory = out[0..120];
    @memset(memory, 0);
    @memcpy(memory[0..8], &[_]u8{ 0x04, 0x12, 0x34, 0x88 ^ 0x04 ^ 0x12 ^ 0x34, 0x56, 0x78, 0x9A, 0xBC });
    @memcpy(memory[12..16], &[_]u8{ cc_magic, 0x10, 0x0C, 0x00 });
    @memcpy(memory[16..29], &[_]u8{ 0x01, 0x03, 0xE7, 0x06, 0x33, 0x02, 0x03, 0xA0, 0x07, 0x03, 0x03, 0x00, 0xFE });
    @memcpy(memory[80..87], &[_]u8{ 0xC0, 0x01, 0xD0, 0x0D, 0x11, 0x22, 0x33 });
    return memory;
}

test "reserved bytes in the data area are read around, and never written" {
    const memory = reservedTag(&test_memory);
    var layout = try read(memory);
    try std.testing.expect(layout.is_reserved and layout.isBlank() and !layout.read_only);
    try std.testing.expectEqual(96, layout.data_size);
    // Both control blocks are before the message, and the size of the area doesn't count the gap.
    try std.testing.expectEqual(84, room(layout));
    try std.testing.expectEqual(120 / page_size, usedPages(memory));
    // The first pages alone say how far to read, as they have the control blocks.
    try std.testing.expectEqual(120 / page_size, usedPages(memory[0..32]));
    try std.testing.expectError(error.Reserved, plan(memory, layout, "hello", &test_plan));

    // A message as another device writes it, on both sides of the reserved bytes.
    var text: [71]u8 = undefined;
    for (&text, 0..) |*byte, index| byte.* = @intCast('0' + index);
    memory[27] = text.len;
    @memcpy(memory[28..80], text[0..52]);
    @memcpy(memory[87..106], text[52..]);
    memory[106] = tlv_terminator;
    layout = try read(memory);
    try std.testing.expectEqualStrings(&text, message(memory, layout, &test_message));
    try std.testing.expect(!layout.has_other_data);
    try std.testing.expectError(error.Reserved, plan(memory, layout, "hello", &test_plan));
}

test "a control block behind the data area is fine, and one that makes no sense stops a write" {
    for ([_]struct { []const u8, bool }{
        // As the maker ships an NTAG213: 12 lock bits right behind the data area, at byte 160.
        .{ &.{ 0x01, 0x03, 0xA0, 0x0C, 0x34, 0x03, 0x00, 0xFE }, false },
        // Reserved bytes behind it, and 256 of them where the size is 0.
        .{ &.{ 0x02, 0x03, 0xA2, 0x05, 0x04, 0x03, 0x00, 0xFE }, false },
        .{ &.{ 0x02, 0x03, 0xA0, 0x00, 0x04, 0x03, 0x00, 0xFE }, false },
        // The last byte of the data area.
        .{ &.{ 0x01, 0x03, 0x9F, 0x01, 0x34, 0x03, 0x00, 0xFE }, true },
        .{ &.{ 0x02, 0x03, 0x90, 0x00, 0x04, 0x03, 0x00, 0xFE }, true },
        // No page size, no size of what a bit locks, and memory where none can be.
        .{ &.{ 0x02, 0x03, 0xA0, 0x07, 0x00, 0x03, 0x00, 0xFE }, true },
        .{ &.{ 0x01, 0x03, 0xA0, 0x0C, 0x04, 0x03, 0x00, 0xFE }, true },
        .{ &.{ 0x02, 0x03, 0x30, 0x04, 0x04, 0x03, 0x00, 0xFE }, true },
        // A block of the wrong length, and one behind the message, where it doesn't belong.
        .{ &.{ 0x01, 0x02, 0xA0, 0x0C, 0x03, 0x00, 0xFE }, true },
        .{ &.{ 0x03, 0x00, 0x02, 0x03, 0x50, 0x07, 0x04, 0xFE }, true },
        // Other data that only starts like one.
        .{ &.{ 0x03, 0x00, 0x01, 0x2C, 0xD1, 0x01 }, false },
    }) |case| {
        const memory = blank(.ntag213, test_uid, &test_memory);
        @memset(memory[16..24], 0);
        @memcpy(memory[16..][0..case[0].len], case[0]);
        const layout = try read(memory);
        try std.testing.expectEqual(case[1], layout.is_reserved);
        if (case[1]) {
            try std.testing.expectError(error.Reserved, plan(memory, layout, "hi", &test_plan));
        } else try plan(memory, layout, "hi", &test_plan);
        try std.testing.expect(usedPages(memory) >= 41);
    }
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
        _ = message(memory, layout, &test_message);
        _ = usedPages(memory);
        plan(memory, layout, "hello", &test_plan) catch continue;
    }
    try std.testing.expect(read_count > 1000);
}

//! Saved computers: the system of the computer on the USB cable, and the Bluetooth LE computers
//! that have paired. The file has one line each: "usb linux", or
//! "computer linux 02:00:00:00:00:01 Laptop". A line of an older version has no address.

const std = @import("std");
const kit = @import("kit");
const Profile = @import("profile.zig").Profile;

pub const max_saved = 8;
/// The most bytes of a name.
pub const max_name = 40;
pub const max_file_size = 1024;

pub const Name = kit.Text(max_name);

/// The Bluetooth address of a computer, such as "02:00:00:00:00:01". BlueZ knows a computer that
/// has paired by it, whatever name it takes later.
pub const Address = struct {
    text: [17]u8,

    pub fn parse(text: []const u8) ?Address {
        if (text.len != 17) return null;
        var address: Address = undefined;
        for (&address.text, text, 0..) |*out, letter, index| {
            if (if (index % 3 == 2) letter != ':' else !std.ascii.isHex(letter)) return null;
            out.* = std.ascii.toUpper(letter);
        }
        return address;
    }

    pub fn is(self: *const Address, other: Address) bool {
        return std.mem.eql(u8, &self.text, &other.text);
    }
};

/// A name as another computer gives it, made fit for the screen and for a line of the file: no
/// control characters, whole characters only.
pub fn cleanName(text: []const u8) Name {
    var name: Name = .{};
    var at: usize = 0;
    while (at < text.len) {
        const decoded = kit.utf8.decode(text, at);
        defer at += decoded.length;
        const is_control = decoded.code < ' ' or (decoded.code >= 0x7f and decoded.code < 0xa0) or decoded.code == kit.utf8.replacement;
        const shown: []const u8 = if (is_control) " " else text[at..][0..decoded.length];
        if (shown[0] == ' ' and (name.length == 0 or name.bytes[name.length - 1] == ' ')) continue;
        if (name.length + shown.len > max_name) break;
        @memcpy(name.bytes[name.length..][0..shown.len], shown);
        name.length += shown.len;
    }
    while (name.length > 0 and name.bytes[name.length - 1] == ' ') name.length -= 1;
    return name;
}

pub const Computer = struct {
    label: Name = .{},
    profile: Profile = .linux,
    address: ?Address = null,

    pub fn name(self: *const Computer) []const u8 {
        return self.label.get();
    }
};

pub const Computers = struct {
    usb_profile: Profile = .linux,
    saved: [max_saved]Computer = undefined,
    count: usize = 0,

    pub fn parse(text: []const u8) Computers {
        var computers: Computers = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            var words = std.mem.tokenizeScalar(u8, line, ' ');
            const kind = words.next() orelse continue;
            const profile = std.meta.stringToEnum(Profile, words.next() orelse continue) orelse continue;
            if (std.mem.eql(u8, kind, "usb")) computers.usb_profile = profile;
            if (std.mem.eql(u8, kind, "computer")) {
                const address = if (words.peek()) |word| Address.parse(word) else null;
                if (address != null) _ = words.next();
                if (words.peek() != null) _ = computers.add(address, words.rest(), profile);
            }
        }
        return computers;
    }

    pub fn format(self: *const Computers, buffer: *[max_file_size]u8) []const u8 {
        var writer: std.Io.Writer = .fixed(buffer);
        writer.print("# Keyboard and mouse: the system of each computer.\nusb {t}\n", .{self.usb_profile}) catch unreachable;
        for (self.saved[0..self.count]) |*computer| {
            writer.print("computer {t} ", .{computer.profile}) catch unreachable;
            if (computer.address) |*address| writer.print("{s} ", .{&address.text}) catch unreachable;
            writer.print("{s}\n", .{computer.name()}) catch unreachable;
        }
        return writer.buffered();
    }

    /// The place of a computer: by its address, and by its name when one has no address.
    pub fn find(self: *const Computers, address: ?Address, name: []const u8) ?usize {
        for (self.saved[0..self.count], 0..) |*computer, index| {
            if (computer.address) |*saved| {
                if (address) |wanted| if (saved.is(wanted)) return index;
                if (address != null) continue;
            }
            if (std.mem.eql(u8, computer.name(), name)) return index;
        }
        return null;
    }

    /// Saves a computer once: one that is there keeps its system, and takes the new name and
    /// address. When the list is full the oldest goes. Returns its place.
    pub fn add(self: *Computers, address: ?Address, text: []const u8, profile: Profile) usize {
        var name = cleanName(text);
        if (name.length == 0) name.set("Computer");
        if (self.find(address, name.get())) |index| {
            self.saved[index].label = name;
            if (address != null) self.saved[index].address = address;
            return index;
        }
        if (self.count == max_saved) self.remove(0);
        self.saved[self.count] = .{ .label = name, .profile = profile, .address = address };
        self.count += 1;
        return self.count - 1;
    }

    pub fn remove(self: *Computers, index: usize) void {
        self.count -= 1;
        std.mem.copyForwards(Computer, self.saved[index..self.count], self.saved[index + 1 ..][0 .. self.count - index]);
    }
};

const sample = Address.parse("02:00:00:00:00:01").?;
/// Twenty Chinese characters, more than a name has room for.
const long_name = std.mem.sliceAsBytes(&@as([20][3]u8, @splat("\u{4f60}".*)));
const other_sample = Address.parse("02:00:00:00:00:0a").?;

test "computers are written as they are read" {
    var computers: Computers = .{ .usb_profile = .macos };
    _ = computers.add(sample, "Laptop", .windows);
    _ = computers.add(null, "Studio PC", .linux);
    try std.testing.expectEqual(1, computers.add(null, "Studio PC", .linux));
    var buffer: [max_file_size]u8 = undefined;
    const text = computers.format(&buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "computer windows 02:00:00:00:00:01 Laptop\n") != null);
    const again = Computers.parse(text);
    try std.testing.expectEqual(Profile.macos, again.usb_profile);
    try std.testing.expectEqual(2, again.count);
    try std.testing.expectEqualStrings("Studio PC", again.saved[1].name());
    try std.testing.expectEqual(null, again.saved[1].address);
    try std.testing.expectEqual(Profile.windows, again.saved[0].profile);
    try std.testing.expect(again.saved[0].address.?.is(sample));
}

test "a computer is known by its address, whatever its name" {
    var computers: Computers = .{};
    _ = computers.add(sample, "Laptop", .macos);
    // Two computers may have one name.
    try std.testing.expectEqual(1, computers.add(other_sample, "Laptop", .linux));
    try std.testing.expectEqual(0, computers.add(sample, "Work laptop", .linux));
    try std.testing.expectEqualStrings("Work laptop", computers.saved[0].name());
    try std.testing.expectEqual(Profile.macos, computers.saved[0].profile);
    computers.remove(0);
    try std.testing.expectEqual(1, computers.count);
    try std.testing.expect(computers.saved[0].address.?.is(other_sample));
    // Lower case is the same address.
    try std.testing.expectEqual(0, computers.add(Address.parse("02:00:00:00:00:0A"), "Laptop", .linux));
    for ([_][]const u8{ "", "02:00:00:00:00:0", "02-00-00-00-00-01", "02:00:00:00:00:0g" }) |text| try std.testing.expectEqual(null, Address.parse(text));
}

test "a name can't break the file or a character" {
    try std.testing.expectEqualStrings("A [31mB", cleanName(" A\n\x1b[31mB\xff ").get());
    const long = cleanName(long_name);
    try std.testing.expectEqual(39, long.length);
    var computers: Computers = .{};
    for (0..max_saved) |index| {
        var address = sample;
        address.text[16] = '0' + @as(u8, @intCast(index));
        _ = computers.add(address, long_name, .windows);
    }
    var buffer: [max_file_size]u8 = undefined;
    try std.testing.expectEqual(max_saved, Computers.parse(computers.format(&buffer)).count);
    _ = computers.add(other_sample, "\n", .linux);
    try std.testing.expectEqualStrings("Computer", computers.saved[max_saved - 1].name());
}

test "bad lines are skipped and a full list drops the oldest" {
    var computers = Computers.parse("usb amiga\ncomputer linux\ncomputer beos Box\nphone linux X\n");
    try std.testing.expectEqual(0, computers.count);
    try std.testing.expectEqual(Profile.linux, computers.usb_profile);
    var name: [4]u8 = undefined;
    for (0..max_saved + 2) |index| _ = computers.add(null, std.fmt.bufPrint(&name, "C{d}", .{index}) catch unreachable, .linux);
    try std.testing.expectEqual(max_saved, computers.count);
    try std.testing.expectEqualStrings("C2", computers.saved[0].name());
}

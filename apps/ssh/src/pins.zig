//! Pinned connections, kept between launches in a small file of Host names, one per line.

const std = @import("std");
const kit = @import("kit");
const config = @import("config.zig");

/// Room for every host of the list.
pub const max_pins = config.max_hosts;
const max_file_size = max_pins * 66 + 128;
const header = "# Pinned SSH connections for Qubix OS, one Host name per line, in order.\n";

pub const Pins = struct {
    names: [max_pins]config.Name = undefined,
    count: usize = 0,

    /// Its place among the pins, which is its place in the list.
    pub fn position(self: *const Pins, name: []const u8) ?usize {
        for (self.names[0..self.count], 0..) |*pin, index| if (std.mem.eql(u8, pin.slice(), name)) return index;
        return null;
    }

    fn add(self: *Pins, name: []const u8) void {
        if (self.count == max_pins or name.len == 0 or self.position(name) != null) return;
        if (self.names[self.count].set(name)) self.count += 1;
    }

    /// Unpins a pinned name, and pins any other after the others.
    pub fn toggle(self: *Pins, name: []const u8) void {
        const index = self.position(name) orelse return self.add(name);
        for (index..self.count - 1) |moved| self.names[moved] = self.names[moved + 1];
        self.count -= 1;
    }

    /// Reads the names; blank lines and lines that start with # are left out.
    pub fn parse(text: []const u8) Pins {
        var pins: Pins = .{};
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len > 0 and line[0] != '#') pins.add(line);
        }
        return pins;
    }

    pub fn format(self: *const Pins, buffer: *[max_file_size]u8) []const u8 {
        var length: usize = header.len;
        @memcpy(buffer[0..header.len], header);
        for (self.names[0..self.count]) |*pin| {
            const name = pin.slice();
            @memcpy(buffer[length..][0..name.len], name);
            buffer[length + name.len] = '\n';
            length += name.len + 1;
        }
        return buffer[0..length];
    }
};

/// QUBIX_SSH_PINS, or else ssh-pins in the configuration folder of the kit.
pub fn path(environment: *const std.process.Environ.Map, buffer: []u8) ?[]const u8 {
    if (environment.get("QUBIX_SSH_PINS")) |file| if (file.len > 0) return file;
    return kit.paths.config(environment, "ssh-pins", buffer);
}

/// Reads the pins. A missing or unreadable file has none.
pub fn load(io: std.Io, file_path: []const u8) Pins {
    var buffer: [max_file_size]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, file_path, &buffer) catch return .{};
    return .parse(text);
}

/// Writes a temporary file beside the real one, then renames it over it, so that a failed
/// save leaves the old file whole.
pub fn save(io: std.Io, file_path: []const u8, pins: *const Pins) !void {
    const cwd = std.Io.Dir.cwd();
    try kit.paths.makeParent(io, file_path);
    var temporary_buffer: [1024]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{file_path});
    var text: [max_file_size]u8 = undefined;
    cwd.writeFile(io, .{ .sub_path = temporary, .data = pins.format(&text) }) catch |err| {
        cwd.deleteFile(io, temporary) catch {};
        return err;
    };
    try cwd.rename(temporary, cwd, file_path, io);
}

test "pins keep their order; a toggle removes a pin or adds it last" {
    var pins: Pins = .parse("# comment\nworkshop\n\n  media  \nworkshop\r\n");
    try std.testing.expectEqual(2, pins.count);
    try std.testing.expectEqual(0, pins.position("workshop").?);
    pins.toggle("workshop");
    try std.testing.expectEqual(0, pins.position("media").?);
    pins.toggle("workshop");
    try std.testing.expectEqual(1, pins.position("workshop").?);
    var buffer: [max_file_size]u8 = undefined;
    try std.testing.expectEqualStrings(header ++ "media\nworkshop\n", pins.format(&buffer));
}

test "the pins file is saved and read back, in a folder made for it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/config/qubix/ssh-pins", .{directory.sub_path});
    try std.testing.expectEqual(0, load(io, file_path).count);
    var pins: Pins = .{};
    pins.toggle("build");
    pins.toggle("archive");
    try save(io, file_path, &pins);
    const read = load(io, file_path);
    try std.testing.expectEqual(2, read.count);
    try std.testing.expectEqualStrings("archive", read.names[1].slice());
}

test "QUBIX_SSH_PINS chooses the file, or else the configuration folder does" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [64]u8 = undefined;
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/ssh-pins", path(&environment, &buffer).?);
    try environment.put("QUBIX_SSH_PINS", "");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/ssh-pins", path(&environment, &buffer).?);
    try environment.put("XDG_CONFIG_HOME", "/config");
    try std.testing.expectEqualStrings("/config/qubix/ssh-pins", path(&environment, &buffer).?);
    try environment.put("QUBIX_SSH_PINS", "/tmp/pins");
    try std.testing.expectEqualStrings("/tmp/pins", path(&environment, &buffer).?);
}

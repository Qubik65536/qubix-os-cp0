//! What Messages keeps between launches: the region, the user's name, the private channels and the one in use. It is
//! a small file with the keys of the channels, so only the user can read it. The passwords aren't kept.
//!
//!     region north-america
//!     confirmed 2f1c7a3e-... north-america    the start of the system in which the user said so, and the region
//!     name Ada
//!     channel 1f8b...64 digits... Friends
//!     use 3405691582

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const links = @import("link.zig");
const Start = @import("ledger.zig").Start;
const public = @import("public.zig");

const digits = 2 * @sizeOf(channels.Key);
const max_file_size = 256 + links.max_channels * (16 + digits + channels.max_name);
/// The lines that together let a real radio send.
const permission_keys = [_][]const u8{ "region", "confirmed" };
const header = "# Messages keeps its channels here. Who has a key can read the channel, so show it to nobody.\n";

/// That the user has chosen or confirmed a region. It holds only for the start of the system in which they did: a cap can only
/// be changed while the device is off, and a device that was off may be somewhere else. And it holds only for the region that it
/// names, so that another one that gets into the settings doesn't inherit it.
const Confirmation = struct { start: Start, region: airtime.Region };

pub const Saved = struct {
    region: ?airtime.Region = null,
    confirmed: ?Confirmation = null,
    /// What others see in front of a text. Empty for no name.
    name: kit.Text(public.max_name) = .{},
    /// The user has set the name, or cleared it. Until then it is that of the user on this device.
    has_chosen_name: bool = false,
    joined: [links.max_channels]channels.Channel = undefined,
    count: usize = 0,
    /// The channel in use.
    current: channels.Id = channels.open_id,

    /// Takes a region, and the start of the system in which the user confirms it. Without one a radio may only listen there.
    pub fn choose(self: *Saved, region: airtime.Region, start: ?Start) void {
        self.region = region;
        self.confirmed = if (start) |known| .{ .start = known, .region = region } else null;
    }

    /// The region that a real radio may send with: not before the user has confirmed it since the system started.
    pub fn regionSince(self: *const Saved, start: ?Start) ?airtime.Region {
        const confirmed = self.confirmed orelse return null;
        if (self.region != confirmed.region) return null;
        return if (std.mem.eql(u8, &confirmed.start, &(start orelse return null))) confirmed.region else null;
    }

    pub fn chooseName(self: *Saved, name: []const u8) void {
        self.name.set(name);
        self.has_chosen_name = true;
    }

    /// Takes the name of the user on this device while none was chosen. It is cut to what a packet has room
    /// for. One with other characters than a packet may have is left out, and so is root, which names nobody.
    pub fn useUserName(self: *Saved, user: []const u8) void {
        const name = user[0..@min(user.len, public.max_name)];
        if (self.has_chosen_name or !public.isName(name) or std.mem.eql(u8, name, "root")) return;
        self.name.set(name);
    }

    pub fn list(self: *const Saved) []const channels.Channel {
        return self.joined[0..self.count];
    }

    pub fn find(self: *const Saved, id: channels.Id) ?usize {
        for (self.list(), 0..) |*joined, index| if (joined.id() == id) return index;
        return null;
    }

    /// Whether a private channel would pass for the public one by its name.
    pub fn isReserved(name: []const u8) bool {
        return std.ascii.eqlIgnoreCase(std.mem.trim(u8, name, " "), "Public");
    }

    /// A private channel may be called Public, from the time when that was allowed. It says that it isn't.
    pub fn nameOf(self: *const Saved, id: channels.Id) []const u8 {
        const name = self.joined[self.find(id) orelse return "Public"].name.get();
        return if (isReserved(name)) "Public (Private)" else name;
    }

    /// False when there is no room. A channel that is there already stays as it is.
    pub fn add(self: *Saved, added: channels.Channel) bool {
        if (self.find(added.id()) != null) return true;
        if (self.count == self.joined.len) return false;
        self.joined[self.count] = added;
        self.count += 1;
        return true;
    }

    pub fn remove(self: *Saved, index: usize) void {
        if (self.current == self.joined[index].id()) self.current = channels.open_id;
        for (index..self.count - 1) |place| self.joined[place] = self.joined[place + 1];
        self.count -= 1;
        std.crypto.secureZero(u8, &self.joined[self.count].key);
    }

    fn take(self: *Saved, line: []const u8) ?void {
        const space = std.mem.indexOfScalar(u8, line, ' ') orelse return null;
        const value = line[space + 1 ..];
        if (std.mem.eql(u8, line[0..space], "region")) {
            self.region = airtime.Region.parse(value) orelse return null;
        } else if (std.mem.eql(u8, line[0..space], "confirmed")) {
            if (value.len < @sizeOf(Start) + 2 or value[@sizeOf(Start)] != ' ') return null;
            const region = airtime.Region.parse(value[@sizeOf(Start) + 1 ..]) orelse return null;
            self.confirmed = .{ .start = value[0..@sizeOf(Start)].*, .region = region };
        } else if (std.mem.eql(u8, line[0..space], "name")) {
            if (value.len > 0 and !public.isName(value)) return null;
            self.chooseName(value);
        } else if (std.mem.eql(u8, line[0..space], "use")) {
            self.current = std.fmt.parseInt(channels.Id, value, 10) catch return null;
        } else if (std.mem.eql(u8, line[0..space], "channel")) {
            if (value.len < digits + 2 or value[digits] != ' ') return null;
            var channel: channels.Channel = .{ .name = .{}, .key = undefined };
            _ = std.fmt.hexToBytes(&channel.key, value[0..digits]) catch return null;
            channel.name.setForeign(value[digits + 1 ..]);
            _ = self.add(channel);
        }
    }

    /// Lines that say nothing are left out, so a damaged file loses no more than them. But the permission to send is lost as
    /// soon as anything in the file is against it: a region that nobody confirmed may be against the law where the user is.
    pub fn parse(text: []const u8) Saved {
        var saved: Saved = .{};
        var counts: [permission_keys.len]usize = @splat(0);
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            for (permission_keys, &counts) |key, *count| {
                if (std.mem.startsWith(u8, std.mem.trimStart(u8, line, " \t"), key)) count.* += 1;
            }
            if (line[0] != '#') saved.take(line) orelse {};
        }
        // Two lines of a kind are from two files, whether they agree or not. Without its end the last line may have said more.
        const is_whole = text.len > 0 and std.mem.indexOfScalar(u8, "\r\n", text[text.len - 1]) != null;
        if (!is_whole or !std.mem.allEqual(usize, &counts, 1)) saved.confirmed = null;
        if (saved.confirmed) |confirmed| if (saved.region != confirmed.region) {
            saved.confirmed = null;
        };
        if (saved.find(saved.current) == null) saved.current = channels.open_id;
        return saved;
    }

    fn write(self: *const Saved, out: *std.Io.Writer) !void {
        try out.writeAll(header);
        if (self.region) |region| try out.print("region {s}\n", .{region.key()});
        if (self.confirmed) |*confirmed| try out.print("confirmed {s} {s}\n", .{ &confirmed.start, confirmed.region.key() });
        if (self.has_chosen_name) try out.print("name {s}\n", .{self.name.get()});
        for (self.list()) |*joined| try out.print("channel {x} {s}\n", .{ &joined.key, joined.name.get() });
        if (self.current != channels.open_id) try out.print("use {d}\n", .{self.current});
    }
};

/// The file of the settings. Those of a simulation are apart, so that nothing that was tried there, such as a region,
/// decides later what a real radio sends.
pub fn fileName(is_simulated: bool) []const u8 {
    return if (is_simulated) "messages-simulated.conf" else "messages.conf";
}

/// The file, and null for its path where nothing is kept, as in the tests.
pub const File = struct {
    io: std.Io = undefined,
    path: ?[]const u8 = null,
    /// The file is there, but the app could not read it when it opened. What the app has then are not the user's settings, so
    /// they never replace the file.
    is_unreadable: bool = false,

    /// What the file has now. Without a file there are no settings yet.
    pub fn read(self: File) !Saved {
        // One more than there may be, to tell a file that is too long.
        var buffer: [max_file_size + 1]u8 = undefined;
        defer std.crypto.secureZero(u8, &buffer);
        const text = kit.paths.readFile(self.io, .cwd(), self.path orelse return .{}, &buffer) catch |err| return if (err == error.FileNotFound) .{} else err;
        return if (text.len > max_file_size) error.FileTooBig else .parse(text);
    }

    /// The settings that the app starts with.
    pub fn load(self: *File) Saved {
        self.is_unreadable = false;
        return self.read() catch |err| {
            std.log.info("the settings can't be read: {t}", .{err});
            self.is_unreadable = true;
            return .{};
        };
    }

    /// Writes the file whole or not at all, for the user's eyes only.
    pub fn save(self: File, saved: *const Saved) !void {
        if (self.is_unreadable) return error.Unreadable;
        var buffer: [max_file_size]u8 = undefined;
        defer std.crypto.secureZero(u8, &buffer);
        var out: std.Io.Writer = .fixed(&buffer);
        try saved.write(&out);
        var file = try std.Io.Dir.cwd().createFileAtomic(self.io, self.path orelse return, .{
            .permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600),
            .make_path = true,
            .replace = true,
        });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, out.buffered());
        try file.replace(self.io);
    }

    /// Takes the permission to send out of a file that can't be written anew, such as on a full disk or in a folder that is
    /// read-only. One byte turns its line into a comment, which needs neither room nor a new file. Without an error the file
    /// has no permission any more.
    pub fn withdraw(self: File) !void {
        const path = self.path orelse return;
        var buffer: [max_file_size]u8 = undefined;
        defer std.crypto.secureZero(u8, &buffer);
        // Without a file there is no permission.
        const file = kit.paths.openFile(self.io, .cwd(), path, .{ .mode = .read_write }) catch |err| return if (err == error.FileNotFound) {} else err;
        defer file.close(self.io);
        const text = buffer[0..try file.readPositionalAll(self.io, &buffer, 0)];
        var start: usize = 0;
        while (start < text.len) {
            if (std.mem.startsWith(u8, text[start..], "confirmed ")) try file.writePositionalAll(self.io, "#", start);
            // The same ends of a line as in `parse`.
            start = (std.mem.indexOfAnyPos(u8, text, start, "\r\n") orelse text.len) + 1;
        }
        if ((try self.read()).confirmed != null) return error.StillThere;
    }
};

/// A channel for tests and pictures, without the slow way to its key.
pub fn example(name: []const u8, byte: u8) channels.Channel {
    return .{ .name = .init(name), .key = @splat(byte) };
}

test "the name is that of the user until another one is chosen, or none" {
    var saved: Saved = .{};
    var buffer: [max_file_size]u8 = undefined;
    for ([_][2][]const u8{ .{ "ada", "ada" }, .{ "ada_lovelace", "ada_lovela" }, .{ "", "" }, .{ "root", "" }, .{ "zo\u{eb}", "" } }) |case| {
        saved = .{};
        saved.useUserName(case[0]);
        try std.testing.expectEqualStrings(case[1], saved.name.get());
        // It isn't written down, so it follows the user.
        var out: std.Io.Writer = .fixed(&buffer);
        try saved.write(&out);
        try std.testing.expect(!Saved.parse(out.buffered()).has_chosen_name);
    }
    for ([_][]const u8{ "Grace", "" }) |chosen| {
        saved.chooseName(chosen);
        var out: std.Io.Writer = .fixed(&buffer);
        try saved.write(&out);
        var loaded: Saved = .parse(out.buffered());
        loaded.useUserName("ada");
        try std.testing.expectEqualStrings(chosen, loaded.name.get());
    }
}

test "region, name and channels come back from the file, which only the user can read" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "qubix", "messages.conf" });
    defer std.testing.allocator.free(path);
    var file: File = .{ .io = io, .path = path };
    try std.testing.expectEqual(0, file.load().count);
    var saved: Saved = .{};
    // The longest name of a region, and of a user.
    saved.choose(.north_america_amateur, @splat('a'));
    saved.chooseName("W1ABC Ada2");
    for (0..links.max_channels) |index| try std.testing.expect(saved.add(example("16 bytes of name", @intCast(index + 1))));
    try std.testing.expect(!saved.add(example("One Too Many", 99)));
    try std.testing.expect(saved.add(saved.joined[3]));
    saved.current = saved.joined[2].id();
    try file.save(&saved);
    if (builtin.os.tag != .windows) {
        const stat = try directory.dir.statFile(io, "qubix/messages.conf", .{});
        try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    }
    const loaded = file.load();
    try std.testing.expectEqual(.north_america_amateur, loaded.region.?);
    try std.testing.expectEqual(.north_america_amateur, loaded.regionSince(@splat('a')).?);
    // The device was off, or nobody knows.
    try std.testing.expectEqual(null, loaded.regionSince(@splat('b')));
    try std.testing.expectEqual(null, loaded.regionSince(null));
    try std.testing.expectEqualStrings("W1ABC Ada2", loaded.name.get());
    try std.testing.expectEqual(saved.current, loaded.current);
    try std.testing.expectEqual(saved.count, loaded.count);
    for (saved.list(), loaded.list()) |*one, *other| {
        try std.testing.expectEqualStrings(one.name.get(), other.name.get());
        try std.testing.expectEqual(one.key, other.key);
    }
}

test "the permission can be taken out of a file, which keeps the rest" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "messages.conf" });
    defer std.testing.allocator.free(path);
    var file: File = .{ .io = io, .path = path };
    try file.withdraw();
    var saved: Saved = .{};
    saved.choose(.europe, @splat('a'));
    _ = saved.add(example("confirmed x", 1));
    try file.save(&saved);
    try file.withdraw();
    const loaded = file.load();
    try std.testing.expectEqual(null, loaded.confirmed);
    try std.testing.expectEqual(.europe, loaded.region.?);
    try std.testing.expectEqualStrings("confirmed x", loaded.joined[0].name.get());
}

test "a damaged file loses only its damaged lines" {
    const saved: Saved = .parse("# note\nregion mars\nconfirmed today\nchannel 12 Short\nchannel zz\nname Much Too Long\nuse 7\nother thing\nuse\n");
    try std.testing.expectEqual(null, saved.region);
    try std.testing.expectEqual(null, saved.confirmed);
    try std.testing.expectEqual(0, saved.count);
    try std.testing.expectEqualStrings("", saved.name.get());
    // It was left, or its line is lost.
    try std.testing.expectEqual(channels.open_id, saved.current);
}

test "leaving the channel in use goes back to the public one" {
    var saved: Saved = .{};
    for ([_]u8{ 1, 2, 3 }) |byte| _ = saved.add(example("Friends", byte));
    saved.current = saved.joined[1].id();
    saved.remove(0);
    try std.testing.expectEqual(saved.joined[0].id(), saved.current);
    saved.remove(0);
    try std.testing.expectEqual(channels.open_id, saved.current);
    try std.testing.expectEqual(1, saved.count);
    try std.testing.expectEqualStrings("Public", saved.nameOf(saved.current));
}

test "a private channel that is called Public says that it is private" {
    var saved: Saved = .{};
    for ([_][]const u8{ "public", "Republic" }, 1..) |name, byte| _ = saved.add(example(name, @intCast(byte)));
    try std.testing.expectEqualStrings("Public (Private)", saved.nameOf(saved.joined[0].id()));
    try std.testing.expectEqualStrings("Republic", saved.nameOf(saved.joined[1].id()));
    try std.testing.expectEqualStrings("Public", saved.nameOf(channels.open_id));
    for ([_][]const u8{ "Public", "PUBLIC", " public " }) |name| try std.testing.expect(Saved.isReserved(name));
}

test "settings that can't be read are neither lost nor replaced, and without a file they start empty" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/messages.conf", .{directory.sub_path});
    var file: File = .{ .io = io, .path = path };
    // There is no file at the first start, so the settings are saved.
    var first = file.load();
    try std.testing.expect(!file.is_unreadable);
    try std.testing.expect(first.add(example("Friends", 1)));
    try file.save(&first);
    const long: [max_file_size]u8 = @splat('#');
    for ([_]enum { forbidden, too_long }{ .forbidden, .too_long }) |reason| {
        var buffer: [2 * max_file_size]u8 = undefined;
        if (reason == .too_long) try directory.dir.writeFile(io, .{ .sub_path = "messages.conf", .data = long ++ "\nregion europe\n" });
        const kept = try std.testing.allocator.dupe(u8, try directory.dir.readFile(io, "messages.conf", &buffer));
        defer std.testing.allocator.free(kept);
        if (reason == .forbidden) try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(0), .{});
        // Nothing stops root.
        if (reason == .forbidden) if (file.read()) |_| return error.SkipZigTest else |_| {};
        var saved = file.load();
        try std.testing.expect(file.is_unreadable);
        try std.testing.expectEqual(0, saved.count);
        saved.chooseName("Ada");
        try std.testing.expectError(error.Unreadable, file.save(&saved));
        try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(0o600), .{});
        // The app still has other settings than the file, although that can be read again.
        try std.testing.expectError(error.Unreadable, file.save(&saved));
        try std.testing.expectEqualStrings(kept, try directory.dir.readFile(io, "messages.conf", &buffer));
        if (reason == .too_long) break;
        // The next start has them all, and saves again.
        saved = file.load();
        try std.testing.expectEqualStrings("Friends", saved.joined[0].name.get());
        saved.chooseName("Ada");
        try file.save(&saved);
        try std.testing.expectEqualStrings("Ada", file.load().name.get());
        try std.testing.expectEqual(1, file.load().count);
    }
}

test "a pipe in the place of the settings holds nothing up, gives no permission and stays" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    var file: File = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/messages.conf", .{directory.sub_path}) };
    var pipes: kit.paths.TestPipes = try .make(io, &.{file.path.?});
    const saved = file.load();
    const withdrawn = file.withdraw();
    const written = file.save(&saved);
    try pipes.expectNoWait();
    try std.testing.expectEqual(null, saved.confirmed);
    try std.testing.expectError(error.NotAFile, withdrawn);
    try std.testing.expectError(error.Unreadable, written);
    try std.testing.expectEqual(.named_pipe, (try directory.dir.statFile(io, "messages.conf", .{})).kind);
}

test "a permission is withdrawn however the lines end" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    var file: File = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/messages.conf", .{directory.sub_path}) };
    // Without a file there is none.
    try file.withdraw();
    const start: Start = @splat('b');
    const line = "confirmed " ++ start ++ " europe";
    for ([_][]const u8{ "\n", "\r", "\r\n", "\n\n", "\r\r" }) |end| {
        var buffer: [256]u8 = undefined;
        const text = try std.fmt.bufPrint(&buffer, "# A note.{s}region europe{s}{s}{s}name Ada{s}", .{ end, end, line, end, end });
        try directory.dir.writeFile(io, .{ .sub_path = "messages.conf", .data = text });
        try std.testing.expectEqual(.europe, file.load().regionSince(start).?);
        try file.withdraw();
        const kept = file.load();
        try std.testing.expectEqual(null, kept.confirmed);
        try std.testing.expectEqual(.europe, kept.region.?);
        try std.testing.expectEqualStrings("Ada", kept.name.get());
    }
}

test "a permission counts only when nothing in the file is against it, and the rest of the file stays" {
    const start: Start = @splat('b');
    const said = "confirmed " ++ start;
    const other = "confirmed " ++ @as(Start, @splat('c'));
    for ([_]struct { []const u8, ?airtime.Region, ?airtime.Region }{
        .{ "region europe\n" ++ said ++ " europe\n", .europe, .europe },
        .{ said ++ " europe\r\nregion europe\r\n", .europe, .europe },
        // It is for another region, or for none, as in a file from an earlier version.
        .{ "region australia\n" ++ said ++ " europe\n", .australia, null },
        .{ "region australia\n" ++ said ++ "\n", .australia, null },
        .{ said ++ " europe\n", null, null },
        // Two files were merged, whichever came first.
        .{ "region europe\n" ++ said ++ " europe\nregion australia\n", .australia, null },
        .{ "region australia\nregion europe\n" ++ said ++ " europe\n", .europe, null },
        .{ "region europe\n" ++ other ++ " europe\n" ++ said ++ " europe\n", .europe, null },
        .{ "region europe\n" ++ said ++ " europe\n" ++ said ++ " australia\n", .europe, null },
        .{ "region europe\n" ++ said ++ " europe\nregion europe\n" ++ said ++ " europe\n", .europe, null },
        // A second line can't be read, so it may have said something else.
        .{ "region europe\n" ++ said ++ " europe\nregion austr\n", .europe, null },
        .{ "region europe\n" ++ said ++ " europe\nregion\n", .europe, null },
        .{ "region europe\n" ++ said ++ " europe\n region australia\n", .europe, null },
        .{ "region europe\n" ++ said ++ " europe\nconfirmed\n", .europe, null },
        // A line was cut off. Some regions begin with the name of another one.
        .{ "region europe\n" ++ said ++ " europ\n", .europe, null },
        .{ "region europe\n" ++ said ++ " \n", .europe, null },
        .{ "region europe\nconfirmed bbbb europe\n", .europe, null },
        .{ "region north-america\n" ++ said ++ " north-america", .north_america, null },
        .{ "region north-america\n" ++ said ++ " north-america-amateur\n", .north_america, null },
        // The user took it back.
        .{ "region europe\n#" ++ said[1..] ++ " europe\n", .europe, null },
    }) |case| {
        const lines, const region, const permitted = case;
        errdefer std.debug.print("{s}\n", .{lines});
        var buffer: [600]u8 = undefined;
        const saved: Saved = .parse(try std.fmt.bufPrint(&buffer, "name Ada\nchannel {x} Friends\n{s}", .{ &example("", 1).key, lines }));
        try std.testing.expectEqual(region, saved.region);
        try std.testing.expectEqual(permitted, saved.regionSince(start));
        try std.testing.expectEqual(null, saved.regionSince(@splat('d')));
        try std.testing.expectEqualStrings("Ada", saved.name.get());
        try std.testing.expectEqualStrings("Friends", saved.list()[0].name.get());
        // Saving something else doesn't bring it back.
        var out: std.Io.Writer = .fixed(&buffer);
        try saved.write(&out);
        try std.testing.expectEqual(permitted, Saved.parse(out.buffered()).regionSince(start));
    }
}

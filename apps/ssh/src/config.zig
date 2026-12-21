//! The saved connections in an OpenSSH client configuration, ~/.ssh/config: each Host name
//! that isn't a pattern, with the HostName, User and Port that ssh would use for it.
//!
//! Like ssh, the first value found wins, from the blocks whose patterns match the name, in
//! the order of the file. Match blocks and Include are left out: they need ssh to evaluate.

const std = @import("std");

pub const max_hosts = 128;
pub const default_port = 22;

/// Text of at most `size` bytes, kept in place.
pub fn Text(comptime size: usize) type {
    return struct {
        bytes: [size]u8 = undefined,
        len: usize = 0,

        const Self = @This();

        pub fn set(self: *Self, value: []const u8) bool {
            if (value.len > size) return false;
            @memcpy(self.bytes[0..value.len], value);
            self.len = value.len;
            return true;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }
    };
}

pub const Name = Text(64);

pub const Host = struct {
    name: Name = .{},
    /// Where ssh connects: the HostName, or else the name itself.
    address: Text(128) = .{},
    /// Empty when the configuration names none, and ssh uses the local user's name.
    user: Text(64) = .{},
    port: u16 = default_port,
};

pub const Hosts = struct {
    hosts: [max_hosts]Host = undefined,
    count: usize = 0,
    /// Host names left out because the list was full.
    left_out: usize = 0,

    pub fn find(self: *const Hosts, name: []const u8) ?usize {
        for (self.hosts[0..self.count], 0..) |*host, index| if (std.mem.eql(u8, host.name.slice(), name)) return index;
        return null;
    }
};

/// One line of the file: a keyword and its arguments. "Keyword arguments" and
/// "Keyword=arguments" are both allowed.
const Line = struct { keyword: []const u8, arguments: []const u8 };

fn splitLine(raw: []const u8) ?Line {
    const line = std.mem.trim(u8, raw, " \t\r");
    if (line.len == 0 or line[0] == '#') return null;
    const end = std.mem.indexOfAny(u8, line, " \t=") orelse line.len;
    var rest = std.mem.trimStart(u8, line[end..], " \t");
    if (rest.len > 0 and rest[0] == '=') rest = std.mem.trimStart(u8, rest[1..], " \t");
    return .{ .keyword = line[0..end], .arguments = rest };
}

/// The words of the arguments. Double quotes keep spaces inside one word, and a word that starts
/// with # starts a comment.
const Words = struct {
    rest: []const u8,

    fn next(self: *Words) ?[]const u8 {
        self.rest = std.mem.trimStart(u8, self.rest, " \t");
        if (self.rest.len == 0 or self.rest[0] == '#') return null;
        if (self.rest[0] == '"') {
            const end = std.mem.indexOfScalarPos(u8, self.rest, 1, '"') orelse self.rest.len;
            const word = self.rest[1..end];
            self.rest = self.rest[@min(end + 1, self.rest.len)..];
            return word;
        }
        const end = std.mem.indexOfAny(u8, self.rest, " \t") orelse self.rest.len;
        const word = self.rest[0..end];
        self.rest = self.rest[end..];
        return word;
    }
};

/// Whether `text` matches a pattern with * for any characters and ? for one. Capitals matter,
/// as they do to ssh when it reads Host lines.
pub fn matches(pattern: []const u8, text: []const u8) bool {
    if (pattern.len == 0) return text.len == 0;
    if (pattern[0] == '*') {
        for (0..text.len + 1) |start| if (matches(pattern[1..], text[start..])) return true;
        return false;
    }
    if (text.len == 0) return false;
    if (pattern[0] != '?' and pattern[0] != text[0]) return false;
    return matches(pattern[1..], text[1..]);
}

/// Whether a Host line applies to the name: one of its patterns matches, and none that
/// starts with ! does.
fn blockApplies(patterns: []const u8, name: []const u8) bool {
    var words: Words = .{ .rest = patterns };
    var any = false;
    while (words.next()) |pattern| {
        if (pattern.len > 0 and pattern[0] == '!') {
            if (matches(pattern[1..], name)) return false;
        } else if (matches(pattern, name)) any = true;
    }
    return any;
}

/// A name to list: one that ssh can connect to by name, not a pattern and not an option.
fn isListable(pattern: []const u8) bool {
    if (pattern.len == 0 or pattern[0] == '!' or pattern[0] == '-') return false;
    return std.mem.indexOfAny(u8, pattern, "*?%") == null;
}

/// HostName may contain %h for the name, and %% for a percent sign.
fn expandAddress(value: []const u8, name: []const u8, buffer: []u8) ?[]const u8 {
    var length: usize = 0;
    var index: usize = 0;
    while (index < value.len) : (index += 1) {
        var piece: []const u8 = value[index .. index + 1];
        if (value[index] == '%' and index + 1 < value.len) {
            index += 1;
            piece = switch (value[index]) {
                'h' => name,
                '%' => "%",
                else => value[index - 1 .. index + 1],
            };
        }
        if (length + piece.len > buffer.len) return null;
        @memcpy(buffer[length..][0..piece.len], piece);
        length += piece.len;
    }
    return buffer[0..length];
}

/// Fills in the HostName, User and Port of one host from the whole file.
fn describe(text: []const u8, host: *Host) void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    // Lines before the first Host apply to every host.
    var applies = true;
    var have_address = false;
    var have_user = false;
    var have_port = false;
    const name = host.name.slice();
    while (lines.next()) |raw| {
        const line = splitLine(raw) orelse continue;
        if (std.ascii.eqlIgnoreCase(line.keyword, "Host")) {
            applies = blockApplies(line.arguments, name);
            continue;
        }
        if (std.ascii.eqlIgnoreCase(line.keyword, "Match")) {
            applies = false;
            continue;
        }
        if (!applies) continue;
        var words: Words = .{ .rest = line.arguments };
        const value = words.next() orelse continue;
        if (!have_address and std.ascii.eqlIgnoreCase(line.keyword, "HostName")) {
            var buffer: [128]u8 = undefined;
            have_address = host.address.set(expandAddress(value, name, &buffer) orelse continue);
        } else if (!have_user and std.ascii.eqlIgnoreCase(line.keyword, "User")) {
            have_user = host.user.set(value);
        } else if (!have_port and std.ascii.eqlIgnoreCase(line.keyword, "Port")) {
            host.port = std.fmt.parseInt(u16, value, 10) catch continue;
            have_port = true;
        }
    }
    if (!have_address) _ = host.address.set(name);
}

/// Reads the hosts of a configuration file's text, each name once, in the order of the file.
pub fn parse(text: []const u8, hosts: *Hosts) void {
    hosts.* = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = splitLine(raw) orelse continue;
        if (!std.ascii.eqlIgnoreCase(line.keyword, "Host")) continue;
        var words: Words = .{ .rest = line.arguments };
        while (words.next()) |pattern| {
            if (!isListable(pattern) or hosts.find(pattern) != null) continue;
            if (hosts.count == max_hosts) {
                hosts.left_out += 1;
                continue;
            }
            var host: Host = .{};
            if (!host.name.set(pattern)) continue;
            hosts.hosts[hosts.count] = host;
            hosts.count += 1;
        }
    }
    for (hosts.hosts[0..hosts.count]) |*host| describe(text, host);
}

/// Where the host is, as the list shows it: "user@address", with ":port" when it isn't 22.
pub fn destination(host: *const Host, buffer: []u8) []const u8 {
    const user = host.user.slice();
    const at = if (user.len > 0) "@" else "";
    if (host.port == default_port) return std.fmt.bufPrint(buffer, "{s}{s}{s}", .{ user, at, host.address.slice() }) catch host.address.slice();
    return std.fmt.bufPrint(buffer, "{s}{s}{s}:{d}", .{ user, at, host.address.slice(), host.port }) catch host.address.slice();
}

// Too large for the stack.
var test_hosts: Hosts = .{};

const example =
    \\# Saved connections
    \\Host workshop
    \\    HostName 192.0.2.10
    \\    User pi
    \\
    \\Host media media-alias
    \\    HostName=media.example.org
    \\    Port = 2222
    \\
    \\Host *.example.org !secret.example.org
    \\    User demo
    \\
    \\Host build
    \\    HostName %h.example.org
    \\    User "build bot"
    \\
    \\Host workshop
    \\    User ignored
    \\
    \\Match host media
    \\    User ignored
    \\
    \\Host *
    \\    User fallback
    \\    Port 22
    \\
;

test "hosts are listed once, without patterns, with the values ssh would use" {
    const hosts = &test_hosts;
    parse(example, hosts);
    try std.testing.expectEqual(4, hosts.count);
    const workshop = &hosts.hosts[hosts.find("workshop").?];
    try std.testing.expectEqualStrings("192.0.2.10", workshop.address.slice());
    try std.testing.expectEqualStrings("pi", workshop.user.slice());
    try std.testing.expectEqual(22, workshop.port);
    const media = &hosts.hosts[hosts.find("media").?];
    try std.testing.expectEqualStrings("media.example.org", media.address.slice());
    try std.testing.expectEqual(2222, media.port);
    // Match blocks are left out; the user comes from Host *.
    try std.testing.expectEqualStrings("fallback", media.user.slice());
    const alias = &hosts.hosts[hosts.find("media-alias").?];
    // One block can name several hosts.
    try std.testing.expectEqualStrings("media.example.org", alias.address.slice());
    const build = &hosts.hosts[hosts.find("build").?];
    try std.testing.expectEqualStrings("build.example.org", build.address.slice());
    try std.testing.expectEqualStrings("build bot", build.user.slice());
}

test "patterns match with * and ?, and capitals matter" {
    try std.testing.expect(matches("*", "anything"));
    try std.testing.expect(matches("*.example.org", "Media.example.org"));
    try std.testing.expect(!matches("*.example.org", "media.Example.org"));
    try std.testing.expect(!matches("*.example.org", "example.org"));
    try std.testing.expect(matches("node-?", "node-1"));
    try std.testing.expect(!matches("node-?", "node-10"));
    try std.testing.expect(blockApplies("*.example.org !secret.example.org", "media.example.org"));
    try std.testing.expect(!blockApplies("*.example.org !secret.example.org", "secret.example.org"));
}

test "a comment after the values isn't a host, a user or an address" {
    const hosts = &test_hosts;
    parse("Host attic # the old server\n  HostName 192.0.2.40 # wired\n  User \"#1\"\nHost * # all\n", hosts);
    try std.testing.expectEqual(1, hosts.count);
    try std.testing.expectEqualStrings("attic", hosts.hosts[0].name.slice());
    try std.testing.expectEqualStrings("192.0.2.40", hosts.hosts[0].address.slice());
    try std.testing.expectEqualStrings("#1", hosts.hosts[0].user.slice());
}

test "an empty file, a file of patterns and a broken line list nothing and don't fail" {
    const hosts = &test_hosts;
    parse("", hosts);
    try std.testing.expectEqual(0, hosts.count);
    parse("Host * !x\n  User a\nHost\nPort\n= \n\"\n", hosts);
    try std.testing.expectEqual(0, hosts.count);
    parse("Host -oProxyCommand=x %h one\r\n  Port 99999\r\n", hosts);
    try std.testing.expectEqual(1, hosts.count);
    try std.testing.expectEqual(22, hosts.hosts[0].port);
}

test "a full list counts what it left out" {
    var text: [max_hosts * 16 + 64]u8 = undefined;
    var length: usize = 0;
    for (0..max_hosts + 2) |number| length += (std.fmt.bufPrint(text[length..], "Host h{d}\n", .{number}) catch unreachable).len;
    parse(text[0..length], &test_hosts);
    try std.testing.expectEqual(max_hosts, test_hosts.count);
    try std.testing.expectEqual(2, test_hosts.left_out);
}

test "the destination shows the user and a port other than 22" {
    const hosts = &test_hosts;
    parse(example, hosts);
    var buffer: [128]u8 = undefined;
    try std.testing.expectEqualStrings("pi@192.0.2.10", destination(&hosts.hosts[hosts.find("workshop").?], &buffer));
    try std.testing.expectEqualStrings("fallback@media.example.org:2222", destination(&hosts.hosts[hosts.find("media").?], &buffer));
    parse("Host bare\n", hosts);
    try std.testing.expectEqualStrings("bare", destination(&hosts.hosts[0], &buffer));
}

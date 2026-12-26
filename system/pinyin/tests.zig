//! The kit's client with a whole Pinyin program, where a stand-in takes the place of librime: how
//! it starts, stays alone, ends, and what the client does when it fails.

const std = @import("std");
const kit = @import("kit");
const stand_in: []const u8 = @import("paths").stand_in;

const Client = kit.pinyin_client.Client;
const Map = std.process.Environ.Map;
const io = std.testing.io;

/// How long the program may take for something before a test fails.
const patience_ms = 10_000;
const nihao = "\u{4f60}\u{597d}";

/// A home of its own, and a script that starts the stand-in for it.
const Home = struct {
    directory: std.testing.TmpDir,
    environment: Map,

    fn init(self: *Home, behaviour: []const u8, idle_ms: u32) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}), .environment = .init(std.testing.allocator) };
        var folder_buffer: [64]u8 = undefined;
        // From the working folder: the whole name can be too long for a socket.
        const folder = try std.fmt.bufPrint(&folder_buffer, ".zig-cache/tmp/{s}", .{self.directory.sub_path});
        try self.environment.put("HOME", folder);
        var script_buffer: [2048]u8 = undefined;
        const script = try std.fmt.bufPrint(&script_buffer,
            \\#!/bin/sh
            \\unset XDG_RUNTIME_DIR XDG_STATE_HOME XDG_DATA_HOME QUBIX_HOME
            \\export HOME='{s}' QUBIX_STAND_IN='{s}' QUBIX_STAND_IN_IDLE='{d}'
            \\exec '{s}'
            \\
        , .{ folder, behaviour, idle_ms, stand_in });
        try self.directory.dir.writeFile(io, .{ .sub_path = "start", .data = script, .flags = .{ .permissions = .fromMode(0o700) } });
        var path_buffer: [80]u8 = undefined;
        try self.environment.put("QUBIX_PINYIN", try std.fmt.bufPrint(&path_buffer, "{s}/start", .{folder}));
    }

    fn deinit(self: *Home) void {
        self.environment.deinit();
        self.directory.cleanup();
    }

    fn has(self: *Home, path: []const u8) bool {
        self.directory.dir.access(io, path, .{}) catch return false;
        return true;
    }
};

const socket = ".local/state/qubix/pinyin.sock";

/// Lets the client work until it has nothing to wait for.
fn settle(client: *Client) !void {
    var waited: u32 = 0;
    while (client.isBusy()) : (waited += 2) {
        _ = client.poll();
        if (waited > patience_ms) return error.TestTimeout;
        try io.sleep(.fromMilliseconds(2), .awake);
    }
}

fn awaitGone(home: *Home, path: []const u8) !void {
    var waited: u32 = 0;
    while (home.has(path)) : (waited += 5) {
        if (waited > patience_ms) return error.TestTimeout;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
}

// Too large for the stack.
var clients: [3]Client = undefined;

test "the first question starts the program, and an answer comes" {
    var home: Home = undefined;
    try home.init("", 400);
    defer home.deinit();
    const client = &clients[0];
    client.* = .{};
    client.open(io, &home.environment);
    defer client.close();
    const number = client.ask("nihao");
    try std.testing.expect(client.isBusy());
    try settle(client);
    try std.testing.expectEqualStrings(nihao, client.answer(number).?[0].text());
    // Only the user can connect and read what was learned.
    for ([_][]const u8{ socket, ".local/share/qubix/rime" }) |path|
        try std.testing.expectEqual(0, (try home.directory.dir.statFile(io, path, .{})).permissions.toMode() & 0o077);
    try awaitGone(&home, socket);
}

test "apps that start it at once share one program, which learns for all" {
    var home: Home = undefined;
    try home.init("", 600);
    defer home.deinit();
    var processes: [clients.len][16]u8 = undefined;
    var lengths: [clients.len]usize = undefined;
    for (&clients) |*client| {
        client.* = .{};
        client.open(io, &home.environment);
        client.wake();
        // The program of the one before can be there already.
        try std.testing.expect(client.state == .starting or client.state == .connected);
    }
    defer for (&clients) |*client| client.close();
    for (&clients, &processes, &lengths) |*client, *process, *length| {
        const number = client.ask("ni");
        try settle(client);
        const words = client.answer(number).?;
        length.* = words[words.len - 1].text().len;
        @memcpy(process[0..length.*], words[words.len - 1].text());
    }
    for (processes[1..], lengths[1..]) |*process, length|
        try std.testing.expectEqualStrings(processes[0][0..lengths[0]], process[0..length]);
    clients[0].learn("\tzhang \u{5f20}\tyu \u{715c}");
    // Its next answer comes after it learned.
    _ = clients[0].ask("z");
    try settle(&clients[0]);
    const number = clients[1].ask("zhangyu");
    try settle(&clients[1]);
    try std.testing.expectEqualStrings("\u{5f20}\u{715c}", clients[1].answer(number).?[0].text());
    try awaitGone(&home, socket);
}

test "it ends when nobody types, and the next letter starts it again with the whole spelling" {
    var home: Home = undefined;
    try home.init("", 60);
    defer home.deinit();
    const client = &clients[0];
    client.* = .{};
    client.open(io, &home.environment);
    defer client.close();
    for (0..3) |_| {
        const number = client.ask("niha");
        try settle(client);
        try std.testing.expect(client.answer(number) != null);
        try awaitGone(&home, socket);
        try io.sleep(.fromMilliseconds(10), .awake);
        const next = client.ask("nihao");
        try settle(client);
        const words = client.answer(next).?;
        try std.testing.expectEqual(5, words[0].letters);
    }
    try std.testing.expectEqual(0, client.failures);
    try awaitGone(&home, socket);
}

test "a crash costs nothing that was typed, and one at each start is given up" {
    for ([_][]const u8{ "once", "crash" }) |behaviour| {
        var home: Home = undefined;
        try home.init(behaviour, 300);
        defer home.deinit();
        const client = &clients[0];
        client.* = .{};
        client.open(io, &home.environment);
        defer client.close();
        const number = client.ask("crash");
        try settle(client);
        if (std.mem.eql(u8, behaviour, "once")) {
            try std.testing.expectEqualStrings(nihao, client.answer(number).?[0].text());
            try awaitGone(&home, socket);
        } else {
            try std.testing.expectEqual(null, client.answer(number));
            try std.testing.expectEqual(.resting, client.state);
        }
    }
}

test "without librime the user is told once, and the program isn't started again" {
    var home: Home = undefined;
    try home.init("missing", 300);
    defer home.deinit();
    for ([_]bool{ true, false }) |is_told| {
        const client = &clients[0];
        client.* = .{};
        client.open(io, &home.environment);
        defer client.close();
        client.wake();
        try settle(client);
        try std.testing.expectEqual(.missing, client.state);
        try std.testing.expectEqual(is_told, client.takeNews());
        try std.testing.expect(!client.takeNews());
        try std.testing.expectEqual(0, client.ask("ni"));
        try std.testing.expect(!home.has(socket));
    }
}

test "a program that isn't there or can't start leaves the typing alone" {
    var home: Home = undefined;
    try home.init("", 300);
    defer home.deinit();
    for ([_][]const u8{ "/nowhere/qubix-pinyin", "/bin/sh", "/usr/bin/true" }) |program| {
        try home.environment.put("QUBIX_PINYIN", program);
        const client = &clients[0];
        client.* = .{};
        client.open(io, &home.environment);
        defer client.close();
        const number = client.ask("ni");
        try settle(client);
        try std.testing.expectEqual(null, client.answer(number));
        try std.testing.expectEqual(.resting, client.state);
    }
}

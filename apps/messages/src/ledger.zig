//! The record of the airtime in the last hour, so that quitting Messages doesn't start the hour again. There is one file for
//! each kind of radio, and only the program that has the radio writes it. A simulated radio has none.
//!
//!     boot 2f1c7a3e-...            the start of the system that the minutes count from
//!     used 734 4000000             the minute, and microseconds of airtime in it
//!     end
//!
//! The minutes are those of the clock that runs since the system started. Nobody can set that one, so a change of the date
//! doesn't matter. After a restart it isn't known how long the device was off, so what was sent before counts as sent at the
//! start. A damaged file counts as an hour in which everything was used.
//!
//! The record is written before a transmission. To write it less often it is ahead of the use by up to two seconds of airtime.

const std = @import("std");
const airtime = @import("airtime.zig");

const Budget = airtime.Budget;
const boot_length = 36;
/// Which start of the system it is: the ID that Linux gives each one.
pub const Start = [boot_length]u8;
const ahead_us = 2_000_000;
const max_size = 256 + Budget.slots * 48;
const header = "# Messages keeps its airtime here, for the limit of an hour.\n";

pub const Ledger = struct {
    io: std.Io,
    path: []const u8,
    /// Which start of the system this is. Null when it can't be read.
    boot: ?Start,
    /// What the file has for each slot of the budget.
    kept: [Budget.slots]struct { minute: u64 = 0, us: u64 = 0 } = @splat(.{}),

    /// Where the record of a radio is. The limit is that of the radio, so the installed Qubix OS and a test copy, whose
    /// QUBIX_HOME differs, share the record in the user's real home. Null without one.
    pub fn pathOf(environment: *const std.process.Environ.Map, kind: airtime.Kind, buffer: []u8) ?[]const u8 {
        const home = environment.get("HOME") orelse return null;
        if (home.len == 0) return null;
        return std.fmt.bufPrint(buffer, "{s}/.local/state/qubix/messages-airtime-{s}", .{ home, if (kind == .lora) "lora" else "sub-ghz" }) catch null;
    }

    pub fn bootId(io: std.Io) ?Start {
        var buffer: [64]u8 = undefined;
        const text = std.Io.Dir.cwd().readFile(io, "/proc/sys/kernel/random/boot_id", &buffer) catch return null;
        return if (text.len < boot_length) null else text[0..boot_length].*;
    }

    fn take(self: *Ledger, text: []const u8, budget: *Budget, now_minute: u64) error{Damaged}!void {
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        var is_same_boot: ?bool = null;
        while (lines.next()) |line| {
            if (line[0] == '#') continue;
            var words = std.mem.splitScalar(u8, line, ' ');
            const name = words.first();
            if (std.mem.eql(u8, name, "end")) return if (is_same_boot == null or lines.next() != null) error.Damaged;
            const value = words.next() orelse return error.Damaged;
            if (std.mem.eql(u8, name, "boot")) {
                if (value.len != boot_length) return error.Damaged;
                is_same_boot = if (self.boot) |*boot| std.mem.eql(u8, value, boot) else false;
                continue;
            }
            if (!std.mem.eql(u8, name, "used")) return error.Damaged;
            const same = is_same_boot orelse return error.Damaged;
            const minute = std.fmt.parseInt(u64, value, 10) catch return error.Damaged;
            const used = std.fmt.parseInt(u64, words.next() orelse return error.Damaged, 10) catch return error.Damaged;
            // Without an ID nothing is known of the time since, so it counts from now.
            const counts_from = if (same) minute else if (self.boot == null) now_minute else 0;
            // The last one may end in the next minute.
            if (counts_from > now_minute + 1) return error.Damaged;
            budget.put(counts_from, used);
        }
        // The end is missing, so something else may be too.
        return error.Damaged;
    }

    /// Adds what was sent before this start of the app. Call it once, before the radio sends.
    pub fn load(self: *Ledger, budget: *Budget, now_ms: u64) void {
        const now_minute = now_ms / airtime.minute_ms;
        var buffer: [max_size]u8 = undefined;
        const text = std.Io.Dir.cwd().readFile(self.io, self.path, &buffer) catch |err| {
            if (err == error.FileNotFound) return;
            std.log.info("the airtime can't be read: {t}", .{err});
            return budget.put(now_minute, budget.limit_us);
        };
        const before = budget.*;
        self.take(text, budget, now_minute) catch {
            std.log.info("the record of the airtime is damaged, so the hour counts as used", .{});
            budget.* = before;
            budget.put(now_minute, budget.limit_us);
        };
    }

    fn write(self: *Ledger, budget: *const Budget, now_minute: u64, ahead: u64) !void {
        var buffer: [max_size]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);
        try out.writeAll(header);
        try out.print("boot {s}\n", .{if (self.boot) |*boot| boot else &@as([boot_length]u8, @splat('-'))});
        var kept = self.kept;
        for (&kept, budget.used_us, budget.minute, 0..) |*slot, used, minute, index| {
            slot.* = .{ .minute = minute, .us = 0 };
            if (!budget.isCurrent(index, now_minute)) continue;
            slot.us = if (minute >= now_minute) (std.math.divCeil(u64, used, ahead) catch unreachable) * ahead else used;
            try out.print("used {d} {d}\n", .{ minute, slot.us });
        }
        try out.writeAll("end\n");
        var file = try std.Io.Dir.cwd().createFileAtomic(self.io, self.path, .{ .make_path = true, .replace = true });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, out.buffered());
        // A device that loses its power must not come back with less.
        try file.file.sync(self.io);
        try file.replace(self.io);
        self.kept = kept;
    }

    /// Makes sure that the file has at least what the budget has. Call it before the transmission starts.
    pub fn keep(self: *Ledger, budget: *const Budget, now_ms: u64) !void {
        const now_minute = now_ms / airtime.minute_ms;
        for (self.kept, budget.used_us, budget.minute, 0..) |slot, used, minute, index| {
            if (!budget.isCurrent(index, now_minute)) continue;
            if (slot.minute == minute and slot.us >= used) continue;
            return self.write(budget, now_minute, ahead_us);
        }
    }

    /// Writes what was really used, when the app ends.
    pub fn finish(self: *Ledger, budget: *const Budget, now_ms: u64) void {
        if (budget.used(now_ms) == 0) return;
        self.write(budget, now_ms / airtime.minute_ms, 1) catch |err| std.log.info("the airtime wasn't saved: {t}", .{err});
    }
};

const minute_ms = airtime.minute_ms;

const TestFolder = struct {
    directory: std.testing.TmpDir,
    buffer: [std.fs.max_path_bytes]u8 = undefined,

    fn ledger(self: *TestFolder, boot: ?u8) !Ledger {
        const io = std.testing.io;
        const folder = self.buffer[0..try self.directory.dir.realPath(io, &self.buffer)];
        const name = "/qubix/airtime";
        @memcpy(self.buffer[folder.len..][0..name.len], name);
        return .{ .io = io, .path = self.buffer[0 .. folder.len + name.len], .boot = if (boot) |byte| @splat(byte) else null };
    }

    /// How much of the path is the folder itself.
    fn homeLength(self: *const TestFolder) usize {
        return std.mem.indexOf(u8, &self.buffer, "/qubix/airtime").?;
    }

    fn put(self: *TestFolder, text: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = "qubix/airtime", .data = text });
    }
};

test "airtime counts after the app starts again, and frees after its hour" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    const start = 500 * minute_ms;
    var first: Budget = .init(.europe, .lora);
    var ledger = try folder.ledger('a');
    ledger.load(&first, start);
    try std.testing.expectEqual(0, first.used(start));
    first.spend(start, 3_000_000);
    try ledger.keep(&first, start);
    // Without the end of the app, such as after a crash, the file is ahead.
    var second: Budget = .init(.europe, .lora);
    var again = try folder.ledger('a');
    again.load(&second, start + 1000);
    try std.testing.expectEqual(4_000_000, second.used(start + 1000));
    ledger.finish(&first, start);
    second = .init(.europe, .lora);
    again.load(&second, start + 1000);
    try std.testing.expectEqual(3_000_000, second.used(start + 1000));
    second = .init(.europe, .lora);
    again.load(&second, start + 61 * minute_ms);
    try std.testing.expectEqual(0, second.used(start + 61 * minute_ms));
}

test "a test copy with a home of its own goes on with the same hour" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    const home = (try folder.ledger('a')).path[0..folder.homeLength()];
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    // Without a home there is no record, and then nothing is sent where there is a limit.
    try environment.put("QUBIX_HOME", home);
    try std.testing.expectEqual(null, Ledger.pathOf(&environment, .lora, &buffer));
    try environment.put("HOME", home);
    const now = 600_000;
    for (std.enums.values(airtime.Kind)) |kind| {
        _ = environment.swapRemove("QUBIX_HOME");
        _ = environment.swapRemove("XDG_STATE_HOME");
        var budget: Budget = .init(.europe, kind);
        var installed: Ledger = .{ .io = std.testing.io, .path = Ledger.pathOf(&environment, kind, &buffer).?, .boot = @splat('a') };
        installed.load(&budget, now);
        try std.testing.expectEqual(budget.limit_us, budget.remaining(now));
        budget.put(10, budget.limit_us);
        try installed.keep(&budget, now);
        // As ./qubix push starts it, and as a shell with other folders would.
        try environment.put("QUBIX_HOME", "/home/ada/qubix-dev/home");
        try environment.put("XDG_STATE_HOME", "/home/ada/elsewhere");
        var other_buffer: [std.fs.max_path_bytes]u8 = undefined;
        var copy: Ledger = .{ .io = std.testing.io, .path = Ledger.pathOf(&environment, kind, &other_buffer).?, .boot = @splat('a') };
        var again: Budget = .init(.europe, kind);
        copy.load(&again, now);
        try std.testing.expectEqual(0, again.remaining(now));
        try std.testing.expect(!again.allows(now, 1));
    }
}

test "small packets don't write the file each time, and it is never behind" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    var budget: Budget = .init(.europe, .lora);
    var ledger = try folder.ledger('a');
    var writes: usize = 0;
    var now: u64 = 100 * minute_ms + 55_000;
    for (0..100) |_| {
        const before = ledger.kept;
        budget.spend(now, 72_000);
        try ledger.keep(&budget, now);
        writes += @intFromBool(!std.meta.eql(before, ledger.kept));
        var other: Budget = .init(.europe, .lora);
        var reader = try folder.ledger('a');
        reader.load(&other, now);
        try std.testing.expect(other.used(now) >= budget.used(now));
        now += 160;
    }
    try std.testing.expect(writes >= 4 and writes <= 8);
}

test "after a restart of the system everything counts from the start" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    var budget: Budget = .init(.europe, .lora);
    var ledger = try folder.ledger('a');
    budget.put(700, 5_000_000);
    budget.put(730, 6_000_000);
    ledger.finish(&budget, 731 * minute_ms);
    var after: Budget = .init(.europe, .lora);
    var restarted = try folder.ledger('b');
    restarted.load(&after, 2 * minute_ms);
    try std.testing.expectEqual(11_000_000, after.used(2 * minute_ms));
    try std.testing.expectEqual(0, after.used(61 * minute_ms));
    // When nobody knows whether it was restarted, it counts from now.
    after = .init(.europe, .lora);
    restarted = try folder.ledger(null);
    restarted.load(&after, 900 * minute_ms);
    try std.testing.expectEqual(11_000_000, after.used(900 * minute_ms));
}

test "a damaged record counts as an hour that is used up, until it has passed" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    try folder.directory.dir.createDirPath(std.testing.io, "qubix");
    const boot = "boot aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n";
    for ([_][]const u8{ "", "end\n", boot, boot ++ "used 5 1\n", boot ++ "used 5\nend\n", boot ++ "used -5 1\nend\n", "used 5 1\n" ++ boot ++ "end\n", boot ++ "used 5 1\nend\nused 6 1\n", boot ++ "used 900 1\nend\n", "boot b\nend\n", "\x00\x00\x00" }) |text| {
        try folder.put(text);
        var budget: Budget = .init(.europe, .lora);
        var ledger = try folder.ledger('a');
        ledger.load(&budget, 100 * minute_ms);
        try std.testing.expectEqual(0, budget.remaining(100 * minute_ms));
        try std.testing.expectEqual(budget.limit_us, budget.remaining(161 * minute_ms));
        // It is a good file again after the next transmission.
        budget.spend(161 * minute_ms, 1);
        try ledger.keep(&budget, 161 * minute_ms);
        var next: Budget = .init(.europe, .lora);
        ledger.load(&next, 161 * minute_ms);
        try std.testing.expect(next.used(161 * minute_ms) > 0 and next.remaining(161 * minute_ms) > 0);
    }
}

test "a record that can't be written says so" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    // A file stands where the folder should be.
    try folder.directory.dir.writeFile(std.testing.io, .{ .sub_path = "qubix", .data = "" });
    var budget: Budget = .init(.europe, .lora);
    var ledger = try folder.ledger('a');
    budget.spend(0, 1);
    if (ledger.keep(&budget, 0)) |_| return error.TestUnexpectedResult else |_| {}
}

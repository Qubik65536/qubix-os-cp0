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
const kit = @import("kit");
const airtime = @import("airtime.zig");

const Budget = airtime.Budget;
const boot_length = 36;
/// Which start of the system it is: the ID that Linux gives each one.
pub const Start = [boot_length]u8;
const ahead_us = 2_000_000;
const max_size = 256 + Budget.slots * 48;
/// No minute has as much as a year of airtime, and all of them together still fit in a number.
const most_us = 365 * 24 * airtime.hour_ms * 1000;
const last_line = "end\n";
const header = "# Messages keeps its airtime here, for the limit of an hour.\n";

/// A number as `write` writes it, so without a sign and other marks that Zig would take.
fn numberOf(word: []const u8) error{Damaged}!u64 {
    for (word) |byte| if (!std.ascii.isDigit(byte)) return error.Damaged;
    return std.fmt.parseInt(u64, word, 10) catch error.Damaged;
}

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

    /// Takes only what `write` writes. Anything else may be the rest of a record that had more airtime.
    fn take(self: *Ledger, text: []const u8, budget: *Budget, now_minute: u64) error{Damaged}!void {
        if (text.len == max_size or !std.mem.endsWith(u8, text, "\n" ++ last_line)) return error.Damaged;
        const rows = text[if (std.mem.startsWith(u8, text, header)) header.len else 0 .. text.len - last_line.len];
        var lines = std.mem.splitScalar(u8, rows[0..rows.len -| 1], '\n');
        const first = lines.first();
        if (first.len != "boot ".len + boot_length or !std.mem.startsWith(u8, first, "boot ")) return error.Damaged;
        const found = first["boot ".len..];
        for (found) |byte| if (!std.ascii.isHex(byte) and byte != '-') return error.Damaged;
        const is_same_boot = if (self.boot) |*boot| std.mem.eql(u8, found, boot) else false;
        // There is a record only when something was sent.
        if (lines.peek() == null) return error.Damaged;
        var is_taken: [Budget.slots]bool = @splat(false);
        while (lines.next()) |line| {
            var words = std.mem.splitScalar(u8, line, ' ');
            if (!std.mem.eql(u8, words.first(), "used")) return error.Damaged;
            const minute = try numberOf(words.next() orelse return error.Damaged);
            const used = try numberOf(words.next() orelse return error.Damaged);
            if (words.next() != null or used == 0 or used > most_us) return error.Damaged;
            const slot: usize = @intCast(minute % Budget.slots);
            if (is_taken[slot]) return error.Damaged;
            is_taken[slot] = true;
            // Without an ID nothing is known of the time since, so it counts from now.
            const counts_from = if (is_same_boot) minute else if (self.boot == null) now_minute else 0;
            // The last one may end in the next minute.
            if (counts_from > now_minute + 1) return error.Damaged;
            budget.put(counts_from, used);
        }
    }

    /// Adds what was sent before this start of the app. Call it once, before the radio sends.
    pub fn load(self: *Ledger, budget: *Budget, now_ms: u64) void {
        const now_minute = now_ms / airtime.minute_ms;
        var buffer: [max_size]u8 = undefined;
        const text = kit.paths.readFile(self.io, .cwd(), self.path, &buffer) catch |err| {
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
        try out.writeAll(last_line);
        const folder = std.Io.Dir.cwd();
        var file = try folder.createFileAtomic(self.io, self.path, .{ .permissions = kit.paths.permissionsFor(self.io, folder, self.path), .make_path = true, .replace = true });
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
    var first: Budget = .init(.europe);
    var ledger = try folder.ledger('a');
    ledger.load(&first, start);
    try std.testing.expectEqual(0, first.used(start));
    first.spend(start, 3_000_000);
    try ledger.keep(&first, start);
    // Without the end of the app, such as after a crash, the file is ahead.
    var second: Budget = .init(.europe);
    var again = try folder.ledger('a');
    again.load(&second, start + 1000);
    try std.testing.expectEqual(4_000_000, second.used(start + 1000));
    ledger.finish(&first, start);
    second = .init(.europe);
    again.load(&second, start + 1000);
    try std.testing.expectEqual(3_000_000, second.used(start + 1000));
    second = .init(.europe);
    again.load(&second, start + 61 * minute_ms);
    try std.testing.expectEqual(0, second.used(start + 61 * minute_ms));
}

test "a record that only the user can read stays private" {
    // Windows has no such rights.
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = std.testing.io;
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    var budget: Budget = .init(.europe);
    budget.spend(0, 3_000_000);
    var ledger = try folder.ledger('a');
    try ledger.keep(&budget, 0);
    try folder.directory.dir.setFilePermissions(io, "qubix/airtime", .fromMode(0o600), .{});
    ledger.finish(&budget, 0);
    try std.testing.expectEqual(0o600, (try folder.directory.dir.statFile(io, "qubix/airtime", .{})).permissions.toMode() & 0o777);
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
        var budget: Budget = .init(.europe);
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
        var again: Budget = .init(.europe);
        copy.load(&again, now);
        try std.testing.expectEqual(0, again.remaining(now));
        try std.testing.expect(!again.allows(now, 1));
    }
}

test "small packets don't write the file each time, and it is never behind" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    var budget: Budget = .init(.europe);
    var ledger = try folder.ledger('a');
    var writes: usize = 0;
    var now: u64 = 100 * minute_ms + 55_000;
    for (0..100) |_| {
        const before = ledger.kept;
        budget.spend(now, 72_000);
        try ledger.keep(&budget, now);
        writes += @intFromBool(!std.meta.eql(before, ledger.kept));
        var other: Budget = .init(.europe);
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
    var budget: Budget = .init(.europe);
    var ledger = try folder.ledger('a');
    budget.put(700, 5_000_000);
    budget.put(730, 6_000_000);
    ledger.finish(&budget, 731 * minute_ms);
    var after: Budget = .init(.europe);
    var restarted = try folder.ledger('b');
    restarted.load(&after, 2 * minute_ms);
    try std.testing.expectEqual(11_000_000, after.used(2 * minute_ms));
    try std.testing.expectEqual(0, after.used(61 * minute_ms));
    // When nobody knows whether it was restarted, it counts from now.
    after = .init(.europe);
    restarted = try folder.ledger(null);
    restarted.load(&after, 900 * minute_ms);
    try std.testing.expectEqual(11_000_000, after.used(900 * minute_ms));
}

test "a record keeps more than an hour after restarts, and none of it is lost" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    // Without a limit the hours before each restart add up in the first minute.
    for ("abcdef", 1..) |boot, starts| {
        var budget: Budget = .init(.new_zealand);
        var ledger = try folder.ledger(boot);
        ledger.load(&budget, 0);
        for (1..51) |minute| {
            budget.spend(minute * minute_ms - 1, 60_000_000);
            try ledger.keep(&budget, minute * minute_ms - 1);
        }
        ledger.finish(&budget, 50 * minute_ms);
        try std.testing.expectEqual(starts * 50 * 60_000_000, budget.used(50 * minute_ms));
    }
}

const test_boot = "boot aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n";
/// Each has all its lines, and one thing that this program never writes.
const damaged_rows = [_][]const u8{
    test_boot ++ "used 100 1 7\nend\n",
    test_boot ++ "used 100 1 \nend\n",
    test_boot ++ "used 100  1\nend\n",
    test_boot ++ "used 100 +1\nend\n",
    test_boot ++ "used 100 1_0\nend\n",
    test_boot ++ "used 100 0\nend\n",
    test_boot ++ "used 100 1\nend",
    test_boot ++ "used 100 1\nend \n",
    test_boot ++ "used 100 1\nend\n\n",
    test_boot ++ "used 100 1\n\nend\n",
    test_boot ++ "used 100 1\r\nend\n",
    test_boot ++ "#sed 100 1\nused 99 1\nend\n",
    test_boot ++ "end\n",
    // Two starts of the system. The second one would let the first row count from another minute.
    test_boot ++ "used 100 1\nboot bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nend\n",
    test_boot ++ test_boot ++ "used 100 300000000\nend\n",
    "boot bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 1\nused 100 1\nend\n",
    "boot bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbzz\nused 100 1\nend\n",
    // The same minute twice, and two minutes that would take each other's place.
    test_boot ++ "used 100 1\nused 100 1\nend\n",
    test_boot ++ "used 100 300000000\nused 38 1\nend\n",
    // More than a minute can have, and together or rounded up more than a number holds.
    test_boot ++ "used 99 18446744073709551615\nused 100 18446744073709551615\nend\n",
    test_boot ++ "used 40 18446744073709551615\nend\n",
    test_boot ++ "used 100 18446744073709551616\nend\n",
};

test "a damaged record counts as an hour that is used up, until it has passed" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    try folder.directory.dir.createDirPath(std.testing.io, "qubix");
    const boot = "boot aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n";
    for ([_][]const u8{ "", "end\n", boot, boot ++ "used 5 1\n", boot ++ "used 5\nend\n", boot ++ "used -5 1\nend\n", "used 5 1\n" ++ boot ++ "end\n", boot ++ "used 5 1\nend\nused 6 1\n", boot ++ "used 900 1\nend\n", "boot b\nend\n", "\x00\x00\x00" } ++ damaged_rows) |text| {
        try folder.put(text);
        var budget: Budget = .init(.europe);
        var ledger = try folder.ledger('a');
        ledger.load(&budget, 100 * minute_ms);
        try std.testing.expectEqual(0, budget.remaining(100 * minute_ms));
        try std.testing.expectEqual(budget.limit_us, budget.remaining(161 * minute_ms));
        // It is a good file again after the next transmission.
        budget.spend(161 * minute_ms, 1);
        try ledger.keep(&budget, 161 * minute_ms);
        var next: Budget = .init(.europe);
        ledger.load(&next, 161 * minute_ms);
        try std.testing.expect(next.used(161 * minute_ms) > 0 and next.remaining(161 * minute_ms) > 0);
    }
}

test "a pipe in the place of the record holds nothing up, and counts as an hour that is used up" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    try folder.directory.dir.createDirPath(std.testing.io, "qubix");
    var budget: Budget = .init(.europe);
    var ledger = try folder.ledger('a');
    var pipes: kit.paths.TestPipes = try .make(std.testing.io, &.{ledger.path});
    ledger.load(&budget, 100 * minute_ms);
    try pipes.expectNoWait();
    try std.testing.expectEqual(0, budget.remaining(100 * minute_ms));
    try std.testing.expectEqual(budget.limit_us, budget.remaining(161 * minute_ms));
}

test "a record that can't be written says so" {
    var folder: TestFolder = .{ .directory = std.testing.tmpDir(.{}) };
    defer folder.directory.cleanup();
    // A file stands where the folder should be.
    try folder.directory.dir.writeFile(std.testing.io, .{ .sub_path = "qubix", .data = "" });
    var budget: Budget = .init(.europe);
    var ledger = try folder.ledger('a');
    budget.spend(0, 1);
    if (ledger.keep(&budget, 0)) |_| return error.TestUnexpectedResult else |_| {}
}

//! The host of an app: where its events come from and where its frames go.
//!
//! Our emulator sets QUBIX_FRAMEBUFFER. Without it the host is Linux, as on the device.

const builtin = @import("builtin");
const std = @import("std");
const events = @import("event.zig");
const PressNames = @import("held_keys.zig").PressNames;
const Input = @import("input.zig").Input;
const Linux = @import("linux.zig").Linux;

const Event = events.Event;

/// Our emulator. Events are lines of text on standard input, frames go into a regular file.
pub const Emulator = struct {
    framebuffer: std.Io.File,
    input: Input,
    /// This app's environment, which the programs it opens get. Null where they inherit it.
    environment: ?*std.process.Environ.Map = null,
    /// Every key passes here, whoever gets it. On Linux the decoder of the keyboard does the same by the code of the key.
    names: PressNames = .{},

    fn open(io: std.Io, path: []const u8) !Emulator {
        return .{
            // Created if missing, so that a test can run an app without the emulator.
            // It shows what is on the screen, so nobody else may read it.
            .framebuffer = try std.Io.Dir.cwd().createFile(io, path, .{
                .read = true,
                .truncate = false,
                .permissions = if (@hasDecl(std.Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file,
            }),
            .input = .{ .file = std.Io.File.stdin() },
        };
    }

    /// The size of the file tells the emulator the render scale.
    fn present(self: *Emulator, io: std.Io, frame: []const u8) !void {
        if (try self.framebuffer.length(io) != frame.len) try self.framebuffer.setLength(io, frame.len);
        try self.framebuffer.writePositionalAll(io, frame, 0);
    }

    fn hasPending(self: *const Emulator) bool {
        return std.mem.indexOfScalar(u8, self.input.unread(), '\n') != null;
    }

    /// The next line, without its end. It stays valid until the next call.
    pub fn nextLine(self: *Emulator, io: std.Io, timeout_ms: ?i64) !?[]const u8 {
        const timeout: std.Io.Timeout = if (timeout_ms) |wait|
            .{ .duration = .{ .raw = .fromMilliseconds(wait), .clock = .awake } }
        else
            .none;
        while (!self.hasPending()) if (!try self.input.fill(io, timeout)) return null;
        const length = std.mem.indexOfScalar(u8, self.input.unread(), '\n').?;
        defer self.input.skip(length + 1);
        return std.mem.trimEnd(u8, self.input.unread()[0..length], "\r");
    }

    /// Reads a line as an event. The release of a key has the name of its press. Whoever calls `nextLine` passes each line here.
    pub fn read(self: *Emulator, line: []const u8) !Event {
        const event = try Event.parse(line);
        return if (event == .key) .{ .key = self.names.follow(event.key) } else event;
    }

    fn next(self: *Emulator, io: std.Io, timeout_ms: ?i64) !?Event {
        const line = try self.nextLine(io, timeout_ms) orelse return null;
        return self.read(line) catch |err| {
            std.log.warn("ignored event \"{s}\": {t}", .{ std.mem.trim(u8, line, "\r"), err });
            return null;
        };
    }
};

pub const Host = union(enum) {
    emulator: Emulator,
    linux: Linux,

    pub fn open(init: std.process.Init) !Host {
        if (init.environ_map.get("QUBIX_FRAMEBUFFER")) |path| {
            var emulator: Emulator = try .open(init.io, path);
            emulator.environment = init.environ_map;
            return .{ .emulator = emulator };
        }
        const linux = Linux.open(init.io, init.gpa, init.environ_map) catch |err| {
            std.log.err("can't use the display and the keyboard of Linux: {t}. On a computer, start this program in the emulator.", .{err});
            return err;
        };
        return .{ .linux = linux };
    }

    pub fn close(self: *Host, io: std.Io) void {
        switch (self.*) {
            .emulator => |*emulator| emulator.framebuffer.close(io),
            .linux => |*linux| linux.close(io),
        }
    }

    fn display(self: *const Host) std.Io.File {
        return switch (self.*) {
            .emulator => |*emulator| emulator.framebuffer,
            .linux => |*linux| linux.framebuffer.file,
        };
    }

    pub const Display = enum { shared, without_locks, covered };

    /// Asks for the display, which apps share and the count of Turn Off or Restart locks for itself (see system/leaving.zig). Whoever
    /// reads or writes it does that only between this and `unshare`, and not at all while it is covered.
    pub fn share(self: *const Host, io: std.Io) Display {
        // There is no count, and a lock would keep the emulator from reading the frame.
        if (builtin.os.tag == .windows) return .without_locks;
        const is_shared = self.display().tryLock(io, .shared) catch return .without_locks;
        return if (is_shared) .shared else .covered;
    }

    pub fn unshare(self: *const Host, io: std.Io, display_is: Display) void {
        if (display_is == .shared) self.display().unlock(io);
    }

    /// Shows the frame, unless the count has the display: the two would take turns on it. Returns whether it is shown.
    /// The lock lasts until the frame is written, so the count can't begin in the middle of it.
    pub fn present(self: *Host, io: std.Io, frame: []const u8) !bool {
        const display_is = self.share(io);
        if (display_is == .covered) return false;
        defer self.unshare(io, display_is);
        switch (self.*) {
            inline else => |*host| try host.present(io, frame),
        }
        return true;
    }

    /// Whether the count has the display. Then nobody sees this app, and a key would change something behind the count.
    pub fn isCovered(self: *const Host, io: std.Io) bool {
        const display_is = self.share(io);
        self.unshare(io, display_is);
        return display_is == .covered;
    }

    /// Whether the count had the display when the key that `next` has just given went down. An app that was busy meanwhile finds no lock
    /// any more. Elsewhere there is no count.
    pub fn wasCovered(self: *const Host, io: std.Io) bool {
        return self.* == .linux and self.linux.wasCovered(io);
    }

    /// Lets the presses that wait do nothing. Elsewhere all events come in one order, so none of them waits.
    pub fn ignorePresses(self: *Host, io: std.Io) void {
        if (self.* == .linux) self.linux.ignorePresses(io);
    }

    /// Whether `next` would return at once.
    pub fn hasPending(self: *const Host) bool {
        switch (self.*) {
            inline else => |*host| return host.hasPending(),
        }
    }

    /// Whether more input has arrived that isn't read yet, or its end.
    pub fn isReady(self: *const Host) bool {
        return switch (self.*) {
            .emulator => |*emulator| emulator.input.isReady(),
            .linux => |*linux| linux.isReady(),
        };
    }

    /// Waits for the next event. Returns nothing when the time is up or the input was no event,
    /// and error.EndOfStream when the host has gone.
    pub fn next(self: *Host, io: std.Io, timeout_ms: ?i64) !?Event {
        switch (self.*) {
            inline else => |*host| return host.next(io, timeout_ms),
        }
    }
};

//! Runs an app: reads messages, hands it the keys, and shows what it draws.
//!
//! An app is any struct with two functions:
//!
//!     pub fn key(self: *App, press: kit.KeyPress) kit.Next
//!     pub fn draw(self: *const App, screen: *kit.Screen, look: kit.Look) void
//!
//! It draws only after something happened, so an app that waits costs nothing.

const std = @import("std");
const messages = @import("message.zig");
const parts = @import("parts.zig");
const screens = @import("screen.zig");
const themes = @import("theme.zig");

/// What an app wants after a key.
pub const Next = enum { go_on, leave };

/// Everything outside the app that changes how it looks.
pub const Look = struct {
    theme: *const themes.Theme,
    status: parts.Status,
};

/// Keeps the theme and the state of the device up to date for the app.
pub const Surroundings = struct {
    theme: themes.Theme,
    status: parts.Status = .{},
    cap: messages.Cap = .none,

    pub fn init() Surroundings {
        return .{ .theme = themes.BuiltIn.default.load() };
    }

    pub fn look(self: *const Surroundings) Look {
        return .{ .theme = &self.theme, .status = self.status };
    }

    /// Takes in a message that isn't a key.
    pub fn update(self: *Surroundings, message: messages.Message) void {
        switch (message) {
            .key => {},
            .battery => |percent| self.status.battery = percent,
            .charging => |on| self.status.charging = on,
            .wifi => |bars| self.status.wifi = bars,
            .clock => |time| self.status.clock = time,
            .cap => |cap| self.cap = cap,
            .theme => |name| self.theme = name.load(),
        }
    }
};

// Large, so they live here and not on the stack.
var screen: screens.Screen = undefined;
var bytes: [screens.size_in_bytes]u8 = undefined;

/// Runs the app until it wants to leave or nobody is listening any more. The environment
/// variable QUBIX_SCREEN names the file the picture goes into.
pub fn run(init: std.process.Init, app: anytype) !void {
    const io = init.io;
    const path = init.environ_map.get("QUBIX_SCREEN") orelse {
        std.log.err("QUBIX_SCREEN is not set. Start this program from the emulator.", .{});
        return error.NoScreen;
    };
    const file = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .write_only });
    defer file.close(io);

    var surroundings: Surroundings = .init();
    var line_buffer: [256]u8 = undefined;
    var input = std.Io.File.stdin().readerStreaming(io, &line_buffer);

    while (true) {
        // Draw once for all the messages that came together.
        if (input.interface.bufferedLen() == 0) {
            app.draw(&screen, surroundings.look());
            screen.toBytes(&bytes);
            try file.writePositionalAll(io, &bytes, 0);
        }
        const line = try input.interface.takeDelimiter('\n') orelse return;
        const message = messages.Message.parse(line) catch |problem| {
            std.log.warn("skipped \"{s}\": {t}", .{ std.mem.trim(u8, line, "\r"), problem });
            continue;
        };
        surroundings.update(message);
        if (message == .key and app.key(message.key) == .leave) return;
    }
}

test "the surroundings follow the messages" {
    var surroundings: Surroundings = .init();
    surroundings.update(.{ .battery = 12 });
    surroundings.update(.{ .theme = .orange });
    try std.testing.expectEqual(12, surroundings.look().status.battery);
    try std.testing.expectEqual(themes.BuiltIn.orange.load().main, surroundings.look().theme.main);
}

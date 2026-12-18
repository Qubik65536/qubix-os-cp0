//! The app runtime: reads events, passes key events to the app, and presents its frames.
//!
//! An app is any struct with two functions:
//!
//!     pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
//!     pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
//!
//! The runtime is event-driven. It renders a frame only after an event, so an idle app
//! doesn't use the CPU.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const themes = @import("theme.zig");
const widgets = @import("widgets.zig");

/// What the runtime does after a key event.
pub const Action = enum { none, quit };

/// What an app needs to render, besides its own state.
pub const Context = struct {
    theme: *const themes.Theme,
    status: widgets.DeviceStatus,
};

/// The state that the host controls: theme, device status and render scale.
pub const Environment = struct {
    theme: themes.Theme,
    status: widgets.DeviceStatus = .{},
    cap: events.Cap = .none,
    scale: u8 = 1,

    pub fn init() Environment {
        return .{ .theme = themes.BuiltIn.default.load() };
    }

    pub fn context(self: *const Environment) Context {
        return .{ .theme = &self.theme, .status = self.status };
    }

    /// Applies any event that isn't a key event.
    pub fn apply(self: *Environment, event: events.Event) void {
        switch (event) {
            .key => {},
            .battery => |percent| self.status.battery = percent,
            .charging => |on| self.status.charging = on,
            .wifi => |bars| self.status.wifi = bars,
            .clock => |time| self.status.clock = time,
            .cap => |cap| self.cap = cap,
            .theme => |name| self.theme = name.load(),
            .scale => |scale| self.scale = scale,
        }
    }
};

// Too large for the stack.
var canvas: canvases.Canvas = .{};
var frame: [canvases.max_frame_size]u8 = undefined;

/// Writes the canvas to the framebuffer file. The size of the file tells the host the scale.
fn present(io: std.Io, framebuffer: std.Io.File) !void {
    const size = canvas.frameSize();
    canvas.encodeRgb565(frame[0..size]);
    if (try framebuffer.length(io) != size) try framebuffer.setLength(io, size);
    try framebuffer.writePositionalAll(io, frame[0..size], 0);
}

/// Runs the app until it quits or the host closes standard input. The environment variable
/// QUBIX_FRAMEBUFFER is the path of the framebuffer file.
pub fn run(init: std.process.Init, app: anytype) !void {
    const io = init.io;
    const path = init.environ_map.get("QUBIX_FRAMEBUFFER") orelse {
        std.log.err("QUBIX_FRAMEBUFFER is not set. Start this program from the emulator.", .{});
        return error.NoFramebuffer;
    };
    const framebuffer = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write });
    defer framebuffer.close(io);

    var environment: Environment = .init();
    var line_buffer: [256]u8 = undefined;
    var input = std.Io.File.stdin().readerStreaming(io, &line_buffer);

    while (true) {
        // Events that arrived together need only one frame.
        if (input.interface.bufferedLen() == 0) {
            canvas.setScale(environment.scale);
            app.render(&canvas, environment.context());
            try present(io, framebuffer);
        }
        const line = try input.interface.takeDelimiter('\n') orelse return;
        const event = events.Event.parse(line) catch |err| {
            std.log.warn("ignored event \"{s}\": {t}", .{ std.mem.trim(u8, line, "\r"), err });
            continue;
        };
        environment.apply(event);
        if (event == .key and app.handleKey(event.key) == .quit) return;
    }
}

test "the environment follows the events" {
    var environment: Environment = .init();
    environment.apply(.{ .battery = 12 });
    environment.apply(.{ .theme = .orange });
    environment.apply(.{ .scale = 2 });
    try std.testing.expectEqual(12, environment.context().status.battery);
    try std.testing.expectEqual(themes.BuiltIn.orange.load().main, environment.context().theme.main);
    try std.testing.expectEqual(2, environment.scale);
}

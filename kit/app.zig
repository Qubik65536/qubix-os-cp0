//! The app runtime: reads events, passes key events to the app, and presents its frames.
//!
//! An app is any struct with two functions:
//!
//!     pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
//!     pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
//!
//! The runtime is event-driven. It renders a frame only after an event, so an idle app
//! doesn't use the CPU. An app that needs time, such as for an animation, has two more:
//!
//!     pub fn tickInterval(self: *const App) ?u32      milliseconds until the next tick, or none
//!     pub fn tick(self: *App, elapsed_ms: u32) void   the time since the last tick

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const Host = @import("host.zig").Host;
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
            .date => |date| self.status.date = date,
            .uptime => |minutes| self.status.uptime = minutes,
            .cap => |cap| self.status.cap = cap,
            .theme => |name| self.theme = name.load(),
            .scale => |scale| self.scale = scale,
        }
    }
};

// Too large for the stack.
var canvas: canvases.Canvas = .{};
var frame: [canvases.max_frame_size]u8 = undefined;

/// Runs the app until it quits or the host has gone.
pub fn run(init: std.process.Init, app: anytype) !void {
    const io = init.io;
    var host: Host = try .open(init);
    defer host.close(io);

    var environment: Environment = .init();
    const has_ticks = comptime @hasDecl(std.meta.Child(@TypeOf(app)), "tick");
    var needs_frame = true;
    // When the app got its last tick, while it wants any.
    var ticked_at: ?i64 = null;
    while (true) {
        // Events that arrived together need only one frame.
        if (needs_frame and !host.hasPending()) {
            canvas.setScale(environment.scale);
            app.render(&canvas, environment.context());
            const size = canvas.frameSize();
            canvas.encodeRgb565(frame[0..size]);
            try host.present(io, frame[0..size]);
            needs_frame = false;
        }
        var timeout_ms: ?i64 = null;
        if (has_ticks) {
            const now = std.Io.Clock.awake.now(io).toMilliseconds();
            if (app.tickInterval()) |interval| {
                const elapsed = now - (ticked_at orelse now);
                if (ticked_at == null) ticked_at = now;
                if (elapsed >= interval) {
                    app.tick(@intCast(elapsed));
                    ticked_at = now;
                    needs_frame = true;
                    continue;
                }
                timeout_ms = interval - elapsed;
            } else ticked_at = null;
        }
        const event = host.next(io, timeout_ms) catch |err| switch (err) {
            error.EndOfStream => return,
            else => return err,
        } orelse continue;
        environment.apply(event);
        if (event == .key and app.handleKey(event.key) == .quit) return;
        needs_frame = true;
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

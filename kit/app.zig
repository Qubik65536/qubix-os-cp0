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
//!
//! `tick` may also return a kit.Action, such as .quit when the shell in Terminal has ended.
//!
//! An app that wants to act before the first event, such as Qubix OS opening an app at once,
//! has `pub fn start(self: *App) kit.Action`.
//!
//! An app that opens other programs can have `pub fn resumed(self: *App, environment:
//! *kit.Environment) void`. It runs each time a program it opened has quit or was paused, so
//! that the app can pick up what the program changed: Files reads the folder again, and the
//! system applies the theme chosen in Settings.
//!
//! An app that keeps programs open, as Qubix OS does, has `pub fn left(self: *App, leave:
//! kit.Leave, id: u32, open: []const kit.OpenProgram) void`. Holding Esc or Tab, or Fn+Tab,
//! then pauses the program in front instead of ending it, and `left` says why and which
//! programs are open. Opening the same program with the same argument brings it back. See
//! child.zig.
//!
//! With QUBIX_CLOCK=manual, time passes only with "tick" events, so a test sees the same
//! frames every time.

const std = @import("std");
const canvases = @import("canvas.zig");
const child = @import("child.zig");
const events = @import("event.zig");
const Host = @import("host.zig").Host;
const settings = @import("settings.zig");
const themes = @import("theme.zig");
const widgets = @import("widgets.zig");

/// What the runtime does after a key event.
pub const Action = union(enum) {
    none,
    quit,
    /// Runs another program in front of this app until it quits, such as an installed app. In
    /// an app that keeps programs open, one that is open already comes back.
    open: Program,
};

/// A program to run, and the one argument it may take, such as the file for Editor to open.
pub const Program = struct {
    path: []const u8,
    argument: ?[]const u8 = null,
};

/// What an app needs to render, besides its own state.
pub const Context = struct {
    theme: *const themes.Theme,
    status: widgets.DeviceStatus,
};

/// The state that the host controls: theme, device status and render scale.
pub const Environment = struct {
    theme: themes.Theme,
    theme_name: themes.BuiltIn = .default,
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
            .theme => |name| {
                self.theme = name.load();
                self.theme_name = name;
            },
            .scale => |scale| self.scale = scale,
            .tick, .sync => {},
        }
    }

    /// The whole state as lines of the protocol, for a program that starts in front of this app.
    pub fn stateLines(self: *const Environment, buffer: *[256]u8) []const u8 {
        const status = self.status;
        const state = [_]events.Event{
            .{ .theme = self.theme_name }, .{ .battery = status.battery }, .{ .charging = status.charging },
            .{ .wifi = status.wifi },      .{ .cap = status.cap },         .{ .clock = status.clock },
            .{ .date = status.date },      .{ .uptime = status.uptime },   .{ .scale = self.scale },
        };
        var length: usize = 0;
        for (state) |event| length += event.print(buffer[length..]).len;
        return buffer[0..length];
    }
};

// Too large for the stack.
var canvas: canvases.Canvas = .{};
var frame: [canvases.max_frame_size]u8 = undefined;

/// Does what the app asked for, and tells it when a program it opened has left the front.
/// Returns true when the app quits.
fn act(io: std.Io, host: *Host, environment: *Environment, app: anytype, action: Action) !bool {
    const App = std.meta.Child(@TypeOf(app));
    const keeps_open = @hasDecl(App, "left");
    const outcome: ?child.Outcome = switch (action) {
        .none => return false,
        .quit => return true,
        .open => |program| child.open(io, host, environment, program, keeps_open) catch |err| switch (err) {
            error.EndOfStream => return true,
            else => failed: {
                std.log.err("can't run {s}: {t}", .{ program.path, err });
                break :failed null;
            },
        },
    };
    if (keeps_open) if (outcome) |done| app.left(done.leave, done.id, child.list());
    if (@hasDecl(App, "resumed")) app.resumed(environment);
    return false;
}

/// Passes the time to the app. Returns true when the app quits.
fn tickApp(io: std.Io, host: *Host, environment: *Environment, app: anytype, elapsed_ms: u32) !bool {
    const App = std.meta.Child(@TypeOf(app));
    if (@typeInfo(@TypeOf(App.tick)).@"fn".return_type.? == Action)
        return act(io, host, environment, app, app.tick(elapsed_ms));
    app.tick(elapsed_ms);
    return false;
}

/// Runs the app until it quits or the host has gone.
pub fn run(init: std.process.Init, app: anytype) !void {
    const io = init.io;
    var host: Host = try .open(init);
    defer host.close(io);
    // Programs kept open end with this app, rather than wait paused for ever.
    defer child.endAll(io);

    var environment: Environment = .init();
    // On the device nothing else sends a theme, so the one chosen in Settings applies. In the
    // emulator its panel chooses the theme.
    var settings_path: [512]u8 = undefined;
    if (host == .linux) if (settings.path(init.environ_map, &settings_path)) |saved|
        environment.apply(.{ .theme = settings.load(io, saved).theme });
    const App = std.meta.Child(@TypeOf(app));
    const has_ticks = comptime @hasDecl(App, "tick");
    const manual_clock = if (init.environ_map.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    if (@hasDecl(App, "start") and try act(io, &host, &environment, app, app.start())) return;
    var needs_frame = true;
    // When the app got its last tick, while it wants any.
    var ticked_at: ?i64 = null;
    // "sync" events still to answer.
    var syncs: usize = 0;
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
        while (syncs > 0 and !host.hasPending()) : (syncs -= 1) {
            // With the tick interval, so that a test sees whether a resting app asks for time.
            var answer: [32]u8 = undefined;
            const interval: ?u32 = if (has_ticks) app.tickInterval() else null;
            const line = if (interval) |ms| std.fmt.bufPrint(&answer, "sync {d}\n", .{ms}) catch unreachable else "sync none\n";
            std.Io.File.stdout().writeStreamingAll(io, line) catch {};
        }
        var timeout_ms: ?i64 = null;
        if (has_ticks and !manual_clock) {
            const now = std.Io.Clock.awake.now(io).toMilliseconds();
            if (app.tickInterval()) |interval| {
                const elapsed = now - (ticked_at orelse now);
                if (ticked_at == null) ticked_at = now;
                if (elapsed >= interval) {
                    if (try tickApp(io, &host, &environment, app, @intCast(elapsed))) return;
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
        if (event == .sync) syncs += 1;
        if (has_ticks and event == .tick and app.tickInterval() != null and try tickApp(io, &host, &environment, app, event.tick)) return;
        // Fn+Tab belongs to the system. On Linux an app reads it from the keyboard too.
        const is_switch_key = event == .key and event.key.function and event.key.is(.tab);
        if (is_switch_key and !@hasDecl(App, "left")) continue;
        if (event == .key and try act(io, &host, &environment, app, app.handleKey(event.key))) return;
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

test "the state is written for a program that starts in front" {
    var environment: Environment = .init();
    environment.apply(.{ .theme = .orange });
    environment.apply(.{ .battery = 12 });
    var buffer: [256]u8 = undefined;
    const lines = environment.stateLines(&buffer);
    try std.testing.expect(std.mem.startsWith(u8, lines, "theme orange\nbattery 12\ncharging off\n"));
    try std.testing.expect(std.mem.endsWith(u8, lines, "scale 1\n"));
}

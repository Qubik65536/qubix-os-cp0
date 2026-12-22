//! A headless run of the real system: GPS keeps recording while Editor is in front.
//!
//!     headless <folder> <walk.nmea> <work folder>
//!
//! The folder holds qubix-system with qubix-gps and qubix-editor beside it. The run records a
//! walk in GPS for 15 seconds of the manual clock, once in front all the time, and once with
//! Editor in front for 10 of them. Then it closes Editor from the switcher and resumes GPS. Both
//! runs must end on the same frame, and a GPS that was paused would show 5 seconds. Editor's
//! unsaved text must be kept as a draft.
//!
//! Then the system opens a stand-in for an official app, which draws over the display. Holding Esc
//! must end it and bring Home back, as it looks after an app that ended by itself.

const std = @import("std");

/// How long a key must be down to go Home, with room to spare.
const hold_ms = 3300;
/// A frame at render scale 1.
const frame_size = 320 * 170 * 2;
/// How long a run may take before the test fails, rather than waiting for ever.
const answer_ms = 20_000;

/// The lines for keys that are pressed one after the other.
fn keys(comptime names: []const []const u8) []const u8 {
    var lines: []const u8 = "";
    for (names) |name| lines = lines ++ "key down " ++ name ++ "\nkey up " ++ name ++ "\n";
    return lines;
}

fn ticks(io: std.Io, input: std.Io.File, count: usize) !void {
    for (0..count) |_| try input.writeStreamingAll(io, "tick 1000\n");
}

/// Waits until the program in front answers "sync", so that its frame shows every event.
fn awaitSync(io: std.Io, output: std.Io.File) !void {
    var seen: [4096]u8 = undefined;
    var length: usize = 0;
    const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(answer_ms), .clock = .awake } };
    while (std.mem.indexOf(u8, seen[0..length], "sync") == null) {
        if (length == seen.len) return error.NoSync;
        const result = try io.operateTimeout(.{ .file_read_streaming = .{ .file = output, .data = &.{seen[length..]} } }, timeout);
        length += try result.file_read_streaming;
    }
}

/// What a run sends to the system.
const Script = enum { in_front, in_front_short, behind_editor };

/// Runs the system with a script and returns the last frame.
fn run(io: std.Io, gpa: std.mem.Allocator, environment: *const std.process.Environ.Map, folder: []const u8, work: []const u8, script: Script, frame: []u8) ![]const u8 {
    const frame_path = try std.fmt.allocPrint(gpa, "{s}/{t}.frame", .{ work, script });
    const system_path = try std.fs.path.join(gpa, &.{ folder, "qubix-system" });
    var map = try environment.clone(gpa);
    defer map.deinit();
    try map.put("QUBIX_FRAMEBUFFER", frame_path);
    try map.put("QUBIX_OPEN", "gps");
    try map.put("QUBIX_CLOCK", "manual");
    var child = try std.process.spawn(io, .{
        .argv = &.{system_path},
        .stdin = .pipe,
        .stdout = .pipe,
        .environ_map = &map,
    });
    errdefer child.kill(io);
    const input = child.stdin.?;
    // Record.
    try input.writeStreamingAll(io, "key down enter\nkey up enter\n");
    switch (script) {
        .in_front => try ticks(io, input, 15),
        .in_front_short => try ticks(io, input, 5),
        .behind_editor => {
            try ticks(io, input, 5);
            // Hold Esc: GPS leaves the front and keeps recording behind Home.
            try input.writeStreamingAll(io, "key down esc\n");
            try io.sleep(.fromMilliseconds(hold_ms), .awake);
            // Search opens Editor. Edit, type, and let a draft be written.
            try input.writeStreamingAll(io, "key up esc\n" ++ comptime keys(&.{ "space", "e", "d", "i", "enter", "enter", "a" }));
            try ticks(io, input, 10);
            // Close Editor in the switcher. GPS takes its place, and Enter resumes it.
            try input.writeStreamingAll(io, "key down fn+tab\nkey up fn+tab\nkey down backspace\nkey up backspace\nkey down enter\nkey up enter\n");
        },
    }
    try input.writeStreamingAll(io, "sync\n");
    try awaitSync(io, child.stdout.?);
    const shown = try std.Io.Dir.cwd().readFile(io, frame_path, frame);
    // The end of its input ends the system, and the apps it keeps open.
    input.close(io);
    child.stdin = null;
    _ = try child.wait(io);
    return shown;
}

/// Opens the official app of a script at the start, holds Esc over it when it says so, and returns
/// the frame of Home after it.
fn runOfficial(io: std.Io, gpa: std.mem.Allocator, environment: *const std.process.Environ.Map, folder: []const u8, work: []const u8, script: []const u8, is_held: bool, frame: []u8) ![]const u8 {
    const cwd = std.Io.Dir.cwd();
    const launcher = try std.fs.path.join(gpa, &.{ work, "launcher" });
    cwd.deleteTree(io, launcher) catch {};
    const entries = try std.fs.path.join(gpa, &.{ launcher, "applications" });
    try cwd.createDirPath(io, entries);
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(gpa, &.{ launcher, "app.sh" }), .data = script });
    const entry = "[Desktop Entry]\nType=Application\nName=Stand-in\nExec=/bin/sh app.sh %U\nTerminal=false\n";
    try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(gpa, &.{ entries, "stand-in.desktop" }), .data = entry });
    const frame_path = try std.fs.path.join(gpa, &.{ launcher, "frame" });
    var map = try environment.clone(gpa);
    defer map.deinit();
    try map.put("QUBIX_FRAMEBUFFER", frame_path);
    try map.put("QUBIX_DESKTOP_ENTRIES", entries);
    try map.put("QUBIX_OPEN", "official:stand-in");
    try map.put("QUBIX_CLOCK", "manual");
    var child = try std.process.spawn(io, .{
        .argv = &.{try std.fs.path.join(gpa, &.{ folder, "qubix-system" })},
        .stdin = .pipe,
        .stdout = .pipe,
        .environ_map = &map,
    });
    errdefer child.kill(io);
    const input = child.stdin.?;
    // The system draws nothing before the app it opens at its start has left the front. And no app
    // answers "sync" while this one is there.
    for (0..answer_ms / 10) |_| {
        const stat: ?std.Io.File.Stat = cwd.statFile(io, frame_path, .{}) catch null;
        if (stat != null and stat.?.size >= frame_size) break;
        try io.sleep(.fromMilliseconds(10), .awake);
    } else return error.NoFrame;
    if (is_held) {
        if (!std.mem.allEqual(u8, try cwd.readFile(io, frame_path, frame), 'x')) return error.OfficialAppDidNotDraw;
        try input.writeStreamingAll(io, "key down esc\n");
        try io.sleep(.fromMilliseconds(hold_ms), .awake);
        try input.writeStreamingAll(io, "key up esc\n");
    }
    try input.writeStreamingAll(io, "sync\n");
    try awaitSync(io, child.stdout.?);
    const shown = try cwd.readFile(io, frame_path, frame);
    input.close(io);
    child.stdin = null;
    _ = try child.wait(io);
    return shown;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.arena.allocator();
    const arguments = try init.minimal.args.toSlice(gpa);
    if (arguments.len != 4) return error.Usage;
    const folder, const walk, const work = .{ arguments[1], arguments[2], arguments[3] };

    // A home of its own, with nothing installed and no settings.
    var environment = try init.environ_map.clone(gpa);
    const home = try std.fs.path.join(gpa, &.{ work, "home" });
    std.Io.Dir.cwd().deleteTree(io, home) catch {};
    try std.Io.Dir.cwd().createDirPath(io, home);
    for ([_][]const u8{ "XDG_STATE_HOME", "XDG_CONFIG_HOME", "QUBIX_LINUX_ROOT" }) |name| _ = environment.swapRemove(name);
    try environment.put("HOME", home);
    try environment.put("QUBIX_HOME", home);
    try environment.put("QUBIX_APPS", try std.fs.path.join(gpa, &.{ work, "apps" }));
    try environment.put("QUBIX_SETTINGS", try std.fs.path.join(gpa, &.{ work, "settings.conf" }));
    try environment.put("QUBIX_GPS", walk);

    var frames: [3][frame_size]u8 = undefined;
    const in_front = try run(io, gpa, &environment, folder, work, .in_front, &frames[0]);
    const short = try run(io, gpa, &environment, folder, work, .in_front_short, &frames[1]);
    const behind = try run(io, gpa, &environment, folder, work, .behind_editor, &frames[2]);
    if (std.mem.eql(u8, in_front, short)) return error.WalkDidNotMove;
    if (!std.mem.eql(u8, in_front, behind)) {
        std.log.err("GPS behind Editor didn't record as GPS in front did. Compare {s}/in_front.frame and {s}/behind_editor.frame.", .{ work, work });
        return error.GpsStoppedBehindEditor;
    }
    // Closed in the switcher, Editor quit as at the end of its input and kept its draft.
    var drafts = std.Io.Dir.cwd().openDir(io, try std.fs.path.join(gpa, &.{ home, ".local/state/qubix/editor" }), .{ .iterate = true }) catch return error.NoDraft;
    defer drafts.close(io);
    var entries = drafts.iterate();
    if (try entries.next(io) == null) return error.NoDraft;

    const after_quit = try runOfficial(io, gpa, &environment, folder, work, "exit 0\n", false, &frames[0]);
    // It draws into the file that stands for the display, which lies in its working folder. It ends
    // after a while by itself, in case the system doesn't end it.
    const drawing = "head -c 108800 /dev/zero | tr '\\0' x | dd of=frame conv=notrunc 2>/dev/null\nfor i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do sleep 1; done\n";
    const after_hold = try runOfficial(io, gpa, &environment, folder, work, drawing, true, &frames[1]);
    if (!std.mem.eql(u8, after_quit, after_hold)) return error.HomeDidNotComeBack;
}

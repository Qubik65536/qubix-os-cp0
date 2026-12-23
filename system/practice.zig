//! What the apps of the tour work with instead of the real thing: a home folder of their own, and
//! samples in place of caps, radios, the camera and the microphone. The system writes them for each
//! example into ~/.local/state/qubix/practice, and gives the app the variables that name them. The kit
//! adds QUBIX_HARDWARE=none. See Program.practice in kit/app.zig.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

/// These show or do the real thing, which the guide says first: Settings changes one setting, and the
/// others only show what is there.
const real_apps = [_][]const u8{ "settings", "terminal", "network", "ssh", "tailscale" };

/// Whether an app practises when it opens during an example. Only the apps of Qubix know the samples.
pub fn practises(app: *const apps.App) bool {
    if (app.isOfficial()) return false;
    for (real_apps) |name| if (std.mem.eql(u8, app.name, name)) return false;
    return for (&apps.bundled) |*built_in| {
        if (std.mem.eql(u8, app.name, built_in.name)) break true;
    } else false;
}

const Sample = struct { path: []const u8, text: []const u8 };

/// The files of each example, from its folder.
const samples = [_]Sample{
    .{ .path = "home/Hello/hello.txt", .text = "This folder belongs to the lesson.\n" },
    .{ .path = "home/notes.md", .text = @embedFile("samples/notes.md") },
    .{ .path = "home/python/hello.py", .text = @embedFile("samples/hello.py") },
    .{ .path = "walk.nmea", .text = @embedFile("samples/walk.nmea") },
    .{ .path = "bursts.rec", .text = @embedFile("samples/bursts.rec") },
    .{ .path = "remote.ir", .text = @embedFile("samples/remote.ir") },
    .{ .path = "tags/note.tag", .text = @embedFile("samples/note.tag") },
    // It names the tag that lies on the reader from the start.
    .{ .path = "tags/field", .text = "note.tag\n" },
    .{ .path = "store/index", .text = @embedFile("samples/store-index") },
    .{ .path = "registry.json", .text = @embedFile("samples/registry.json") },
};

/// The variables whose values are places in the folder of the example.
const places = [_]kit.Variable{
    .{ .name = "QUBIX_HOME", .value = "home" },
    .{ .name = "QUBIX_APPS", .value = "apps" },
    .{ .name = "QUBIX_GPS", .value = "walk.nmea" },
    .{ .name = "QUBIX_RADIO", .value = "bursts.rec" },
    .{ .name = "QUBIX_IR_SIM", .value = "remote.ir" },
    .{ .name = "QUBIX_NFC_SIM", .value = "tags" },
    .{ .name = "QUBIX_STORE", .value = "store" },
    .{ .name = "QUBIX_STORE_OFFICIAL", .value = "registry.json" },
};
/// The others, apart from the sound: see variablesFor.
const values = [_]kit.Variable{
    // A contact that answers, over a radio that isn't there.
    .{ .name = "QUBIX_LORA_SIM", .value = "peer" },
    .{ .name = "QUBIX_CAMERA", .value = "scene" },
};

pub const Practice = struct {
    io: std.Io,
    /// The folder of all examples. The one that runs has a folder in it.
    folder: []const u8,
    /// The user's settings file, so that the apps keep the theme and the clock.
    settings_path: ?[]const u8,
    example: u32 = 0,
    buffer: [places.len * std.fs.max_path_bytes]u8 = undefined,
    variables: [places.len + values.len + 2]kit.Variable = undefined,

    fn write(self: *Practice, sample: Sample) !void {
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const path = try std.fmt.bufPrint(&buffer, "{s}/{d}/{s}", .{ self.folder, self.example, sample.path });
        const cwd = std.Io.Dir.cwd();
        try cwd.createDirPath(self.io, std.fs.path.dirname(path).?);
        try cwd.writeFile(self.io, .{ .sub_path = path, .data = sample.text });
    }

    /// Deletes what the examples before left behind.
    pub fn clear(self: *Practice) void {
        std.Io.Dir.cwd().deleteTree(self.io, self.folder) catch |err| std.log.info("can't delete {s}: {t}", .{ self.folder, err });
    }

    /// Writes the samples for the next example. An app of the last one may still be ending, so each has
    /// a folder of its own. A sample that can't be written is missing in its app, which then has
    /// nothing to show: the variables still keep it away from the hardware.
    pub fn begin(self: *Practice) void {
        self.clear();
        self.example += 1;
        for (samples) |sample| self.write(sample) catch |err| {
            std.log.info("can't write {s} for the lesson: {t}", .{ sample.path, err });
            return;
        };
    }

    /// The variables for an app, valid until the next call.
    pub fn variablesFor(self: *Practice, app: []const u8) []const kit.Variable {
        var count: usize = 0;
        var used: usize = 0;
        for (places) |place| {
            // A folder with a path this long can't be made either.
            const path = std.fmt.bufPrint(self.buffer[used..], "{s}/{d}/{s}", .{ self.folder, self.example, place.value }) catch "";
            used += path.len;
            self.variables[count] = .{ .name = place.name, .value = path };
            count += 1;
        }
        for (values) |variable| {
            self.variables[count] = variable;
            count += 1;
        }
        // Scope's lesson looks for clipping. The others get a tone that comes and goes, as speech does.
        const tone = if (std.mem.eql(u8, app, "scope")) "tone:440:clip" else "tone:220:bursts";
        self.variables[count] = .{ .name = "QUBIX_AUDIO_IN", .value = tone };
        count += 1;
        if (self.settings_path) |path| {
            self.variables[count] = .{ .name = "QUBIX_SETTINGS", .value = path };
            count += 1;
        }
        return self.variables[0..count];
    }
};

fn valueOf(variables: []const kit.Variable, name: []const u8) ?[]const u8 {
    for (variables) |variable| if (std.mem.eql(u8, variable.name, name)) return variable.value;
    return null;
}

test "every app with hardware practises, and those that show the real system don't" {
    for (&apps.bundled) |*app| if (app.kind == .hardware) try std.testing.expect(practises(app));
    for (real_apps) |name| try std.testing.expect(!practises(&.{ .name = name }));
    try std.testing.expect(!practises(&.{ .name = "pocket-dice" }));
}

test "each example gets fresh samples in a folder of its own" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const root = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    const folder = try std.fmt.allocPrint(std.testing.allocator, "{s}/practice", .{root});
    defer std.testing.allocator.free(folder);
    var practice: Practice = .{ .io = io, .folder = folder, .settings_path = "/home/ada/.config/qubix/settings.conf" };
    practice.begin();
    try directory.dir.access(io, "practice/1/home/Hello/hello.txt", .{});
    // What an app did there is gone in the next one.
    try directory.dir.writeFile(io, .{ .sub_path = "practice/1/home/track.gpx", .data = "track" });
    practice.begin();
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "practice/1", .{}));

    // Each place exists, but the folder for apps, which Store would make.
    const variables = practice.variablesFor("gps");
    for (places) |place| {
        const path = valueOf(variables, place.name).?;
        try std.testing.expect(std.mem.startsWith(u8, path, folder));
        if (!std.mem.eql(u8, place.name, "QUBIX_APPS")) try std.Io.Dir.cwd().access(io, path, .{});
    }
    try std.testing.expectEqualStrings("tone:220:bursts", valueOf(variables, "QUBIX_AUDIO_IN").?);
    try std.testing.expectEqualStrings(practice.settings_path.?, valueOf(variables, "QUBIX_SETTINGS").?);
    try std.testing.expectEqualStrings("tone:440:clip", valueOf(practice.variablesFor("scope"), "QUBIX_AUDIO_IN").?);
    practice.clear();
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "practice", .{}));
}

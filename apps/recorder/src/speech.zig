//! Speech to text: runs whisper.cpp's whisper-cli on a saved recording, if this computer has
//! it, and reads its timed segments as they come. Nothing is ever downloaded.
//!
//! QUBIX_WHISPER names the program, "whisper-cli" when unset. The model is the file that
//! QUBIX_WHISPER_MODEL names, else the "speech-model" line of the settings file, else the first
//! that exists of ~/.local/share/whisper/ggml-base.en.bin, ~/.local/share/whisper/ggml-tiny.en.bin
//! and /usr/local/share/whisper/ggml-tiny.en-q5_1.bin, where ~ is QUBIX_HOME, else HOME. The
//! language is the program's default.

const std = @import("std");
const kit = @import("kit");

const Dir = std.Io.Dir;

pub const max_output = 256 * 1024;

pub const Outcome = enum {
    done,
    missing_program,
    missing_model,
    failed,
};

/// The models looked for when none is named, after the home folder.
const home_models = [_][]const u8{ ".local/share/whisper/ggml-base.en.bin", ".local/share/whisper/ggml-tiny.en.bin" };
const system_models = [_][]const u8{"/usr/local/share/whisper/ggml-tiny.en-q5_1.bin"};

/// The value of a "key value" line, such as "speech-model /path/model.bin".
pub fn settingsValue(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (!std.mem.startsWith(u8, trimmed, key) or trimmed.len == key.len) continue;
        if (trimmed[key.len] != ' ' and trimmed[key.len] != '\t') continue;
        return std.mem.trim(u8, trimmed[key.len..], " \t");
    }
    return null;
}

/// Where the program and the model may be. The strings must live as long as the app.
pub const Places = struct {
    program: []const u8 = "whisper-cli",
    model: ?[]const u8 = null,
    /// The text of the settings file.
    settings: ?[]const u8 = null,
    home: ?[]const u8 = null,
    /// PATH. Without it, only starting the program tells whether it is there.
    path: ?[]const u8 = null,
};

pub const Speech = struct {
    io: std.Io,
    places: Places = .{},
    has_program: bool = true,
    model_buffer: [Dir.max_path_bytes]u8 = undefined,
    model_len: usize = 0,
    command: ?kit.Command = null,
    output: [max_output]u8 = undefined,
    output_len: usize = 0,
    /// How long the program has run, for the screen.
    elapsed_ms: u64 = 0,

    pub fn model(self: *const Speech) ?[]const u8 {
        return if (self.model_len == 0) null else self.model_buffer[0..self.model_len];
    }

    pub fn isRunning(self: *const Speech) bool {
        return self.command != null;
    }

    fn setModel(self: *Speech, path: []const u8) bool {
        if (path.len == 0 or path.len > self.model_buffer.len) return false;
        Dir.cwd().access(self.io, path, .{ .read = true }) catch return false;
        @memcpy(self.model_buffer[0..path.len], path);
        self.model_len = path.len;
        return true;
    }

    fn findProgram(self: *const Speech) bool {
        const search = self.places.path orelse return true;
        // A name with a folder in it isn't looked for in PATH.
        if (std.mem.indexOfScalar(u8, self.places.program, '/') != null) {
            Dir.cwd().access(self.io, self.places.program, .{ .execute = true }) catch return false;
            return true;
        }
        var folders = std.mem.tokenizeScalar(u8, search, std.fs.path.delimiter);
        while (folders.next()) |folder| {
            var buffer: [Dir.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ folder, self.places.program }) catch continue;
            Dir.cwd().access(self.io, path, .{ .execute = true }) catch continue;
            return true;
        }
        return false;
    }

    /// What keeps a recording from being transcribed, as far as can be told without trying.
    pub fn missing(self: *const Speech) ?Outcome {
        if (self.model() == null) return .missing_model;
        return if (self.has_program) null else .missing_program;
    }

    /// Finds the program and the model: from the environment, the settings, or where they are
    /// usually put.
    pub fn configure(self: *Speech, places: Places) void {
        self.places = places;
        self.has_program = self.findProgram();
        self.model_len = 0;
        if (places.model) |path| if (self.setModel(path)) return;
        if (places.settings) |settings| if (settingsValue(settings, "speech-model")) |path| if (self.setModel(path)) return;
        if (places.home) |folder| for (home_models) |relative| {
            var buffer: [Dir.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ folder, relative }) catch continue;
            if (self.setModel(path)) return;
        };
        for (system_models) |path| if (self.setModel(path)) return;
    }

    pub fn cancel(self: *Speech) void {
        if (self.command) |*command| command.stop();
        self.command = null;
    }

    /// Waits for the program, which has closed its output, and says how it ended.
    fn end(self: *Speech) Outcome {
        var command = self.command.?;
        self.command = null;
        return if (command.wait() == 0) .done else .failed;
    }

    /// Starts transcribing. Returns an outcome at once when it can't start.
    pub fn start(self: *Speech, wav_path: []const u8) ?Outcome {
        self.cancel();
        // Looks again: the user may have put there what was missing, as the screen says to.
        if (self.missing() != null) self.configure(self.places);
        const model_path = self.model() orelse return .missing_model;
        self.output_len = 0;
        self.elapsed_ms = 0;
        const argv = [_][]const u8{ self.places.program, "-m", model_path, "-f", wav_path, "-np" };
        self.command = kit.Command.start(self.io, &argv, .{}) catch |err| {
            if (err != error.FileNotFound) return .failed;
            self.has_program = false;
            return .missing_program;
        };
        return null;
    }

    /// Reads what the program has written. Returns an outcome once it has ended.
    pub fn poll(self: *Speech, elapsed_ms: u32) ?Outcome {
        const command = if (self.command) |*running| running else return null;
        self.elapsed_ms += elapsed_ms;
        while (true) {
            // Output past the buffer is read and dropped, so that the program never waits.
            var spill: [4096]u8 = undefined;
            const room = if (self.output_len < self.output.len) self.output[self.output_len..] else &spill;
            const got = command.read(room) catch return self.end();
            if (got == 0) return null;
            if (room.ptr != &spill) self.output_len += got;
        }
    }

    pub fn text(self: *const Speech) []const u8 {
        return self.output[0..self.output_len];
    }
};

var test_speech: Speech = undefined;

fn waitFor(speech: *Speech) Outcome {
    for (0..2000) |_| {
        if (speech.poll(5)) |outcome| return outcome;
        std.Io.sleep(speech.io, .fromMilliseconds(5), .awake) catch {};
    }
    return .failed;
}

test "a settings line names the model" {
    try std.testing.expectEqualStrings("/m/base.bin", settingsValue("brightness 70\nspeech-model   /m/base.bin\n", "speech-model").?);
    try std.testing.expectEqual(null, settingsValue("speech-models x\n", "speech-model"));
}

test "without a model or a program, transcription says what is missing" {
    const io = std.testing.io;
    test_speech = .{ .io = io };
    test_speech.configure(.{ .program = "qubix-no-such-program", .model = "/no/such/model.bin", .home = "/no/such/home" });
    try std.testing.expectEqual(Outcome.missing_model, test_speech.start("note.wav").?);
    // Any readable file stands in for the model.
    test_speech.configure(.{ .program = "qubix-no-such-program", .model = "build.zig" });
    try std.testing.expectEqual(Outcome.missing_program, test_speech.start("note.wav").?);
    try std.testing.expect(!test_speech.isRunning());
}

test "a model put there after the app started is found at the next try" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "whisper-cli", .data = "#!/bin/sh\nexit 0\n", .flags = .{ .permissions = .executable_file } });
    var home_buffer: [128]u8 = undefined;
    const home = try std.fmt.bufPrint(&home_buffer, ".zig-cache/tmp/{s}", .{directory.sub_path});
    var program_buffer: [128]u8 = undefined;
    const program = try std.fmt.bufPrint(&program_buffer, "{s}/whisper-cli", .{home});
    test_speech = .{ .io = io };
    test_speech.configure(.{ .program = program, .home = home, .path = home });
    try std.testing.expectEqual(Outcome.missing_model, test_speech.missing().?);
    try directory.dir.createDirPath(io, ".local/share/whisper");
    try directory.dir.writeFile(io, .{ .sub_path = ".local/share/whisper/ggml-base.en.bin", .data = "model" });
    try std.testing.expectEqual(null, test_speech.start("note.wav"));
    try std.testing.expectEqual(Outcome.done, waitFor(&test_speech));
    try std.testing.expectEqual(null, test_speech.missing());
    // By its name alone, the program is looked for in PATH.
    test_speech.configure(.{ .home = home, .path = home });
    try std.testing.expectEqual(null, test_speech.missing());
    test_speech.configure(.{ .home = home, .path = "/no/such/folder" });
    try std.testing.expectEqual(Outcome.missing_program, test_speech.missing().?);
}

test "a program's output is read to the end, and a failure is told apart" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // A stand-in for whisper-cli that prints a segment, and one that fails.
    try directory.dir.writeFile(io, .{ .sub_path = "speaks", .data = "#!/bin/sh\necho '[00:00:00.000 --> 00:00:02.000]  Hello.'\n", .flags = .{ .permissions = .executable_file } });
    try directory.dir.writeFile(io, .{ .sub_path = "fails", .data = "#!/bin/sh\nexit 3\n", .flags = .{ .permissions = .executable_file } });
    var buffer: [256]u8 = undefined;
    const program = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/speaks", .{directory.sub_path});
    test_speech = .{ .io = io };
    test_speech.configure(.{ .program = program, .model = "build.zig" });
    try std.testing.expectEqual(null, test_speech.start("note.wav"));
    try std.testing.expectEqual(Outcome.done, waitFor(&test_speech));
    try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "[00:00:00.000 --> 00:00:02.000]  Hello."));
    var failing: [256]u8 = undefined;
    test_speech.configure(.{ .program = try std.fmt.bufPrint(&failing, ".zig-cache/tmp/{s}/fails", .{directory.sub_path}), .model = "build.zig" });
    try std.testing.expectEqual(null, test_speech.start("note.wav"));
    try std.testing.expectEqual(Outcome.failed, waitFor(&test_speech));
}

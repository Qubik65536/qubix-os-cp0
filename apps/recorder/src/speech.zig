//! Speech to text: runs whisper.cpp's whisper-cli on a saved recording, if this computer has
//! it, and reads its timed segments as they come. Nothing is ever downloaded.
//!
//! QUBIX_WHISPER names the program, "whisper-cli" when unset. The model is the file that
//! QUBIX_WHISPER_MODEL names, else the "speech-model" line of the settings file, else the first
//! that exists of ~/.local/share/whisper/ggml-base.en.bin, ~/.local/share/whisper/ggml-tiny.en.bin
//! and /usr/local/share/whisper/ggml-tiny.en-q5_1.bin. The language is the program's default.

const std = @import("std");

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

pub const Speech = struct {
    io: std.Io,
    program: []const u8 = "whisper-cli",
    model_buffer: [Dir.max_path_bytes]u8 = undefined,
    model_len: usize = 0,
    child: ?std.process.Child = null,
    output: [max_output]u8 = undefined,
    output_len: usize = 0,
    /// How long the program has run, for the screen.
    elapsed_ms: u64 = 0,

    pub fn model(self: *const Speech) ?[]const u8 {
        return if (self.model_len == 0) null else self.model_buffer[0..self.model_len];
    }

    pub fn isRunning(self: *const Speech) bool {
        return self.child != null;
    }

    fn setModel(self: *Speech, path: []const u8) bool {
        if (path.len == 0 or path.len > self.model_buffer.len) return false;
        Dir.cwd().access(self.io, path, .{ .read = true }) catch return false;
        @memcpy(self.model_buffer[0..path.len], path);
        self.model_len = path.len;
        return true;
    }

    /// Finds the program and the model: from the environment, the settings, or where they are
    /// usually put.
    pub fn configure(self: *Speech, program: ?[]const u8, model_path: ?[]const u8, settings_text: ?[]const u8, home: ?[]const u8) void {
        self.program = program orelse "whisper-cli";
        self.model_len = 0;
        if (model_path) |path| if (self.setModel(path)) return;
        if (settings_text) |settings| if (settingsValue(settings, "speech-model")) |path| if (self.setModel(path)) return;
        if (home) |folder| for (home_models) |relative| {
            var buffer: [Dir.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ folder, relative }) catch continue;
            if (self.setModel(path)) return;
        };
        for (system_models) |path| if (self.setModel(path)) return;
    }

    pub fn cancel(self: *Speech) void {
        if (self.child) |*child| child.kill(self.io);
        self.child = null;
    }

    /// Waits for the program, which has closed its output, and says how it ended.
    fn end(self: *Speech) Outcome {
        var child = self.child.?;
        self.child = null;
        const term = child.wait(self.io) catch return .failed;
        return switch (term) {
            .exited => |code| if (code == 0) .done else .failed,
            else => .failed,
        };
    }

    /// Starts transcribing. Returns an outcome at once when it can't start.
    pub fn start(self: *Speech, wav_path: []const u8) ?Outcome {
        self.cancel();
        const model_path = self.model() orelse return .missing_model;
        self.output_len = 0;
        self.elapsed_ms = 0;
        const argv = [_][]const u8{ self.program, "-m", model_path, "-f", wav_path, "-np" };
        self.child = std.process.spawn(self.io, .{ .argv = &argv, .stdin = .ignore, .stdout = .pipe, .stderr = .ignore }) catch |err| {
            return if (err == error.FileNotFound) .missing_program else .failed;
        };
        return null;
    }

    /// Reads what the program has written. Returns an outcome once it has ended.
    pub fn poll(self: *Speech, elapsed_ms: u32) ?Outcome {
        const child = if (self.child) |*running| running else return null;
        self.elapsed_ms += elapsed_ms;
        const file = child.stdout orelse return self.end();
        while (true) {
            const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(1), .clock = .awake } };
            // Output past the buffer is read and dropped, so that the program never waits.
            var spill: [4096]u8 = undefined;
            const room = if (self.output_len < self.output.len) self.output[self.output_len..] else &spill;
            const result = self.io.operateTimeout(.{ .file_read_streaming = .{ .file = file, .data = &.{room} } }, timeout) catch return null;
            const got = result.file_read_streaming catch 0;
            if (got == 0) return self.end();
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
    test_speech.configure("qubix-no-such-program", "/no/such/model.bin", null, "/no/such/home");
    try std.testing.expectEqual(Outcome.missing_model, test_speech.start("note.wav").?);
    // Any readable file stands in for the model.
    test_speech.configure("qubix-no-such-program", "build.zig", null, null);
    try std.testing.expectEqual(Outcome.missing_program, test_speech.start("note.wav").?);
    try std.testing.expect(!test_speech.isRunning());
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
    test_speech.configure(program, "build.zig", null, null);
    try std.testing.expectEqual(null, test_speech.start("note.wav"));
    try std.testing.expectEqual(Outcome.done, waitFor(&test_speech));
    try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "[00:00:00.000 --> 00:00:02.000]  Hello."));
    var failing: [256]u8 = undefined;
    test_speech.configure(try std.fmt.bufPrint(&failing, ".zig-cache/tmp/{s}/fails", .{directory.sub_path}), "build.zig", null, null);
    try std.testing.expectEqual(null, test_speech.start("note.wav"));
    try std.testing.expectEqual(Outcome.failed, waitFor(&test_speech));
}

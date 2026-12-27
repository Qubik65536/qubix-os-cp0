//! Speech to text: runs whisper.cpp's whisper-cli on a part of a saved recording, if this computer
//! has it, and reads its timed segments as they come. The sound goes to the program's standard
//! input, so a long recording needs no copy on the card. Nothing is ever downloaded or sent.
//!
//! QUBIX_WHISPER names the program, "whisper-cli" when unset. It is looked for in PATH and then in
//! ~/.local/share/whisper, where ~ is QUBIX_HOME, else HOME. The model is the file that
//! QUBIX_WHISPER_MODEL names, else the "speech-model" line of the settings file, else the first of
//! model_names that is in ~/.local/share/whisper or /usr/local/share/whisper and fits in the
//! memory. The "speech-language" line names the language that is spoken, such as de.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

const Dir = std.Io.Dir;
const wav = kit.wav;

/// Five minutes of speech are about 10 KB.
pub const max_output = 64 * 1024;

pub const Outcome = enum {
    done,
    missing_program,
    missing_model,
    /// The model probably needs more memory than is free.
    low_memory,
    /// The program can't read the model, such as one whose download was cut short.
    bad_model,
    /// A signal ended the program, as Linux does when the memory is full.
    stopped,
    failed,
    /// Some of what the program wrote is missing.
    incomplete,
    /// The recording gives less sound than it should.
    unreadable,
    /// The transcript has no room for more.
    too_long,
    /// The program found no speech where a text with words is.
    silent,
};

/// Where the program and the models may be, after the home folder and for all users.
const home_folder = ".local/share/whisper";
const system_folder = "/usr/local/share/whisper";

/// The models looked for when none is named, the better ones first. Those with .en only know
/// English, and at the same size they know it better.
const model_names = [_][]const u8{
    "ggml-base.en.bin", "ggml-base.en-q8_0.bin", "ggml-base.en-q5_1.bin",
    "ggml-base.bin",    "ggml-base-q8_0.bin",    "ggml-base-q5_1.bin",
    "ggml-tiny.en.bin", "ggml-tiny.en-q8_0.bin", "ggml-tiny.en-q5_1.bin",
    "ggml-tiny.bin",    "ggml-tiny-q8_0.bin",    "ggml-tiny-q5_1.bin",
};

const mb = 1000 * 1000;

/// What the header of a model tells.
const Model = struct {
    size: u64 = 0,
    /// It knows other languages than English. Null when the file has no such header.
    many_languages: ?bool = null,
    layers: u32 = 0,

    /// The memory it probably needs: its size, and what whisper.cpp's own table says beyond that.
    /// With tiny.en five minutes took 270 MB in a container, and one minute 150 MB on the device.
    fn memory(self: Model) u64 {
        const working: u64 = if (self.layers <= 4) 200 else if (self.layers <= 6) 250 else if (self.layers <= 12) 390 else 700;
        return self.size + working * mb;
    }
};

/// The first word of a model file, "ggml" as a number.
const model_magic = 0x67676d6c;
/// Models for English alone have one word less.
const many_languages_words = 51865;

fn readModel(io: std.Io, path: []const u8) ?Model {
    const file = Dir.cwd().openFile(io, path, .{}) catch return null;
    defer file.close(io);
    var model: Model = .{ .size = file.length(io) catch return null };
    // The magic, and the numbers of words, of places, of states, of heads and of layers.
    var head: [24]u8 = undefined;
    const got = file.readPositionalAll(io, &head, 0) catch return null;
    if (got < head.len or std.mem.readInt(u32, head[0..4], .little) != model_magic) return model;
    model.many_languages = std.mem.readInt(u32, head[4..8], .little) >= many_languages_words;
    model.layers = std.mem.readInt(u32, head[20..24], .little);
    return model;
}

/// The bytes of a line such as "MemAvailable:  198120 kB".
fn memoryLine(text: []const u8, name: []const u8) ?u64 {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, name)) continue;
        var words = std.mem.tokenizeAny(u8, line[name.len..], ": \t");
        return 1024 * (std.fmt.parseInt(u64, words.next() orelse return null, 10) catch return null);
    }
    return null;
}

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
    /// Where Linux tells how much memory is free. Nothing is checked where the file is missing.
    memory: []const u8 = "/proc/meminfo",
};

/// The part of a recording to write down. The file stays open while the program runs.
pub const Sound = struct {
    file: std.Io.File,
    info: wav.Info,
    first: usize,
    frames: usize,
};

/// How much goes to the program at a time: a write as large as the room that a pipe has for sure
/// never waits.
const feed_size = if (builtin.os.tag == .linux) 4096 else 512;

/// How long the program may take to end after it has closed its output.
const end_ms = 5000;

/// The exit code of a program that has ended: 255 when a signal ended it. Null while it still runs,
/// as closing the output isn't yet the end, and the screen must not wait for that.
fn exitCode(command: *kit.Command) ?u8 {
    const id = command.child.id orelse return 255;
    // Windows can't ask in this way, and there a program ends with its output.
    if (builtin.os.tag == .windows) return command.wait();
    const W = std.posix.W;
    var status: c_int = 0;
    const is_known = known: {
        if (builtin.os.tag == .linux) {
            const result = std.os.linux.waitpid(id, &status, W.NOHANG);
            const problem = std.os.linux.errno(result);
            if (problem == .INTR or (problem == .SUCCESS and result == 0)) return null;
            break :known problem == .SUCCESS;
        }
        const result = std.c.waitpid(id, &status, W.NOHANG);
        if (result == 0 or (result < 0 and std.c.errno(result) == .INTR)) return null;
        break :known result > 0;
    };
    // The system has forgotten it now, so nobody may ask again. What is left are its pipes.
    command.child.id = null;
    command.stop();
    const bits: u32 = @bitCast(status);
    return if (is_known and W.IFEXITED(bits)) W.EXITSTATUS(bits) else 255;
}

/// The work can take many minutes. So the screen, the sound and other apps get the processor first,
/// and when the memory is full Linux ends this program rather than one of them.
fn stepBack(io: std.Io, command: *const kit.Command) void {
    if (builtin.os.tag != .linux) return;
    const id = command.child.id orelse return;
    const which_process = 0;
    const lowest = 19;
    _ = std.os.linux.syscall3(.setpriority, which_process, @intCast(id), lowest);
    var path: [48]u8 = undefined;
    const first_to_go = std.fmt.bufPrint(&path, "/proc/{d}/oom_score_adj", .{id}) catch return;
    const file = Dir.cwd().openFile(io, first_to_go, .{ .mode = .write_only }) catch return;
    defer file.close(io);
    file.writeStreamingAll(io, "1000") catch {};
}

pub const Speech = struct {
    io: std.Io,
    places: Places = .{},
    has_program: bool = true,
    program_buffer: [Dir.max_path_bytes]u8 = undefined,
    program_len: usize = 0,
    model_buffer: [Dir.max_path_bytes]u8 = undefined,
    model_len: usize = 0,
    model_info: Model = .{},
    /// Free memory when the work was last prepared.
    free_memory: ?u64 = null,
    command: ?kit.Command = null,
    sound: Sound = undefined,
    /// Bytes of the sound, with its header, that the program has got.
    sent: usize = 0,
    /// The program got all of the sound.
    has_all: bool = false,
    /// The recording gave less sound than its header says.
    is_short: bool = false,
    output: [max_output]u8 = undefined,
    output_len: usize = 0,
    /// The program wrote more than that, and the end is lost.
    is_cut: bool = false,
    /// How long the program has gone on since it closed its output. Null before that.
    ending_ms: ?u32 = null,
    /// How long the program has run, for the screen.
    elapsed_ms: u64 = 0,

    pub fn model(self: *const Speech) ?[]const u8 {
        return if (self.model_len == 0) null else self.model_buffer[0..self.model_len];
    }

    /// The program with its folder, or only its name when nothing looked for it.
    fn program(self: *const Speech) []const u8 {
        return if (self.program_len == 0) self.places.program else self.program_buffer[0..self.program_len];
    }

    pub fn isRunning(self: *const Speech) bool {
        return self.command != null;
    }

    /// The language from the settings, or null to let the model find out. A value that is no code of
    /// a language counts as none.
    fn language(self: *const Speech) ?[]const u8 {
        const value = settingsValue(self.places.settings orelse return null, "speech-language") orelse return null;
        if (value.len < 2 or value.len > 3) return null;
        for (value) |character| if (!std.ascii.isAlphabetic(character)) return null;
        return value;
    }

    /// Whether the settings ask for something that a model for English alone can't do.
    pub fn needsManyLanguages(self: *const Speech) bool {
        return !std.ascii.eqlIgnoreCase(self.language() orelse return false, "en");
    }

    /// What the chosen model probably needs, in bytes.
    pub fn neededMemory(self: *const Speech) u64 {
        return self.model_info.memory();
    }

    fn fits(self: *const Speech, needed: u64) bool {
        return needed <= self.free_memory orelse return true;
    }

    fn setModel(self: *Speech, path: []const u8, info: Model) void {
        @memcpy(self.model_buffer[0..path.len], path);
        self.model_len = path.len;
        self.model_info = info;
    }

    /// Takes a model that the user has named, if it is there.
    fn useNamed(self: *Speech, path: []const u8) bool {
        if (path.len == 0 or path.len > self.model_buffer.len) return false;
        self.setModel(path, readModel(self.io, path) orelse return false);
        return true;
    }

    /// Takes the best model that is there and fits in the memory. When none fits it is the one that
    /// needs least, so that the screen can say what is missing.
    fn findModel(self: *Speech) void {
        var home_buffer: [Dir.max_path_bytes]u8 = undefined;
        const own: ?[]const u8 = if (self.places.home) |home| std.fmt.bufPrint(&home_buffer, "{s}/{s}", .{ home, home_folder }) catch null else null;
        for (model_names) |name| for ([_]?[]const u8{ own, system_folder }) |place| {
            var buffer: [Dir.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ place orelse continue, name }) catch continue;
            if (self.needsManyLanguages() and std.mem.indexOf(u8, name, ".en") != null) continue;
            const info = readModel(self.io, path) orelse continue;
            if (self.fits(info.memory())) return self.setModel(path, info);
            if (self.model_len == 0 or info.memory() < self.model_info.memory()) self.setModel(path, info);
        };
    }

    fn setProgram(self: *Speech, folder: []const u8) bool {
        const path = std.fmt.bufPrint(&self.program_buffer, "{s}/{s}", .{ folder, self.places.program }) catch return false;
        Dir.cwd().access(self.io, path, .{ .execute = true }) catch return false;
        self.program_len = path.len;
        return true;
    }

    fn findProgram(self: *Speech) bool {
        self.program_len = 0;
        const search = self.places.path orelse return true;
        // A name with a folder in it isn't looked for elsewhere.
        if (std.mem.indexOfScalar(u8, self.places.program, '/') != null) {
            Dir.cwd().access(self.io, self.places.program, .{ .execute = true }) catch return false;
            return true;
        }
        var folders = std.mem.tokenizeScalar(u8, search, std.fs.path.delimiter);
        while (folders.next()) |folder| if (self.setProgram(folder)) return true;
        var buffer: [Dir.max_path_bytes]u8 = undefined;
        return self.setProgram(std.fmt.bufPrint(&buffer, "{s}/{s}", .{ self.places.home orelse return false, home_folder }) catch return false);
    }

    /// Memory that programs can have now. Swap counts, as what waits in other apps can go there.
    fn readFreeMemory(self: *const Speech) ?u64 {
        var buffer: [4096]u8 = undefined;
        const table = Dir.cwd().readFile(self.io, self.places.memory, &buffer) catch return null;
        return (memoryLine(table, "MemAvailable") orelse return null) + (memoryLine(table, "SwapFree") orelse 0);
    }

    /// What keeps a recording from being written down, as far as can be told without trying.
    pub fn missing(self: *const Speech) ?Outcome {
        if (self.model() == null) return .missing_model;
        return if (self.has_program) null else .missing_program;
    }

    /// Finds the program and the model: from the environment, the settings, or where they are
    /// usually put.
    pub fn configure(self: *Speech, places: Places) void {
        self.places = places;
        self.free_memory = self.readFreeMemory();
        self.has_program = self.findProgram();
        self.model_len = 0;
        self.model_info = .{};
        if (places.model) |path| if (self.useNamed(path)) return;
        if (places.settings) |settings| if (settingsValue(settings, "speech-model")) |path| if (self.useNamed(path)) return;
        self.findModel();
    }

    /// Looks again before the work, as the user may have put there what was missing. Returns what
    /// keeps it from starting. The memory is an estimate, so the user may insist.
    pub fn prepare(self: *Speech, insist: bool) ?Outcome {
        self.configure(self.places);
        if (self.missing()) |outcome| return outcome;
        if (!insist and !self.fits(self.neededMemory())) return .low_memory;
        return null;
    }

    pub fn cancel(self: *Speech) void {
        if (self.command) |*command| command.stop();
        self.command = null;
    }

    /// Starts the program on a part of a recording. Returns an outcome at once when it can't start.
    pub fn start(self: *Speech, sound: Sound) ?Outcome {
        self.cancel();
        const model_path = self.model() orelse return .missing_model;
        self.sound = sound;
        self.sent = 0;
        self.has_all = false;
        self.is_short = false;
        self.output_len = 0;
        self.is_cut = false;
        self.ending_ms = null;
        // "-" is standard input. One guess at a time instead of five (-bs 1) takes less time and
        // memory, for a few more mistakes.
        // The output is named, as without a name it is that of the sound, and with "-" the program prints no
        // text at all. Nothing is written there, since no kind of file is asked for.
        const plain = [_][]const u8{ self.program(), "-m", model_path, "-f", "-", "-of", "/dev/null", "-np", "-bs", "1" };
        // Without -l the program takes everything for English.
        const with_language = plain ++ [_][]const u8{ "-l", self.language() orelse "auto" };
        const names_language = self.model_info.many_languages orelse (self.language() != null);
        const argv: []const []const u8 = if (names_language) &with_language else &plain;
        self.command = kit.Command.start(self.io, argv, .{ .input = true }) catch |err| {
            if (err != error.FileNotFound) return .failed;
            self.has_program = false;
            return .missing_program;
        };
        stepBack(self.io, &self.command.?);
        return null;
    }

    /// Whether the program still waits for sound.
    pub fn isFeeding(self: *const Speech) bool {
        const command = if (self.command) |*running| running else return false;
        return command.child.stdin != null;
    }

    /// Gives the program what its pipe has room for, and closes the pipe after the last sample.
    fn feed(self: *Speech) void {
        const command = &self.command.?;
        if (command.child.stdin == null) return;
        const info = self.sound.info;
        const frame_size = 2 * @as(usize, info.channels);
        const size = self.sound.frames * frame_size;
        const header = wav.headerOf(info.rate, info.channels, @intCast(size));
        while (self.sent < header.len + size) {
            switch (command.room()) {
                .full => return,
                .ready => {},
                // It has ended, and its exit code says why.
                .closed => break,
            }
            var bytes: [feed_size]u8 = undefined;
            const piece: []const u8 = if (self.sent < header.len) header[self.sent..] else piece: {
                const at = self.sent - header.len;
                const wanted = bytes[0..@min(bytes.len, size - at)];
                const got = self.sound.file.readPositionalAll(self.io, wanted, info.data_start + self.sound.first * frame_size + at) catch 0;
                // A file cut short meanwhile, or a card that fails. Silence instead would lose words
                // without a trace.
                if (got < wanted.len) {
                    self.is_short = true;
                    return;
                }
                break :piece wanted;
            };
            command.write(piece) catch break;
            self.sent += piece.len;
        } else self.has_all = true;
        command.closeInput();
    }

    /// Says how the program ended, which has closed its output. Null while it still runs.
    fn end(self: *Speech, elapsed_ms: u32) ?Outcome {
        const waited = if (self.ending_ms) |before| before +| elapsed_ms else 0;
        self.ending_ms = waited;
        const code = exitCode(&self.command.?) orelse {
            if (waited < end_ms) return null;
            self.cancel();
            return .failed;
        };
        self.command = null;
        return switch (code) {
            0 => .done,
            3 => .bad_model,
            255 => .stopped,
            else => .failed,
        };
    }

    /// Hands over sound and reads what the program has written. Returns an outcome once it has ended.
    pub fn poll(self: *Speech, elapsed_ms: u32) ?Outcome {
        if (self.command == null) return null;
        self.elapsed_ms += elapsed_ms;
        if (self.ending_ms != null) return self.end(elapsed_ms);
        self.feed();
        if (self.is_short) {
            self.cancel();
            return .unreadable;
        }
        const command = &self.command.?;
        while (true) {
            // Output past the buffer is read and dropped, so that the program never waits. Its size
            // tells that something is missing.
            var spill: [4096]u8 = undefined;
            const room = if (self.output_len < self.output.len) self.output[self.output_len..] else &spill;
            const got = command.read(room) catch {
                command.closeInput();
                return self.end(0);
            };
            if (got == 0) return null;
            if (room.ptr != &spill) self.output_len += got else self.is_cut = true;
        }
    }

    pub fn text(self: *const Speech) []const u8 {
        return self.output[0..self.output_len];
    }
};

/// The start of a model file for tests: tiny for English, or for many languages.
pub fn testModel(many_languages: bool) [24]u8 {
    var head: [24]u8 = @splat(0);
    std.mem.writeInt(u32, head[0..4], model_magic, .little);
    std.mem.writeInt(u32, head[4..8], if (many_languages) many_languages_words else many_languages_words - 1, .little);
    std.mem.writeInt(u32, head[20..24], 4, .little);
    return head;
}

var test_speech: Speech = undefined;

/// The folder of a test, with a stand-in for whisper-cli, models and a second of sound.
const TestPlace = struct {
    directory: std.testing.TmpDir,
    home_buffer: [128]u8 = undefined,
    home_len: usize = 0,
    memory_buffer: [128]u8 = undefined,

    fn init(self: *TestPlace, script: []const u8) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        self.home_len = (try std.fmt.bufPrint(&self.home_buffer, ".zig-cache/tmp/{s}", .{self.directory.sub_path})).len;
        try self.directory.dir.createDirPath(io, home_folder);
        try self.write(home_folder ++ "/whisper-cli", script);
        try self.directory.dir.writeFile(io, .{ .sub_path = "sound.wav", .data = &(wav.header(16000, 8) ++ [8]u8{ 1, 0, 2, 0, 3, 0, 4, 0 }) });
    }

    fn write(self: *TestPlace, name: []const u8, data: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = data, .flags = .{ .permissions = .executable_file } });
    }

    fn home(self: *const TestPlace) []const u8 {
        return self.home_buffer[0..self.home_len];
    }

    fn places(self: *TestPlace) Places {
        const memory = std.fmt.bufPrint(&self.memory_buffer, "{s}/meminfo", .{self.home()}) catch unreachable;
        return .{ .home = self.home(), .path = "/no/such/folder", .memory = memory };
    }

    fn sound(self: *TestPlace) !Sound {
        const file = try self.directory.dir.openFile(std.testing.io, "sound.wav", .{});
        return .{ .file = file, .info = .{ .rate = 16000, .channels = 1, .data_start = wav.header_size, .data_size = 8 }, .first = 1, .frames = 2 };
    }

    fn run(self: *TestPlace, speech: *Speech) !Outcome {
        const io = std.testing.io;
        const part = try self.sound();
        defer part.file.close(io);
        if (speech.start(part)) |outcome| return outcome;
        for (0..2000) |_| {
            if (speech.poll(5)) |outcome| return outcome;
            io.sleep(.fromMilliseconds(5), .awake) catch {};
        }
        return error.NeverEnded;
    }
};

test "a settings line names the model" {
    try std.testing.expectEqualStrings("/m/base.bin", settingsValue("brightness 70\nspeech-model   /m/base.bin\n", "speech-model").?);
    try std.testing.expectEqual(null, settingsValue("speech-models x\n", "speech-model"));
}

test "a program and a model put there after the app started are found at the next try" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    try place.init("#!/bin/sh\ncat > /dev/null\n");
    defer place.directory.cleanup();
    try place.directory.dir.deleteFile(io, home_folder ++ "/whisper-cli");
    test_speech = .{ .io = io };
    test_speech.configure(place.places());
    try std.testing.expectEqual(Outcome.missing_model, test_speech.prepare(false).?);
    try place.write(home_folder ++ "/ggml-tiny.en.bin", &testModel(false));
    try std.testing.expectEqual(Outcome.missing_program, test_speech.prepare(false).?);
    // Beside the model, or by its name in PATH.
    try place.write(home_folder ++ "/whisper-cli", "#!/bin/sh\ncat > /dev/null\n");
    try std.testing.expectEqual(null, test_speech.prepare(false));
    try std.testing.expectEqual(Outcome.done, try place.run(&test_speech));
    try place.write("whisper-cli", "#!/bin/sh\nexit 7\n");
    var places = place.places();
    places.path = place.home();
    test_speech.configure(places);
    try std.testing.expectEqual(null, test_speech.missing());
    try std.testing.expectEqual(Outcome.failed, try place.run(&test_speech));
    // A name with a folder is only looked for there.
    places.program = "/no/such/whisper-cli";
    test_speech.configure(places);
    try std.testing.expectEqual(Outcome.missing_program, test_speech.missing().?);
}

test "the best model that fits in the memory is taken, and a named one always" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    try place.init("#!/bin/sh\n");
    defer place.directory.cleanup();
    var base = testModel(false);
    std.mem.writeInt(u32, base[20..24], 6, .little);
    try place.write(home_folder ++ "/ggml-base.en.bin", &base);
    try place.write(home_folder ++ "/ggml-tiny.en-q5_1.bin", &testModel(false));
    test_speech = .{ .io = io };
    // Without the file, as on a Mac, nothing is checked.
    test_speech.configure(place.places());
    try std.testing.expect(std.mem.endsWith(u8, test_speech.model().?, "/ggml-base.en.bin"));
    // 225 MB: enough for tiny. Swap counts too.
    try place.write("meminfo", "MemTotal:  400000 kB\nMemAvailable:   200000 kB\nSwapFree:  20000 kB\n");
    try std.testing.expectEqual(null, test_speech.prepare(false));
    try std.testing.expect(std.mem.endsWith(u8, test_speech.model().?, "/ggml-tiny.en-q5_1.bin"));
    // Too little for any: the smallest is named, and the user may insist.
    try place.write("meminfo", "MemAvailable:   100000 kB\n");
    try std.testing.expectEqual(Outcome.low_memory, test_speech.prepare(false).?);
    try std.testing.expect(std.mem.endsWith(u8, test_speech.model().?, "/ggml-tiny.en-q5_1.bin"));
    try std.testing.expectEqual(200 * mb + 24, test_speech.neededMemory());
    try std.testing.expectEqual(102_400_000, test_speech.free_memory.?);
    try std.testing.expectEqual(null, test_speech.prepare(true));
    // One that the user has named stays the one.
    var named: [160]u8 = undefined;
    var places = place.places();
    places.model = try std.fmt.bufPrint(&named, "{s}/{s}/ggml-base.en.bin", .{ place.home(), home_folder });
    test_speech.configure(places);
    try std.testing.expect(std.mem.endsWith(u8, test_speech.model().?, "/ggml-base.en.bin"));
    try std.testing.expectEqual(Outcome.low_memory, test_speech.prepare(false).?);
}

test "the program gets the part of the sound, and the language only for a model of many" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    // Says its arguments but the model's path, and the sound as numbers.
    try place.init("#!/bin/sh\nshift 2\necho \"$@\"\nod -An -v -tu1 | tr -s ' \\n' ' '\n");
    defer place.directory.cleanup();
    try place.write(home_folder ++ "/ggml-tiny.en.bin", &testModel(false));
    test_speech = .{ .io = io };
    test_speech.configure(place.places());
    try std.testing.expectEqual(Outcome.done, try place.run(&test_speech));
    try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "-f - -of /dev/null -np -bs 1\n"));
    // Two samples from the second on, after a header that says so.
    try std.testing.expect(std.mem.indexOf(u8, test_speech.text(), " 100 97 116 97 4 0 0 0 2 0 3 0") != null);
    // English alone doesn't do for German.
    var places = place.places();
    places.settings = "speech-language de\n";
    test_speech.configure(places);
    try std.testing.expect(test_speech.needsManyLanguages());
    try std.testing.expectEqual(Outcome.missing_model, test_speech.missing().?);
    try place.write(home_folder ++ "/ggml-tiny.bin", &testModel(true));
    test_speech.configure(places);
    try std.testing.expectEqual(Outcome.done, try place.run(&test_speech));
    try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "-f - -of /dev/null -np -bs 1 -l de\n"));
    // Nothing named, or nonsense: the model finds out.
    try place.directory.dir.deleteFile(io, home_folder ++ "/ggml-tiny.en.bin");
    places.settings = "speech-language --help\n";
    test_speech.configure(places);
    try std.testing.expect(!test_speech.needsManyLanguages());
    try std.testing.expectEqual(Outcome.done, try place.run(&test_speech));
    try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "-f - -of /dev/null -np -bs 1 -l auto\n"));
}

test "how the program ends tells what went wrong" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    try place.init("#!/bin/sh\n");
    defer place.directory.cleanup();
    try place.write(home_folder ++ "/ggml-tiny.en.bin", &testModel(false));
    test_speech = .{ .io = io };
    test_speech.configure(place.places());
    const Case = struct { script: []const u8, outcome: Outcome };
    for ([_]Case{
        .{ .script = "#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Hello.'\n", .outcome = .done },
        .{ .script = "#!/bin/sh\necho 'error: failed to initialize whisper context' >&2\nexit 3\n", .outcome = .bad_model },
        .{ .script = "#!/bin/sh\nkill -9 $$\n", .outcome = .stopped },
        .{ .script = "#!/bin/sh\nexit 10\n", .outcome = .failed },
    }) |case| {
        try place.write(home_folder ++ "/whisper-cli", case.script);
        try std.testing.expectEqual(case.outcome, try place.run(&test_speech));
        try std.testing.expect(!test_speech.isRunning());
        if (case.outcome == .done) try std.testing.expect(std.mem.startsWith(u8, test_speech.text(), "[00:00:00.000 --> 00:00:02.000]  Hello."));
    }
}

test "the program has the lowest priority, and is the first to go when the memory is full" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    // The sound comes only after the priority is set, so the script waits for its end.
    try place.init("#!/bin/sh\ncat > /dev/null\ncut -d ' ' -f 19 /proc/$$/stat\ncat /proc/$$/oom_score_adj\n");
    defer place.directory.cleanup();
    try place.write(home_folder ++ "/ggml-tiny.en.bin", &testModel(false));
    test_speech = .{ .io = io };
    test_speech.configure(place.places());
    try std.testing.expectEqual(Outcome.done, try place.run(&test_speech));
    try std.testing.expectEqualStrings("19\n1000\n", test_speech.text());
}

test "a program that closes its output and goes on never stops the screen" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var place: TestPlace = undefined;
    try place.init("#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Hello.'\nexec >&-\nsleep 1\nexit 3\n");
    defer place.directory.cleanup();
    try place.write(home_folder ++ "/ggml-tiny.en.bin", &testModel(false));
    test_speech = .{ .io = io };
    test_speech.configure(place.places());
    const part = try place.sound();
    defer part.file.close(io);
    try std.testing.expectEqual(null, test_speech.start(part));
    // Its exit code still counts, although it comes later.
    const outcome = for (0..1000) |_| {
        const before = std.Io.Clock.awake.now(io).toMilliseconds();
        const ended = test_speech.poll(5);
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 900);
        if (ended) |found| break found;
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.NeverEnded;
    try std.testing.expectEqual(Outcome.bad_model, outcome);
    // One that never ends is stopped.
    try place.write(home_folder ++ "/whisper-cli", "#!/bin/sh\nexec >&-\nexec sleep 20\n");
    try std.testing.expectEqual(null, test_speech.start(part));
    while (test_speech.ending_ms == null) try std.testing.expectEqual(null, test_speech.poll(0));
    try std.testing.expectEqual(null, test_speech.poll(end_ms - 1));
    try std.testing.expectEqual(Outcome.failed, test_speech.poll(1).?);
    try std.testing.expect(!test_speech.isRunning());
}

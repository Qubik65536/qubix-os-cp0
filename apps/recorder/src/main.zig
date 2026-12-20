//! Voice recorder: records notes from the microphone, and Timed Notes plays them by sentence.
//!
//! Recordings go to ~/recordings: QUBIX_HOME, else HOME. QUBIX_AUDIO_IN records a WAV file or a
//! tone instead of the microphone, QUBIX_AUDIO_OUT names the player, and QUBIX_WHISPER and
//! QUBIX_WHISPER_MODEL the speech-to-text program and its model. See input.zig, player.zig and
//! speech.zig.

const std = @import("std");
const kit = @import("kit");
const inputs = @import("input.zig");
const Player = @import("player.zig").Player;
const Recorder = @import("recorder.zig").Recorder;

// Too large for the stack: the transcript, the program's output and a file to play back.
var recorder: Recorder = undefined;
var audio_file: [inputs.max_file_size]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const home = environment.get("QUBIX_HOME") orelse environment.get("HOME") orelse ".";
    var folder: [std.Io.Dir.max_path_bytes]u8 = undefined;
    recorder.init(io, try std.fmt.bufPrint(&folder, "{s}/recordings", .{home}), .init(io, environment.get("QUBIX_AUDIO_OUT")));
    recorder.input_spec = environment.get("QUBIX_AUDIO_IN");
    recorder.device_name = environment.get("QUBIX_AUDIO_DEVICE");
    recorder.file_buffer = &audio_file;
    var settings_path: [512]u8 = undefined;
    var settings_text: [kit.settings.max_file_size]u8 = undefined;
    const settings = if (kit.settings.path(environment, &settings_path)) |path|
        std.Io.Dir.cwd().readFile(io, path, &settings_text) catch null
    else
        null;
    recorder.speech.configure(environment.get("QUBIX_WHISPER"), environment.get("QUBIX_WHISPER_MODEL"), settings, environment.get("HOME"));
    // A take still running is saved, and the programs end with the app.
    defer recorder.close();
    try kit.run(init, &recorder);
}

test {
    _ = @import("input.zig");
    _ = @import("player.zig");
    _ = @import("recorder.zig");
    _ = @import("recordings.zig");
    _ = @import("speech.zig");
    _ = @import("transcript.zig");
    _ = @import("wav.zig");
}

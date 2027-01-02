//! Voice recorder: records notes from the microphone, and Timed Notes plays them by sentence.
//!
//! Recordings go to ~/recordings: QUBIX_HOME, else HOME. QUBIX_AUDIO_IN records a WAV file or a
//! tone instead of the microphone, QUBIX_AUDIO_OUT names the player, and QUBIX_WHISPER and
//! QUBIX_WHISPER_MODEL the speech-to-text program and its model. See kit/audio.zig, player.zig,
//! speech.zig and transcriber.zig. Takes are named by the local time: TZ, else /etc/localtime.

const std = @import("std");
const kit = @import("kit");
const Recorder = @import("recorder.zig").Recorder;
const recordings = @import("recordings.zig");

/// The longest file that is played back, in bytes.
const max_file_size = 16 << 20;

// Too large for the stack: the transcript, the program's output and a file to play back.
var recorder: Recorder = undefined;
var audio_file: [max_file_size]u8 = undefined;
var settings_path: [std.Io.Dir.max_path_bytes]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const home = kit.paths.home(environment) orelse ".";
    var folder: [std.Io.Dir.max_path_bytes]u8 = undefined;
    recorder.init(io, try std.fmt.bufPrint(&folder, "{s}/recordings", .{home}), .init(.init(io, environment, recordings.rate, "")));
    recorder.zone = .load(io, environment);
    recorder.input_spec = kit.audio.inputSpec(environment);
    recorder.device_name = environment.get("QUBIX_AUDIO_DEVICE");
    recorder.file_buffer = &audio_file;
    recorder.choices = .init(.recorder, io, environment, &settings_path);
    recorder.may_look = kit.hardware.mayUse(environment);
    var settings_text: [kit.settings.max_file_size + 1]u8 = undefined;
    const settings = if (recorder.choices.path) |path|
        kit.settings.readLines(io, path, &settings_text) catch null
    else
        null;
    recorder.environment = environment;
    recorder.transcriber.speech.configure(.{
        .program = environment.get("QUBIX_WHISPER") orelse "whisper-cli",
        .model = environment.get("QUBIX_WHISPER_MODEL"),
        .settings = settings,
        .home = kit.paths.home(environment),
        .path = environment.get("PATH"),
    });
    // A take still running is saved, and the programs end with the app.
    defer recorder.close();
    try kit.run(init, &recorder);
}

test {
    _ = @import("player.zig");
    _ = @import("recorder.zig");
    _ = @import("recordings.zig");
    _ = @import("speech.zig");
    _ = @import("stretch.zig");
    _ = @import("transcriber.zig");
    _ = @import("transcript.zig");
}

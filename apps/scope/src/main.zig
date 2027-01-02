//! Audio scope: a tuner, a waveform and a spectrum of the microphone, with a shared freeze.
//!
//! QUBIX_AUDIO_IN shows a WAV file or a tone instead of the microphone, such as tone:446 or
//! tone:440:clip. See kit/audio.zig.

const std = @import("std");
const kit = @import("kit");
const scopes = @import("scope.zig");

/// The longest file that is played back, in bytes.
const max_file_size = 16 << 20;

// Too large for the stack: the samples, the spectrum and a file to play back.
var scope: scopes.Scope = undefined;
var audio_file: [max_file_size]u8 = undefined;
var settings_path: [std.Io.Dir.max_path_bytes]u8 = undefined;
var program: std.process.Init = undefined;

/// The microphone that is chosen for this app, or the stand-in.
fn openInput() kit.audio.Input {
    return .openFor(.scope, program.io, program.environ_map, scopes.rate, &audio_file);
}

pub fn main(init: std.process.Init) !void {
    program = init;
    scope.init(init.io, openInput());
    scope.openInput = openInput;
    scope.choices = .init(.scope, init.io, init.environ_map, &settings_path);
    scope.may_look = kit.hardware.mayUse(init.environ_map);
    defer scope.close();
    try kit.run(init, &scope);
}

test {
    _ = @import("fft.zig");
    _ = @import("pitch.zig");
    _ = @import("scope.zig");
}

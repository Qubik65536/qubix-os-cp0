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

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    scope.init(init.io, kit.audio.Input.open(init.io, environment, scopes.rate, &audio_file));
    // The microphone stops with the app.
    defer scope.input.close();
    try kit.run(init, &scope);
}

test {
    _ = @import("fft.zig");
    _ = @import("pitch.zig");
    _ = @import("scope.zig");
}

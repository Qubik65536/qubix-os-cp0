//! Audio scope: a tuner, a waveform and a spectrum of the microphone, with a shared freeze.
//!
//! QUBIX_AUDIO_IN shows a WAV file or a tone instead of the microphone, such as tone:446 or
//! tone:440:clip. See input.zig.

const std = @import("std");
const kit = @import("kit");
const inputs = @import("input.zig");
const scopes = @import("scope.zig");

// Too large for the stack: the samples, the spectrum and a file to play back.
var scope: scopes.Scope = undefined;
var audio_file: [inputs.max_file_size]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    scope.init(init.io, inputs.open(init.io, environment.get("QUBIX_AUDIO_IN"), environment.get("QUBIX_AUDIO_DEVICE"), scopes.rate, &audio_file));
    // The microphone stops with the app.
    defer scope.input.close();
    try kit.run(init, &scope);
}

test {
    _ = @import("fft.zig");
    _ = @import("input.zig");
    _ = @import("pitch.zig");
    _ = @import("scope.zig");
    _ = @import("wav.zig");
}

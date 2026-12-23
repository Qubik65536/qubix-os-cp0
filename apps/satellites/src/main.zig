//! Satellites: the next passes over the user's place, the sky of a pass while it lasts, what can be
//! seen with the eye, and the frequency to tune to.
//!
//! Elements stay in ~/.local/share/qubix/satellites. The app asks celestrak.org for them only when
//! the user does, and needs no network after that. own.txt there holds more of the user's own, and
//! radios.txt their frequencies. The place comes from kit/place.zig.
//!
//! QUBIX_ELEMENTS names one file of elements to use instead, or "sample" for invented satellites,
//! which the emulator also shows when there are no files. QUBIX_CURL names a program for curl.

const std = @import("std");
const kit = @import("kit");
const fetching = @import("fetch.zig");
const library = @import("library.zig");
const Satellites = @import("screen.zig").Satellites;

// Too large for the stack.
var satellites: Satellites = .{};
var fetcher: fetching.Fetcher = undefined;
var folder_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    // A lesson on the device works in an empty folder too.
    const takes_samples = kit.hardware.isEmulated(environment) or !kit.hardware.mayUse(environment);
    const is_manual = if (environment.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    const folder = kit.paths.data(environment, "satellites", &folder_buffer) orelse "";
    fetcher.init(io, folder);
    defer fetcher.stop();
    if (environment.get("QUBIX_CURL")) |program| fetcher.program = program;
    satellites.system = .{ .io = io, .environment = environment, .fetcher = &fetcher };
    satellites.real_clock = !is_manual;
    satellites.zone = .load(io, environment);
    satellites.places = .load(io, environment);
    if (takes_samples) satellites.places.sample = kit.place.sample;
    if (!is_manual) satellites.now = @floatFromInt(std.Io.Clock.real.now(io).toSeconds());
    const source = environment.get("QUBIX_ELEMENTS") orelse "";
    if (std.mem.eql(u8, source, "sample")) {
        satellites.useSamples();
    } else if (source.len > 0) {
        const text = std.Io.Dir.cwd().readFile(io, source, &satellites.file) catch |err| text: {
            std.log.info("can't read {s}: {t}", .{ source, err });
            break :text "";
        };
        satellites.radios.addBuiltIn();
        _ = satellites.library.add(text, .own);
        satellites.restart();
    } else satellites.loadFiles(folder, takes_samples);
    try kit.run(init, &satellites);
}

test {
    _ = @import("deep_space.zig");
    _ = @import("elements.zig");
    _ = @import("fetch.zig");
    _ = @import("library.zig");
    _ = @import("passes.zig");
    _ = @import("radios.zig");
    _ = @import("samples.zig");
    _ = @import("screen.zig");
    _ = @import("sgp4.zig");
}

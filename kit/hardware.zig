//! Whether an app may touch the hardware and the system it runs on: caps, radios, the microphone,
//! serial ports, power switches, package managers, and services with an account, such as Tailscale.
//!
//! On the device it may. In the emulator it may not, also when that computer runs Linux and has such
//! hardware, because someone who tries an app there expects that nothing happens outside of it.
//! QUBIX_HARDWARE decides otherwise: "real" lets an app in the emulator use what the computer has,
//! and "none" keeps an app on the device away from it, as a lesson of the tour does. Turning the
//! computer off is never part of that.

const std = @import("std");

const Map = std.process.Environ.Map;

/// The variables with which an emulator starts a program: ours, and the stock one.
const emulator_variables = [_][]const u8{ "QUBIX_FRAMEBUFFER", "CARDPUTER_FB", "CARDPUTER_INPUT" };

/// Whether an emulator, or a test without a screen, started the program.
pub fn isEmulated(environment: *const Map) bool {
    for (emulator_variables) |name| if (environment.get(name) != null) return true;
    return false;
}

/// Whether the program may open devices, switch power and change the system. A value of
/// QUBIX_HARDWARE that isn't known counts as "none": a typing mistake must not send anything.
pub fn mayUse(environment: *const Map) bool {
    const wanted = environment.get("QUBIX_HARDWARE") orelse "";
    if (wanted.len == 0) return !isEmulated(environment);
    if (std.mem.eql(u8, wanted, "real")) return true;
    if (!std.mem.eql(u8, wanted, "none")) std.log.warn("QUBIX_HARDWARE is real or none, not {s}: no hardware is used", .{wanted});
    return false;
}

/// Whether the program may turn the computer off or restart it. An emulator never may, also with QUBIX_HARDWARE=real: that is there for
/// a microphone or a radio, and an empty battery there is a simulated one.
pub fn mayTurnOff(environment: *const Map) bool {
    return mayUse(environment) and !isEmulated(environment);
}

test "only the device uses its hardware by itself" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expect(mayUse(&environment) and mayTurnOff(&environment));
    try environment.put("QUBIX_HARDWARE", "none");
    try std.testing.expect(!mayUse(&environment) and !mayTurnOff(&environment));
    for (emulator_variables) |name| {
        try environment.put("QUBIX_HARDWARE", "");
        try environment.put(name, "frame");
        try std.testing.expect(isEmulated(&environment));
        try std.testing.expect(!mayUse(&environment));
        try environment.put("QUBIX_HARDWARE", "real");
        try std.testing.expect(mayUse(&environment) and !mayTurnOff(&environment));
        try environment.put("QUBIX_HARDWARE", "none");
        try std.testing.expect(!mayUse(&environment));
        _ = environment.swapRemove(name);
    }
}

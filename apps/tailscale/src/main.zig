//! Tailscale: the devices on the active tailnet, their connection checks, SSH to them, and
//! switching between saved tailnets.

const std = @import("std");
const kit = @import("kit");
const screen = @import("screen.zig");

// Too large for the stack, with each device's checks.
var tailscale: screen.Tailscale = undefined;

/// The emulator would ask the Tailscale of the computer it runs on, and could switch its account.
fn sourceOf(environment: *const std.process.Environ.Map) screen.Source {
    if (environment.get("QUBIX_TAILSCALE_SAMPLE")) |folder| return .{ .sample = folder };
    return if (kit.hardware.mayUse(environment)) .command else .none;
}

pub fn main(init: std.process.Init) !void {
    // Terminal lies beside this app, as every built-in app lies beside the system.
    const folder = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null;
    tailscale.init(init.io, sourceOf(init.environ_map), folder);
    defer tailscale.close();
    try kit.run(init, &tailscale);
}

test "only the device, a sample and an explicit wish give the app something to ask" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(.command, std.meta.activeTag(sourceOf(&environment)));
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try std.testing.expectEqual(.none, std.meta.activeTag(sourceOf(&environment)));
    try environment.put("QUBIX_HARDWARE", "real");
    try std.testing.expectEqual(.command, std.meta.activeTag(sourceOf(&environment)));
    try environment.put("QUBIX_HARDWARE", "none");
    try std.testing.expectEqual(.none, std.meta.activeTag(sourceOf(&environment)));
    try environment.put("QUBIX_TAILSCALE_SAMPLE", "sample");
    try std.testing.expectEqualStrings("sample", sourceOf(&environment).sample);
}

test {
    _ = @import("checks.zig");
    _ = @import("profiles.zig");
    _ = @import("screen.zig");
    _ = @import("status.zig");
}

//! The apps that the home screen and search show.

const kit = @import("kit");

pub const App = struct { icon: kit.Icon, name: []const u8 };

/// Each group is a page of the home screen. These are placeholders until the real apps exist.
pub const groups = [_][]const App{
    &.{
        .{ .icon = .settings, .name = "settings" },
        .{ .icon = .files, .name = "files" },
        .{ .icon = .terminal, .name = "terminal" },
        .{ .icon = .network, .name = "network" },
        .{ .icon = .ssh, .name = "ssh" },
        .{ .icon = .keyboard, .name = "keyboard" },
    },
    &.{
        .{ .icon = .gps, .name = "gps" },
        .{ .icon = .messages, .name = "messages" },
        .{ .icon = .listener, .name = "listener" },
        .{ .icon = .nfc, .name = "nfc" },
    },
};

pub const all = list: {
    var apps: []const App = &.{};
    for (groups) |group| apps = apps ++ group;
    break :list apps;
};

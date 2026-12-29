//! What the Store has to know about Home: the names that Qubix OS uses itself, and how many installed apps
//! Home shows. Both are from system/apps.zig, and the tests of ./qubix compare them.

const std = @import("std");

/// The apps of Qubix OS, also those that a build can leave out, and its two other programs.
const names = [_][]const u8{
    "settings", "files",     "terminal", "network",  "ssh",       "tailscale", "keyboard",       "gps",        "messages",   "listener",    "nfc",
    "infrared", "music",     "camera",   "recorder", "scope",     "tracker",   "store",          "calculator", "satellites", "aircraft",    "radio",
    "editor",   "python",    "ocaml",    "rust",     "go",        "trace",     "bank-shot",      "key-lab",    "snake",      "tank-battle", "road-fighter",
    "starwave", "brickfall", "apex",     "gridlock", "overclock", "catalogue", "christmas-tree", "firework",   "system",     "pinyin",
};

/// Home shows this many installed apps.
pub const room = 96;

/// Whether Qubix OS uses this name itself. Home shows no installed app with such a name.
pub fn isTaken(name: []const u8) bool {
    for (names) |taken| if (std.mem.eql(u8, name, taken)) return true;
    return false;
}

test "the names of Qubix OS are taken, and names like them are free" {
    for ([_][]const u8{ "calculator", "snake", "firework", "catalogue", "system", "pinyin" }) |name| try std.testing.expect(isTaken(name));
    for ([_][]const u8{ "sky-notes", "snake-2", "snak", "" }) |name| try std.testing.expect(!isTaken(name));
}

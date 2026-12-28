//! Where the user is, for the apps that need it, such as Satellites and Aircraft: the last fix that
//! GPS kept, or a place typed by hand. All apps share it, and one screen sets it.
//!
//! Only one program can read a serial port, or each would get a part of the sentences. So GPS writes
//! its fix to a file that only the user can read, and the others read that. Nothing here is sent.
//!
//!     ~/.local/state/qubix/last-fix    "1766361600 51.477900 -0.001500 46": time, place, metres
//!     ~/.config/qubix/place.conf       "use hand" or "use gps", and "place 51.4779 N, 0.0015 W"

const builtin = @import("builtin");
const std = @import("std");
const events = @import("event.zig");
const geo = @import("geo.zig");
const paths = @import("paths.zig");
const TextField = @import("text_field.zig").TextField;
const ui = @import("ui/ui.zig");
const Hint = @import("widgets.zig").Hint;

const Map = std.process.Environ.Map;
const Builder = ui.screens.Builder;
const Hints = ui.bindings.Hints;
const Element = ui.screens.Element;
const Screen = ui.screens.Screen;

const has_files = builtin.os.tag != .freestanding;
const max_file = 512;

/// A place for samples: the Royal Observatory in Greenwich.
pub const sample: geo.Place = .{ .latitude = 51.4779, .longitude = -0.0015, .altitude_km = 0.046 };

pub const Fix = struct {
    place: geo.Place,
    /// Seconds since 1970.
    at: i64,
};

/// Which of the places is used.
pub const Source = enum { gps, hand };

/// A time span in one unit, such as "40 s", "3 min", "2 h" or "5 days".
pub fn writeSpan(seconds: i64, buffer: []u8) []const u8 {
    const span: u64 = @intCast(@max(seconds, 0));
    const minute = 60;
    const hour = 60 * minute;
    const day = 24 * hour;
    const printed = if (span < minute)
        std.fmt.bufPrint(buffer, "{d} s", .{span})
    else if (span < hour)
        std.fmt.bufPrint(buffer, "{d} min", .{span / minute})
    else if (span < 2 * day)
        std.fmt.bufPrint(buffer, "{d} h", .{span / hour})
    else
        std.fmt.bufPrint(buffer, "{d} days", .{span / day});
    return printed catch "";
}

/// Writes a file of the user's alone, whole or not at all.
fn writePrivate(io: std.Io, path: []const u8, text: []const u8) !void {
    var file = try std.Io.Dir.cwd().createFileAtomic(io, path, .{
        .permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600),
        .make_path = true,
        .replace = true,
    });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    try file.replace(io);
}

fn parseFix(text: []const u8) ?Fix {
    var fields = std.mem.tokenizeAny(u8, text, " \r\n");
    const at = std.fmt.parseInt(i64, fields.next() orelse return null, 10) catch return null;
    const latitude = std.fmt.parseFloat(f64, fields.next() orelse return null) catch return null;
    const longitude = std.fmt.parseFloat(f64, fields.next() orelse return null) catch return null;
    const metres = std.fmt.parseFloat(f64, fields.next() orelse "0") catch 0;
    if (!(@abs(latitude) <= 90) or !(@abs(longitude) <= 180)) return null;
    return .{ .at = at, .place = .{ .latitude = latitude, .longitude = longitude, .altitude_km = metres / 1000 } };
}

/// Where GPS keeps its fix. Null without a home folder.
pub fn fixPath(environment: *const Map, buffer: []u8) ?[]const u8 {
    return paths.state(environment, "last-fix", buffer);
}

/// Keeps the fixes of a receiver, without wearing out the card: the first at once, then one a minute
/// while the receiver moves, and one in ten minutes while it doesn't.
pub const FixKeeper = struct {
    path: []const u8 = "",
    last: ?Fix = null,

    const moving_s = 60;
    const resting_s = 600;
    const moved_km = 0.1;

    fn isDue(self: *const FixKeeper, fix: Fix) bool {
        const last = self.last orelse return true;
        const age = fix.at - last.at;
        // The clock may have been set back.
        if (age < 0 or age >= resting_s) return true;
        return age >= moving_s and geo.distanceKm(last.place, fix.place) >= moved_km;
    }

    pub fn offer(self: *FixKeeper, io: std.Io, fix: Fix) void {
        if (self.path.len == 0 or !self.isDue(fix)) return;
        self.last = fix;
        var buffer: [96]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{d} {d:.6} {d:.6} {d:.0}\n", .{ fix.at, fix.place.latitude, fix.place.longitude, fix.place.altitude_km * 1000 }) catch return;
        writePrivate(io, self.path, text) catch |err| std.log.info("fix not kept: {t}", .{err});
    }
};

/// The places that are known, and the one in use.
pub const Places = struct {
    fix: ?Fix = null,
    hand: ?geo.Place = null,
    use: Source = .gps,
    /// Stands in for both while neither is known, in the emulator and in pictures.
    sample: ?geo.Place = null,

    pub const Known = struct {
        place: geo.Place,
        kind: enum { gps, hand, sample },
        /// When the fix was taken.
        at: i64 = 0,
    };

    /// What place.conf has, or nothing when it isn't there. One byte more than `max_file` says that it is too long.
    fn readSettings(io: std.Io, path: []const u8, buffer: *[max_file + 1]u8) ![]const u8 {
        return paths.readFile(io, .cwd(), path, buffer) catch |err| if (err == error.FileNotFound) "" else err;
    }

    fn parseSettings(self: *Places, text: []const u8) void {
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            const space = std.mem.indexOfScalar(u8, line, ' ') orelse continue;
            const value = std.mem.trim(u8, line[space..], " ");
            if (std.mem.eql(u8, line[0..space], "use")) self.use = std.meta.stringToEnum(Source, value) orelse self.use;
            if (std.mem.eql(u8, line[0..space], "place")) self.hand = geo.parse(value) orelse self.hand;
        }
    }

    /// Reads the fix again, which GPS may have renewed.
    pub fn refresh(self: *Places, io: std.Io, environment: *const Map) void {
        if (!has_files) return;
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        var buffer: [max_file + 1]u8 = undefined;
        const text = paths.readFile(io, .cwd(), fixPath(environment, &path) orelse return, &buffer) catch return;
        self.fix = parseFix(paths.wholeLines(text, max_file)) orelse self.fix;
    }

    pub fn load(io: std.Io, environment: *const Map) Places {
        var self: Places = .{};
        if (!has_files) return self;
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        var buffer: [max_file + 1]u8 = undefined;
        if (paths.config(environment, "place.conf", &path)) |place| {
            if (readSettings(io, place, &buffer)) |text| self.parseSettings(paths.wholeLines(text, max_file)) else |err| std.log.info("can't read {s}: {t}", .{ place, err });
        }
        self.refresh(io, environment);
        return self;
    }

    /// A file that can't be read whole stays as it is, as nobody knows what would be lost.
    fn save(self: *const Places, io: std.Io, environment: *const Map) !void {
        if (!has_files) return;
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const file = paths.config(environment, "place.conf", &path) orelse return error.NoFolder;
        var old: [max_file + 1]u8 = undefined;
        if ((try readSettings(io, file, &old)).len > max_file) return error.FileTooBig;
        var buffer: [max_file]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        try writer.print("# The place that Satellites and Aircraft use: that of GPS, or the one below.\nuse {t}\n", .{self.use});
        if (self.hand) |place| try writer.print("place {d:.5} {d:.5}\n", .{ place.latitude, place.longitude });
        try writePrivate(io, file, writer.buffered());
    }

    /// The place to use: the chosen one, or the other when only that is known.
    pub fn current(self: *const Places) ?Known {
        const by_gps: ?Known = if (self.fix) |fix| .{ .place = fix.place, .kind = .gps, .at = fix.at } else null;
        const by_hand: ?Known = if (self.hand) |place| .{ .place = place, .kind = .hand } else null;
        const first, const second = if (self.use == .gps) .{ by_gps, by_hand } else .{ by_hand, by_gps };
        return first orelse second orelse if (self.sample) |place| .{ .place = place, .kind = .sample } else null;
    }
};

/// The screen that shows both places and sets which is used.
pub const Page = struct {
    selected: Source = .gps,
    is_typing: bool = false,
    is_wrong: bool = false,
    was_saved: bool = true,
    /// Digits and four letters: no need for the input method.
    field: TextField = .initSecret(40),

    pub const Outcome = enum { none, changed, closed };

    pub fn init(places: *const Places) Page {
        return .{ .selected = places.use };
    }

    fn choose(self: *Page, places: *Places, io: std.Io, environment: *const Map) Outcome {
        places.use = self.selected;
        self.was_saved = if (places.save(io, environment)) true else |err| no: {
            std.log.info("place not saved: {t}", .{err});
            break :no false;
        };
        return .changed;
    }

    fn handleField(self: *Page, places: *Places, io: std.Io, environment: *const Map, event: events.KeyEvent) Outcome {
        if (event.down and !event.repeat and event.is(.esc)) {
            self.is_typing = false;
            self.is_wrong = false;
            return .none;
        }
        if (event.down and !event.repeat and event.is(.enter)) {
            const place = geo.parse(self.field.text()) orelse {
                self.is_wrong = true;
                return .none;
            };
            places.hand = place;
            self.is_typing = false;
            return self.choose(places, io, environment);
        }
        if (self.field.handleKey(event) == .changed) self.is_wrong = false;
        return .none;
    }

    pub fn handleKey(self: *Page, places: *Places, io: std.Io, environment: *const Map, event: events.KeyEvent) Outcome {
        if (self.is_typing) return self.handleField(places, io, environment, event);
        if (!event.down) return .none;
        switch (ui.nav(event) orelse return .none) {
            .up => self.selected = .gps,
            .down => self.selected = .hand,
            .left, .right => {},
            .back => return if (event.repeat) .none else .closed,
            .enter => {
                if (event.repeat) return .none;
                if (self.selected == .gps) return if (places.fix != null) self.choose(places, io, environment) else .none;
                var buffer: [40]u8 = undefined;
                self.field.setText(if (places.hand) |place| geo.write(place, &buffer) else "");
                self.is_typing = true;
            },
        }
        return .none;
    }

    fn row(self: *const Page, b: Builder, places: *const Places, source: Source) Element {
        const is_selected = self.selected == source;
        const known: ?geo.Place = switch (source) {
            .gps => if (places.fix) |fix| fix.place else null,
            .hand => places.hand,
        };
        const in_use = if (places.current()) |used| (used.kind == .gps and source == .gps) or (used.kind == .hand and source == .hand) else false;
        var buffer: [40]u8 = undefined;
        const dot = if (in_use) b.box().size(6, 6).at(.top_left, .small, .small).background(b.selectedRole(is_selected, .highlight)) else null;
        return b.selectable(b.row(.{
            b.box().size(14, 14).border(b.selectedRole(is_selected, .main)).child(dot),
            b.text(if (source == .gps) "GPS" else "By Hand"),
            b.spacer(),
            b.text(if (known) |place| geo.write(place, &buffer) else "Not Known").color(b.selectedRole(is_selected, .text)),
        }).height(ui.row_height).alignment(.center).gap(.medium).paddingX(.medium), is_selected);
    }

    fn detail(self: *const Page, b: Builder, places: *const Places, now_s: i64) []const u8 {
        if (!self.was_saved) return "It is used now, but it couldn't be saved.";
        var buffer: [24]u8 = undefined;
        if (self.selected == .hand) return "Enter types a place, such as 51.4779 -0.0015. North and east are positive.";
        const fix = places.fix orelse return "Open GPS under the sky until it has a fix. It keeps the last one here.";
        return b.format("The last fix is {s} old. Open GPS for a new one.", .{writeSpan(now_s - fix.at, &buffer)});
    }

    /// The name of the app stands before "place" in the title.
    pub fn view(self: *const Page, b: Builder, app: []const u8, places: *const Places, now_s: i64) Screen {
        const title = b.format("{s} / Place", .{app});
        const rows = b.column(.{ self.row(b, places, .gps), self.row(b, places, .hand) }).gap(.tiny);
        if (self.is_typing) return .{
            .title = title,
            .body = b.column(.{
                rows,
                b.inputWith(&self.field, "Place", .{ .invalid = self.is_wrong }),
                b.text(if (self.is_wrong) "Type two numbers: latitude up to 90, then longitude up to 180." else "Examples are 51.4779 -0.0015 and 51.4779 N 0.0015 W.").wrap().color(if (self.is_wrong) .highlight else .text),
            }).gap(.medium),
            .hints = Hints.of(&.{ .{ .key = "Ent", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } }),
            .focus = &self.field,
        };
        const can_enter = self.selected == .hand or places.fix != null;
        const enter: Hint = .{ .key = "Ent", .action = if (self.selected == .hand) "Type" else "Use" };
        return .{
            .title = title,
            .body = b.column(.{ rows, b.text(self.detail(b, places, now_s)).wrap().color(.text) }).gap(.medium),
            .hints = if (can_enter) Hints.of(&.{ .{ .key = "F/X", .action = "Select" }, enter, .{ .key = "Esc", .action = "Back" } }) else Hints.of(&.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }
};

fn press(key: events.Key) events.KeyEvent {
    return .{ .key = key, .down = true };
}

test "a span of time in one unit" {
    var buffer: [24]u8 = undefined;
    try std.testing.expectEqualStrings("0 s", writeSpan(-5, &buffer));
    try std.testing.expectEqualStrings("59 min", writeSpan(3599, &buffer));
    try std.testing.expectEqualStrings("47 h", writeSpan(48 * 3600 - 1, &buffer));
    try std.testing.expectEqualStrings("7 days", writeSpan(7 * 86400, &buffer));
}

test "a fix is kept at once, and then when it moved or after ten minutes" {
    var keeper: FixKeeper = .{ .path = "x", .last = null };
    try std.testing.expect(keeper.isDue(.{ .place = sample, .at = 1000 }));
    keeper.last = .{ .place = sample, .at = 1000 };
    const near = geo.moved(sample, 90, 0.02);
    const far = geo.moved(sample, 90, 0.5);
    try std.testing.expect(!keeper.isDue(.{ .place = far, .at = 1030 }));
    try std.testing.expect(!keeper.isDue(.{ .place = near, .at = 1300 }));
    try std.testing.expect(keeper.isDue(.{ .place = far, .at = 1060 }));
    try std.testing.expect(keeper.isDue(.{ .place = near, .at = 1600 }));
    try std.testing.expect(keeper.isDue(.{ .place = near, .at = 500 }));
}

test "the place comes from the last fix or by hand, and is kept for the next app" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPath(io, &home);
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", home[0..length]);

    var places: Places = .load(io, &environment);
    try std.testing.expectEqual(null, places.current());
    var page: Page = .init(&places);
    // Without a fix there is nothing to use.
    try std.testing.expectEqual(.none, page.handleKey(&places, io, &environment, press(.{ .named = .enter })));
    _ = page.handleKey(&places, io, &environment, press(.{ .character = 'x' }));
    _ = page.handleKey(&places, io, &environment, press(.{ .named = .enter }));
    for ("48.8584") |character| _ = page.handleKey(&places, io, &environment, press(.{ .character = character }));
    try std.testing.expectEqual(.none, page.handleKey(&places, io, &environment, press(.{ .named = .enter })));
    try std.testing.expect(page.is_wrong);
    for (" 2.2945") |character| _ = page.handleKey(&places, io, &environment, press(if (character == ' ') .{ .named = .space } else .{ .character = character }));
    try std.testing.expectEqual(.changed, page.handleKey(&places, io, &environment, press(.{ .named = .enter })));
    try std.testing.expect(page.was_saved);

    // GPS writes its fix, and another app reads both.
    var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var keeper: FixKeeper = .{ .path = fixPath(&environment, &path).? };
    keeper.offer(io, .{ .place = sample, .at = 1766361600 });
    var others: Places = .load(io, &environment);
    try std.testing.expectEqual(.hand, others.current().?.kind);
    try std.testing.expectApproxEqAbs(48.8584, others.current().?.place.latitude, 1e-6);
    page = .init(&others);
    _ = page.handleKey(&others, io, &environment, press(.{ .character = 'f' }));
    try std.testing.expectEqual(.changed, page.handleKey(&others, io, &environment, press(.{ .named = .enter })));
    others = .load(io, &environment);
    try std.testing.expectEqual(.gps, others.current().?.kind);
    try std.testing.expectEqual(1766361600, others.current().?.at);
    try std.testing.expectApproxEqAbs(0.046, others.current().?.place.altitude_km, 1e-9);
    try std.testing.expectEqual(.closed, page.handleKey(&others, io, &environment, press(.{ .named = .esc })));
    if (builtin.os.tag != .windows) {
        const stat = try std.Io.Dir.cwd().statFile(io, keeper.path, .{});
        try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    }
}

test "a place that is cut off in a long file is none, and the file stays" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var home: [128]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", try std.fmt.bufPrint(&home, ".zig-cache/tmp/{s}", .{directory.sub_path}));
    const name = ".config/qubix/place.conf";
    try dir.createDirPath(io, ".config/qubix");
    const line = "\nplace 51.4779 N, 0.0015 W";
    const start = "\nplace 51.4779 1";
    var text: [2 * max_file]u8 = @splat('#');
    @memcpy(text[max_file - line.len ..][0..line.len], line);
    try dir.writeFile(io, .{ .sub_path = name, .data = text[0..max_file] });
    try std.testing.expect(Places.load(io, &environment).hand != null);
    // The longitude goes on past what is read: 12.5 and not 1.
    @memset(&text, '#');
    @memcpy(text[max_file - start.len ..][0..start.len], start);
    @memcpy(text[max_file..][0..4], "2.5\n");
    const long = text[0 .. max_file + 4];
    try dir.writeFile(io, .{ .sub_path = name, .data = long });
    var places: Places = .load(io, &environment);
    try std.testing.expectEqual(null, places.hand);
    places.hand = sample;
    try std.testing.expectError(error.FileTooBig, places.save(io, &environment));
    var read: [2 * max_file]u8 = undefined;
    try std.testing.expectEqualStrings(long, try dir.readFile(io, name, &read));
    if (builtin.os.tag == .windows) return;
    // Neither does a pipe hold it up, and it stays a pipe.
    try dir.deleteFile(io, name);
    var path: [160]u8 = undefined;
    var pipes: paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&path, "{s}/{s}", .{ environment.get("QUBIX_HOME").?, name })});
    try std.testing.expectEqual(null, Places.load(io, &environment).hand);
    try std.testing.expectError(error.NotAFile, places.save(io, &environment));
    try pipes.expectNoWait();
}

test "a damaged fix is no place" {
    for ([_][]const u8{ "", "soon 51 0", "1766361600 91 0 0", "1766361600 51" }) |text| try std.testing.expectEqual(null, parseFix(text));
    try std.testing.expectEqual(0, parseFix("1766361600 51 0").?.place.altitude_km);
}

//! The screens of Satellites. A list has the next passes in three views: those to see with the eye,
//! those with a known frequency, and all. Enter opens the sky of one pass, which is live while it lasts. P sets the
//! place and U shows how old the elements are and fetches new ones.

const std = @import("std");
const kit = @import("kit");
const fetching = @import("fetch.zig");
const library = @import("library.zig");
const passes = @import("passes.zig");
const radios = @import("radios.zig");
const samples = @import("samples.zig");

const Library = library.Library;
const Pass = passes.Pass;
const Element = kit.Element;

const max_passes = 2048;
/// How far ahead the list goes.
const window_s = 24 * 3600.0;
/// How often the search goes on to keep that window full.
const extend_s = 600.0;
/// The work of one tick while it searches. The rest of the time is for the keys and the screen.
const search_ms = 30;
/// Elements this old may be wrong by many seconds, so the app asks for new ones.
const old_s = 7 * 86400.0;
/// The clock of a device that has never had a network starts in the past: the start of 2026.
const least_clock = 1767225600.0;
/// The brightest hundred or so are still faint stars, which haze and lamps hide low in the sky.
const least_eye_top = 30.0;
const shown_rows = 4;
const notice_ms = 4000;
const path_points = 64;

pub const Tab = enum {
    eye,
    radio,
    all,

    fn title(self: Tab) []const u8 {
        return switch (self) {
            .eye => "Satellites / By Eye",
            // Not that anything is heard: only that a frequency is known.
            .radio => "Satellites / Downlinks",
            .all => "Satellites / All",
        };
    }
};

const PathPoint = struct { azimuth: f32 = 0, elevation: f32 = 0, is_seen: bool = false };

/// A pass that is open, with its way over the sky.
const Sky = struct {
    pass: Pass,
    path: [path_points]PathPoint = @splat(.{}),
    radio: usize = 0,
    /// Where the satellite is now, while it is up.
    live: ?passes.View = null,
    /// The shift of a frequency at rise and at set, as a share of it.
    shifts: [2]f64 = .{ 0, 0 },
};

/// On the dial the zenith is in the middle and the horizon on the rim.
fn skyShare(elevation: f64) f64 {
    return 1 - std.math.clamp(elevation, 0, 90) / 90;
}

const eye_shape = [_][]const u8{
    "...#####...",
    ".##.....##.",
    "#...###...#",
    "#...###...#",
    ".##.....##.",
    "...#####...",
};

fn drawEye(role: kit.Role, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    for (eye_shape, 0..) |line, y| for (line, 0..) |dot, x| {
        if (dot == '#') canvas.fill(.{ .x = rect.x + @as(i32, @intCast(x)), .y = rect.y + @as(i32, @intCast(y)), .w = 1, .h = 1 }, role.of(theme));
    };
}

/// The way of a pass over a small sky, drawn as a curve through its rise, top and set.
const Glyph = struct { pass: Pass, ring: kit.Role, line: kit.Role };

fn drawGlyph(glyph: Glyph, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const dial: kit.dial.Dial = .in(rect);
    kit.dial.ring(canvas, dial.centre, dial.radius, 1, glyph.ring.of(theme));
    const rise = dial.at(glyph.pass.rise.azimuth, 1);
    const top = dial.at(glyph.pass.top.azimuth, skyShare(glyph.pass.top.elevation));
    const set = dial.at(glyph.pass.set.azimuth, 1);
    const steps = 8;
    var last = rise;
    for (1..steps + 1) |index| {
        const t = @as(f32, @floatFromInt(index)) / steps;
        var point: kit.dial.Point = undefined;
        for (&point, rise, top, set) |*axis, a, b, c| {
            const pull = 2 * b - (a + c) / 2;
            axis.* = (1 - t) * (1 - t) * a + 2 * t * (1 - t) * pull + t * t * c;
        }
        kit.dial.line(canvas, last, point, 1.5, glyph.line.of(theme));
        last = point;
    }
}

fn drawSky(sky: *const Sky, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const dial: kit.dial.Dial = .in(rect);
    // The horizon, and 30 and 60 degrees over it.
    dial.draw(canvas, theme, &.{ 1.0 / 3.0, 2.0 / 3.0 });
    var last = dial.at(sky.path[0].azimuth, skyShare(sky.path[0].elevation));
    for (sky.path[1..], sky.path[0 .. path_points - 1]) |point, before| {
        const next = dial.at(point.azimuth, skyShare(point.elevation));
        kit.dial.line(canvas, last, next, 2, if (point.is_seen and before.is_seen) theme.highlight else theme.icon);
        last = next;
    }
    // Which way it goes: an arrow past the middle, away from the letters on the rim.
    const near = sky.path[path_points * 5 / 8];
    const beyond = sky.path[path_points * 5 / 8 + 1];
    const from = dial.at(near.azimuth, skyShare(near.elevation));
    const to = dial.at(beyond.azimuth, skyShare(beyond.elevation));
    const toward = std.math.atan2(@as(f64, to[0] - from[0]), @as(f64, from[1] - to[1])) * 360 / std.math.tau;
    kit.dial.arrow(canvas, from, toward, 6, if (near.is_seen) theme.highlight else theme.icon);
    if (sky.live) |live| {
        const at = dial.at(live.look.azimuth, skyShare(live.look.elevation));
        kit.dial.disc(canvas, at, 5, theme.background);
        kit.dial.disc(canvas, at, 3.5, theme.highlight);
    }
}

/// What the app needs from the system. It is null in pictures and most tests.
pub const System = struct {
    io: std.Io,
    environment: *const std.process.Environ.Map,
    fetcher: *fetching.Fetcher,
};

pub const Satellites = struct {
    system: ?System = null,
    library: Library = .{},
    radios: radios.Radios = .{},
    places: kit.place.Places = .{},
    zone: kit.time.Zone = .utc,
    real_clock: bool = false,
    now: f64 = samples.start_s,

    tab: Tab = .eye,
    list: kit.ListState = .{ .rows = shown_rows, .scroll = .as_needed },
    page: union(enum) { list, sky, elements, place: kit.place.Page } = .list,
    sky: Sky = undefined,

    passes: [max_passes]Pass = undefined,
    count: usize = 0,
    /// The passes of the view, by their place in passes.
    shown: [max_passes]u16 = undefined,
    shown_count: usize = 0,
    /// The selected pass once the user has moved, so that it stays selected while others come.
    chosen: ?struct { satellite: u16, rise: f64 } = null,
    /// How far each satellite has been searched.
    searched: [library.max_satellites]f64 = @splat(0),
    search_at: usize = 0,
    /// Until when the search goes. 0 before the first.
    goal: f64 = 0,
    /// The minute that the screen shows, to draw only what changed.
    is_changed: bool = true,
    drawn_second: i64 = 0,
    /// One byte more than is read tells that there is more.
    file: [library.max_file + 1]u8 = undefined,
    /// A file of which only the beginning was read.
    cut: ?[]const u8 = null,
    notice_left_ms: u32 = 0,

    fn place(self: *const Satellites) ?kit.geo.Place {
        return (self.places.current() orelse return null).place;
    }

    fn isSearching(self: *const Satellites) bool {
        return self.goal > 0 and self.search_at < self.library.count;
    }

    /// Whether it is worth going outside for: bright enough, in the light, and well over the roofs. The
    /// space stations are so bright that they count lower down too.
    fn isSeen(self: *const Satellites, pass: *const Pass) bool {
        const satellite = &self.library.items[pass.satellite];
        if (pass.eye == null or !satellite.isBright()) return false;
        return satellite.isStation() or pass.eye_top >= least_eye_top;
    }

    /// How old the orbit of the satellite is that a pass was worked out from. In a list that was fetched
    /// just now, one satellite can be weeks older than the others.
    fn orbitAge(self: *const Satellites, pass: *const Pass) f64 {
        return self.now - self.library.items[pass.satellite].orbit.elements.epoch;
    }

    fn hasOldOrbit(self: *const Satellites, pass: *const Pass) bool {
        return self.orbitAge(pass) >= old_s;
    }

    fn ageText(self: *const Satellites, b: kit.Builder, pass: *const Pass) []const u8 {
        var buffer: [24]u8 = undefined;
        return b.format("{s}", .{kit.place.writeSpan(@intFromFloat(self.orbitAge(pass)), &buffer)});
    }

    /// When the list says it starts and ends: by eye it is the part that can be seen.
    fn span(self: *const Satellites, pass: *const Pass) passes.Span {
        return if (self.tab == .eye) pass.eye.? else .{ .from = pass.rise.at, .to = pass.set.at };
    }

    fn isShown(self: *const Satellites, pass: *const Pass) bool {
        return switch (self.tab) {
            .eye => self.isSeen(pass) and pass.eye.?.to > self.now,
            .radio => self.radios.has(self.library.items[pass.satellite].number),
            .all => true,
        };
    }

    /// Makes the list of the view again, with the same pass selected.
    fn filter(self: *Satellites) void {
        self.shown_count = 0;
        for (self.passes[0..self.count], 0..) |*pass, index| {
            if (!self.isShown(pass)) continue;
            // Passes are in the order of their rise. By eye, one may come out of the shadow late.
            var at = self.shown_count;
            while (at > 0 and self.span(&self.passes[self.shown[at - 1]]).from > self.span(pass).from) : (at -= 1) self.shown[at] = self.shown[at - 1];
            self.shown[at] = @intCast(index);
            self.shown_count += 1;
        }
        if (self.chosen) |chosen| {
            for (self.shown[0..self.shown_count], 0..) |index, at| {
                const pass = &self.passes[index];
                if (chosen.satellite == pass.satellite and @abs(chosen.rise - pass.rise.at) < 60) self.list.selected = at;
            }
        } else self.list.reset();
        self.list.clamp(self.shown_count);
        self.is_changed = true;
    }

    fn insert(self: *Satellites, pass: Pass) void {
        var at = self.count;
        while (at > 0 and self.passes[at - 1].rise.at > pass.rise.at) at -= 1;
        if (at == max_passes) return;
        const kept = @min(self.count, max_passes - 1);
        std.mem.copyBackwards(Pass, self.passes[at + 1 .. kept + 1], self.passes[at..kept]);
        self.passes[at] = pass;
        self.count = kept + 1;
    }

    /// Starts over, as after a new place or new elements.
    pub fn restart(self: *Satellites) void {
        self.count = 0;
        self.chosen = null;
        self.search_at = 0;
        self.searched = @splat(self.now);
        self.goal = if (self.place() == null or self.library.count == 0 or self.now < least_clock) 0 else self.now + window_s;
        self.filter();
    }

    /// Searches the next satellite as far as the goal.
    fn searchOne(self: *Satellites) void {
        const index = self.search_at;
        self.search_at += 1;
        const finder: passes.Finder = .init(self.place() orelse return, &self.library.items[index].orbit);
        while (finder.next(self.searched[index], self.goal) catch null) |found| {
            var pass = found;
            pass.satellite = @intCast(index);
            self.searched[index] = pass.set.at + 1;
            if (pass.set.at > self.now) self.insert(pass);
        }
        self.searched[index] = @max(self.searched[index], self.goal);
    }

    /// Searches to the end, for pictures and tests.
    pub fn searchAll(self: *Satellites) void {
        while (self.isSearching()) self.searchOne();
        self.filter();
    }

    fn search(self: *Satellites) void {
        const system = self.system orelse return self.searchAll();
        const start = std.Io.Clock.awake.now(system.io).toMilliseconds();
        while (self.isSearching()) {
            self.searchOne();
            if (std.Io.Clock.awake.now(system.io).toMilliseconds() - start >= search_ms) break;
        }
        self.filter();
    }

    /// Reads a file, or as many whole lines of it as fit.
    pub fn read(self: *Satellites, io: std.Io, path: []const u8, name: []const u8) ![]const u8 {
        const text = try kit.paths.readFile(io, .cwd(), path, &self.file);
        if (text.len <= library.max_file) return text;
        self.cut = name;
        self.notice_left_ms = notice_ms;
        return text[0 .. std.mem.lastIndexOfScalar(u8, text[0..library.max_file], '\n') orelse 0];
    }

    /// Reads the files again. Without any it takes the samples, if there are to be some.
    pub fn loadFiles(self: *Satellites, folder: []const u8, has_samples: bool) void {
        const system = self.system orelse return;
        self.library = .{};
        self.cut = null;
        self.radios.count = 0;
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        if (folder.len > 0) {
            if (std.fmt.bufPrint(&buffer, "{s}/radios.txt", .{folder})) |path| {
                if (self.read(system.io, path, "radios.txt")) |text| self.radios.add(text) else |_| {}
            } else |_| {}
            for (std.enums.values(library.Group)) |group| {
                const path = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ folder, group.fileName() }) catch continue;
                _ = self.library.add(self.read(system.io, path, group.fileName()) catch continue, group);
            }
        }
        self.radios.addBuiltIn();
        if (self.library.left_out > 0) std.log.info("{d} satellites left out", .{self.library.left_out});
        if (self.library.count == 0 and has_samples) self.useSamples();
        self.restart();
    }

    pub fn useSamples(self: *Satellites) void {
        samples.fill(&self.library, self.now);
        self.radios.count = 0;
        self.radios.add(samples.radios);
        self.restart();
    }

    fn updateLive(self: *Satellites) void {
        const sky = &self.sky;
        sky.live = null;
        const here = self.place() orelse return;
        if (sky.pass.isLive(self.now)) sky.live = passes.viewFrom(here, &self.library.items[sky.pass.satellite].orbit, self.now) catch null;
    }

    fn openPass(self: *Satellites, pass: Pass) void {
        const here = self.place() orelse return;
        const orbit = &self.library.items[pass.satellite].orbit;
        // The frequency stays while Z and C go to another pass of the same satellite.
        const radio = if (self.page == .sky and self.sky.pass.satellite == pass.satellite) self.sky.radio else 0;
        self.sky = .{ .pass = pass, .radio = radio };
        for (&self.sky.path, 0..) |*point, index| {
            const share = @as(f64, @floatFromInt(index)) / (path_points - 1);
            const at = pass.rise.at + share * (pass.set.at - pass.rise.at);
            const seen = passes.viewFrom(here, orbit, at) catch return;
            point.* = .{
                .azimuth = @floatCast(seen.look.azimuth),
                .elevation = @floatCast(seen.look.elevation),
                .is_seen = self.isSeen(&pass) and at >= pass.eye.?.from and at <= pass.eye.?.to,
            };
            if (index == 0) self.sky.shifts[0] = seen.doppler(1);
            if (index == path_points - 1) self.sky.shifts[1] = seen.doppler(1);
        }
        self.chosen = .{ .satellite = pass.satellite, .rise = pass.rise.at };
        self.page = .sky;
        self.updateLive();
    }

    fn openSelected(self: *Satellites) void {
        if (self.shown_count == 0) return;
        self.openPass(self.passes[self.shown[self.list.selected]]);
    }

    fn handleSky(self: *Satellites, event: kit.KeyEvent) void {
        var buffer: [radios.max_of_one]radios.Radio = undefined;
        const known = self.radios.of(self.library.items[self.sky.pass.satellite].number, &buffer).len;
        switch (kit.nav(event) orelse return) {
            .back => if (!event.repeat) {
                self.page = .list;
                self.filter();
            },
            .left, .right => |way| {
                if (self.shown_count == 0) return;
                const selected = self.list.selected;
                const next = if (way == .left) selected -| 1 else @min(selected + 1, self.shown_count - 1);
                if (next == selected) return;
                self.list.selected = next;
                self.list.clamp(self.shown_count);
                self.openSelected();
            },
            .up => if (known > 0) {
                self.sky.radio = (self.sky.radio + known - 1) % known;
            },
            .down => if (known > 0) {
                self.sky.radio = (self.sky.radio + 1) % known;
            },
            .enter => {},
        }
    }

    fn handleElements(self: *Satellites, event: kit.KeyEvent) void {
        if (event.repeat) return;
        if (event.is(.esc)) self.page = .list;
        if (event.is(.enter)) if (self.system) |system| system.fetcher.start(@intFromFloat(self.now));
    }

    fn handleList(self: *Satellites, event: kit.KeyEvent) kit.Action {
        if (event.key == .character and !event.repeat and !event.ctrl and !event.alt) switch (event.key.character) {
            'z', 'c' => |key| {
                const tabs = std.enums.values(Tab).len;
                const step: usize = if (key == 'c') 1 else tabs - 1;
                self.tab = @fromBackingInt(@intCast((@backingInt(self.tab) + step) % tabs));
                self.chosen = null;
                self.filter();
                return .none;
            },
            'p' => {
                if (self.system) |system| self.places.refresh(system.io, system.environment);
                self.page = .{ .place = .init(&self.places) };
                return .none;
            },
            'u' => {
                self.page = .elements;
                return .none;
            },
            else => {},
        };
        if (event.is(.left)) return self.handleList(.{ .key = .{ .character = 'z' }, .down = true });
        if (event.is(.right)) return self.handleList(.{ .key = .{ .character = 'c' }, .down = true });
        switch (self.list.handleKey(event, self.shown_count) orelse return .none) {
            .select => |index| {
                const pass = &self.passes[self.shown[index]];
                self.chosen = .{ .satellite = pass.satellite, .rise = pass.rise.at };
            },
            .confirm => self.openSelected(),
            .cancel => return .quit,
        }
        return .none;
    }

    fn handlePlace(self: *Satellites, page: *kit.place.Page, event: kit.KeyEvent) void {
        const system = self.system orelse {
            if (event.is(.esc)) self.page = .list;
            return;
        };
        switch (page.handleKey(&self.places, system.io, system.environment, event)) {
            .none => {},
            .changed => self.restart(),
            .closed => self.page = .list,
        }
    }

    pub fn handleKey(self: *Satellites, event: kit.KeyEvent) kit.Action {
        // A text field also wants to know of releases.
        if (!event.down and self.page != .place) return .none;
        self.is_changed = true;
        switch (self.page) {
            .list => return self.handleList(event),
            .sky => self.handleSky(event),
            .elements => self.handleElements(event),
            .place => |*page| self.handlePlace(page, event),
        }
        return .none;
    }

    pub fn tickInterval(self: *const Satellites) ?u32 {
        if (self.isSearching()) return 40;
        if (self.system) |system| if (system.fetcher.isRunning()) return 100;
        return if (self.page == .sky) 500 else 1000;
    }

    pub fn tick(self: *Satellites, elapsed_ms: u32) void {
        const was_unset = self.now < least_clock;
        if (self.notice_left_ms > 0) {
            self.notice_left_ms -|= elapsed_ms;
            if (self.notice_left_ms == 0) self.is_changed = true;
        }
        if (self.system != null and self.real_clock) {
            self.now = @as(f64, @floatFromInt(std.Io.Clock.real.now(self.system.?.io).toMilliseconds())) / 1000;
        } else self.now += @as(f64, @floatFromInt(elapsed_ms)) / 1000;
        if (self.system) |system| if (system.fetcher.isRunning()) {
            self.is_changed = true;
            if (system.fetcher.poll(&self.file)) self.loadFiles(system.fetcher.folder, false);
        };
        if (was_unset and self.now >= least_clock) self.restart();
        if (self.isSearching()) {
            self.search();
        } else if (self.goal > 0 and self.now > self.goal - window_s + extend_s) {
            self.goal = self.now + window_s;
            self.search_at = 0;
        }
        // The passes that are over leave the list.
        var kept: usize = 0;
        for (self.passes[0..self.count]) |pass| {
            if (pass.set.at <= self.now) continue;
            self.passes[kept] = pass;
            kept += 1;
        }
        const is_over = kept != self.count;
        self.count = kept;
        if (self.page == .sky) self.updateLive();
        // The list shows minutes, and the sky seconds.
        const second: i64 = @intFromFloat(self.now);
        const unit: i64 = if (self.page == .sky) 1 else 10;
        const is_due = @divFloor(second, unit) != @divFloor(self.drawn_second, unit);
        self.drawn_second = second;
        if (is_due) self.is_changed = true;
        if (is_over or (is_due and self.page == .list)) self.filter();
    }

    pub fn changed(self: *Satellites) bool {
        defer self.is_changed = false;
        return self.is_changed or (self.page == .sky and self.sky.live != null);
    }

    fn timeText(self: *const Satellites, b: kit.Builder, at: f64, with_seconds: bool) []const u8 {
        const time = self.zone.local(@intFromFloat(@round(at)));
        if (with_seconds) return b.format("{d:0>2}:{d:0>2}:{d:0>2}", .{ time.hour, time.minute, time.second });
        return b.format("{d:0>2}:{d:0>2}", .{ time.hour, time.minute });
    }

    fn row(self: *const Satellites, b: kit.Builder, index: usize) Element {
        const pass = &self.passes[self.shown[index]];
        const is_selected = index == self.list.selected;
        const during = self.span(pass);
        const is_live = self.now >= during.from and self.now < during.to;
        const quiet = b.selectedRole(is_selected, .text);
        const is_seen = self.isSeen(pass);
        const glyph: Glyph = .{ .pass = pass.*, .ring = b.selectedRole(is_selected, .main), .line = b.selectedRole(is_selected, if (is_seen) .highlight else .icon) };
        const minutes: i64 = @intFromFloat(@max(1, @round((pass.set.at - pass.rise.at) / 60)));
        const old = if (self.hasOldOrbit(pass)) ", Old Data" else "";
        const way = b.format("{s} to {s}, {d} min{s}", .{ kit.geo.compassPoint(pass.rise.azimuth), kit.geo.compassPoint(pass.set.azimuth), minutes, old });
        return b.selectable(b.row(.{
            b.paint(glyph, drawGlyph).size(24, 24),
            b.column(.{
                b.text(self.library.items[pass.satellite].name.get()).ellipsis(),
                b.text(way).font(.small).color(quiet),
            }).grow(),
            if (is_seen) b.paint(b.selectedRole(is_selected, .highlight), drawEye).size(11, 6) else null,
            b.column(.{
                b.text(if (is_live) "Now" else self.timeText(b, during.from, false)).color(b.selectedRole(is_selected, if (is_live) .highlight else .name)),
                b.textf("{d:.0} deg", .{pass.top.elevation}).font(.small).color(quiet),
            }).alignment(.end),
        }).height(kit.ui.row_height).alignment(.center).gap(.medium).paddingX(.small), is_selected);
    }

    /// How many passes there are, and how old what they are worked out from is.
    fn statusLine(self: *const Satellites, b: kit.Builder) Element {
        const what = switch (self.tab) {
            .eye => "to See",
            .radio, .all => "Passes",
        };
        const left = if (self.isSearching())
            b.format("Searching {d}%", .{self.search_at * 100 / self.library.count})
        else
            b.format("{d} {s} in 24 h", .{ self.shown_count, what });
        const age = self.now - (self.library.oldestEpoch() orelse self.now);
        var buffer: [24]u8 = undefined;
        const right = if (self.library.is_sample)
            "Sample Data"
        else if (self.places.current().?.kind == .sample)
            "Sample Place"
        else if (age < -2 * 86400)
            "Clock Is Behind"
        else
            b.format("{s} {s}", .{ if (age >= old_s) "Old Data:" else "Data:", kit.place.writeSpan(@intFromFloat(age), &buffer) });
        const is_warning = age >= old_s or age < -2 * 86400;
        return b.row(.{ b.text(left), b.spacer(), b.text(right).color(if (is_warning) .highlight else .text) }).paddingX(.small);
    }

    fn emptyList(self: *const Satellites, b: kit.Builder) Element {
        if (self.library.count == 0) return b.emptyState("There are no satellites yet.", .{ .detail = "U fetches the elements of their orbits from celestrak.org. After that this works without a network." });
        if (self.now < least_clock) return b.emptyState("The clock isn't set.", .{ .detail = "Passes need the right time. Wi-Fi sets it, or the command date in Terminal." });
        if (self.place() == null) return b.emptyState("Where are you?", .{ .detail = "P sets the place, from GPS or typed by hand. It stays on this device." });
        if (self.isSearching()) return b.emptyState("Searching...", .{});
        return switch (self.tab) {
            .eye => b.emptyState("There is nothing to see in 24 hours.", .{ .detail = "It takes a bright satellite in the sunlight over a dark place, so mostly the hours after dusk and before dawn." }),
            .radio => b.emptyState("There are no passes in 24 hours.", .{ .detail = "This view has the satellites with a known downlink, a frequency that they send on. Add your own in radios.txt." }),
            .all => b.emptyState("There are no passes in 24 hours.", .{}),
        };
    }

    fn listView(self: *const Satellites, b: kit.Builder) kit.Screen {
        // Every key but F/X, which any list has, on one line.
        b.frame.tightHints();
        b.help(&.{ .{ .key = "F/X", .action = "Select a Pass" }, .{ .key = "Esc", .action = "Back" } });
        const pages: kit.widgets.PageIndicator = .{ .count = std.enums.values(Tab).len, .current = @backingInt(self.tab) };
        if (self.shown_count == 0) {
            const has_list = self.goal > 0;
            return .{
                .title = self.tab.title(),
                .body = b.column(.{ if (has_list) self.statusLine(b) else null, self.emptyList(b) }),
                .hints = kit.Hints.of(&.{ .{ .key = "Z/C", .action = "View" }, .{ .key = "P", .action = "Place" }, .{ .key = "U", .action = "Data" }, .{ .key = "Esc", .action = "Back" } }),
                .pages = pages,
            };
        }
        const rows = b.column(.{});
        const first = self.list.first(self.shown_count);
        const last = @min(self.shown_count, first + shown_rows);
        for (first..last) |index| _ = rows.child(self.row(b, index));
        if (last - first < self.shown_count) _ = rows.child(b.scrollBar(first, last - first, self.shown_count).at(.top_right, .px(-3), .none).fillHeight());
        return .{
            .title = self.tab.title(),
            .body = b.column(.{ self.statusLine(b), rows }).gap(.small),
            .hints = kit.Hints.of(&.{ .{ .key = "Ent", .action = "Sky" }, .{ .key = "Z/C", .action = "View" }, .{ .key = "P", .action = "Place" }, .{ .key = "U", .action = "Data" } }),
            .pages = pages,
        };
    }

    fn countdown(self: *const Satellites, b: kit.Builder) []const u8 {
        const pass = &self.sky.pass;
        if (self.now >= pass.set.at) return "It has set.";
        const is_live = pass.isLive(self.now);
        const left: i64 = @intFromFloat(@ceil((if (is_live) pass.set.at else pass.rise.at) - self.now));
        const what = if (is_live) "Sets in" else "Rises in";
        if (left < 60) return b.format("{s} {d} s", .{ what, left });
        if (left < 3600) return b.format("{s} {d}:{d:0>2} min", .{ what, @as(u64, @intCast(left)) / 60, @as(u64, @intCast(left)) % 60 });
        return b.format("{s} {d} h {d} min", .{ what, @divFloor(left, 3600), @divFloor(@mod(left, 3600), 60) });
    }

    fn labelledLine(b: kit.Builder, label: []const u8, columns: i32, value: []const u8, role: kit.Role) Element {
        return b.row(.{ b.text(label).width(columns * kit.mono.advance).color(.text), b.text(value).color(role) });
    }

    fn skyLine(b: kit.Builder, label: []const u8, value: []const u8, role: kit.Role) Element {
        return labelledLine(b, label, 5, value, role);
    }

    fn eyeText(self: *const Satellites, b: kit.Builder) []const u8 {
        const pass = &self.sky.pass;
        if (!self.library.items[pass.satellite].isBright()) return "Too Faint";
        if (pass.eye != null and !self.isSeen(pass)) return "No, Too Low";
        if (pass.eye) |eye| return b.format("{s} - {s}", .{ self.timeText(b, eye.from, false), self.timeText(b, eye.to, false) });
        return switch (pass.hidden) {
            .daylight => "No, Daylight",
            .shadow => "No, in Shadow",
        };
    }

    /// A known frequency, and what the speed of the satellite makes of it: while it is up the one to tune
    /// to now, and else those that are expected at rise and at set. Nothing says that it sends.
    fn radioLines(self: *const Satellites, b: kit.Builder) [3]?Element {
        var buffer: [radios.max_of_one]radios.Radio = undefined;
        const known = self.radios.of(self.library.items[self.sky.pass.satellite].number, &buffer);
        if (known.len == 0) return .{ skyLine(b, "Freq", "Not Known", .text), null, null };
        const radio = known[@min(self.sky.radio, known.len - 1)];
        const name = b.text(b.format("{d:.3} {s}", .{ radio.mhz, radio.use.get() })).color(.name);
        const which = if (known.len > 1) b.text(b.format("{d}/{d}", .{ self.sky.radio + 1, known.len })).color(.text) else null;
        const head = b.row(.{ name, b.spacer(), which });
        if (self.sky.live) |live| return .{ head, skyLine(b, "Tune", b.format("{d:.4} MHz", .{radio.mhz + live.doppler(radio.mhz)}), .highlight), null };
        var expected: [2]Element = undefined;
        for (&expected, [_][]const u8{ "At Rise", "At Set" }, self.sky.shifts) |*line, label, shift| {
            line.* = labelledLine(b, label, 8, b.format("{d:.3} MHz", .{radio.mhz * (1 + shift)}), .name);
        }
        return .{ head, expected[0], expected[1] };
    }

    fn skyView(self: *const Satellites, b: kit.Builder) kit.Screen {
        const sky = &self.sky;
        const pass = &sky.pass;
        const point = struct {
            fn text(builder: kit.Builder, app: *const Satellites, at: passes.Point) []const u8 {
                return builder.format("{s} {s}", .{ app.timeText(builder, at.at, true), kit.geo.compassPoint(at.azimuth) });
            }
        }.text;
        const radio = self.radioLines(b);
        const lines = b.column(.{
            b.text(self.countdown(b)).color(if (sky.live != null) .highlight else .name),
            skyLine(b, "Rise", point(b, self, pass.rise), .name),
            skyLine(b, "Top", b.format("{s} {d:.0} deg", .{ self.timeText(b, pass.top.at, true), pass.top.elevation }), .name),
            skyLine(b, "Set", point(b, self, pass.set), .name),
            skyLine(b, "Eye", self.eyeText(b), if (self.isSeen(pass)) .highlight else .text),
            if (sky.live) |live| skyLine(b, "Now", b.format("{d:.0} deg {s}", .{ live.look.elevation, kit.geo.compassPoint(live.look.azimuth) }), .highlight) else null,
            if (sky.live) |live| skyLine(b, "Away", b.format("{d:.0} km", .{live.look.distance_km}), .name) else null,
            skyLine(b, "Data", b.format("{s} Old", .{self.ageText(b, pass)}), if (self.hasOldOrbit(pass)) .highlight else .name),
            b.spacer(),
            radio,
        }).grow().fillHeight();
        var buffer: [radios.max_of_one]radios.Radio = undefined;
        const has_choice = self.radios.of(self.library.items[pass.satellite].number, &buffer).len > 1;
        const next: kit.widgets.Hint = .{ .key = "Z/C", .action = "Other Pass" };
        const back: kit.widgets.Hint = .{ .key = "Esc", .action = "Back" };
        return .{
            .title = self.library.items[pass.satellite].name.get(),
            .body = b.row(.{ b.paint(sky, drawSky).size(kit.ui.body_height, kit.ui.body_height), lines }).gap(.large),
            .hints = if (has_choice) kit.Hints.of(&.{ next, .{ .key = "F/X", .action = "Radio" }, back }) else kit.Hints.of(&.{ next, back }),
        };
    }

    /// A list with how much is in it, as the first 17 columns of a line.
    fn listName(b: kit.Builder, title: []const u8, count: []const u8) Element {
        return b.row(.{ b.text(title).color(.text), b.spacer(), b.text(count).color(.name) }).width(17 * kit.mono.advance);
    }

    fn dataRow(b: kit.Builder, title: []const u8, count: []const u8, ages: [2][]const u8, role: kit.Role) Element {
        return b.row(.{
            listName(b, title, count),
            b.row(b.text(ages[0]).color(if (role == .highlight) .name else role)).width(11 * kit.mono.advance).justify(.end),
            b.row(b.text(ages[1]).color(role)).width(10 * kit.mono.advance).justify(.end),
        });
    }

    fn elementsView(self: *const Satellites, b: kit.Builder) kit.Screen {
        const fetcher: ?*const fetching.Fetcher = if (self.system) |system| system.fetcher else null;
        // A list that was fetched just now has orbits that were measured hours or days before.
        const rows = b.column(.{dataRow(b, "", "", .{ "Since Fetch", "Orbit Age" }, .text)}).paddingX(.small);
        for (std.enums.values(library.Group)) |group| {
            const count = self.library.in_group.get(group);
            if (count == 0) {
                _ = rows.child(dataRow(b, group.title(), "0", .{ "--", "--" }, .name));
                continue;
            }
            const age = self.now - self.library.epoch.get(group);
            const since = if (self.library.is_sample or fetcher == null) null else fetcher.?.sinceFetch(group, @intFromFloat(self.now));
            var buffers: [2][24]u8 = undefined;
            _ = rows.child(dataRow(b, group.title(), b.format("{d}", .{count}), .{
                if (since) |seconds| kit.place.writeSpan(seconds, &buffers[0]) else "--",
                kit.place.writeSpan(@intFromFloat(age), &buffers[1]),
            }, if (age >= old_s) .highlight else .name));
        }
        _ = rows.child(b.row(.{
            listName(b, "Downlinks", b.format("{d}", .{self.radios.count})),
            b.spacer(),
            // Fetching doesn't renew them.
            b.text(if (self.library.is_sample) "Invented" else "Checked " ++ radios.checked_on).color(.name),
        }));
        const wait = if (fetcher) |known| known.wait(@intFromFloat(self.now)) else 0;
        const is_running = if (fetcher) |known| known.isRunning() else false;
        var buffer: [24]u8 = undefined;
        const problem = if (fetcher) |known| known.problem else null;
        const cut = if (is_running or problem != null) null else self.cut;
        const says = if (cut) |name|
            b.format("Only the first 256 KiB of {s} are read.", .{name})
        else if (is_running)
            b.format("Fetching {s}...", .{fetcher.?.current.?.title()})
        else if (problem) |found|
            found.message()
        else if (self.library.is_sample)
            "These satellites are invented. Enter fetches real ones from celestrak.org."
        else if (wait > 0)
            b.format("These are the newest. There are more in {s}.", .{kit.place.writeSpan(wait, &buffer)})
        else
            "Enter fetches new ones from celestrak.org. They are good for about a week, and get worse with each day.";
        const back: kit.widgets.Hint = .{ .key = "Esc", .action = "Back" };
        return .{
            .title = "Satellites / Data",
            .body = b.column(.{ rows, b.text(says).wrap().color(if ((problem != null and !is_running) or cut != null) .highlight else .text).paddingX(.small) }).gap(.large),
            .hints = if (is_running or wait > 0) kit.Hints.of(&.{back}) else kit.Hints.of(&.{ .{ .key = "Ent", .action = "Fetch" }, back }),
        };
    }

    pub fn view(self: *const Satellites, b: kit.Builder) kit.Screen {
        var screen = switch (self.page) {
            .list => self.listView(b),
            .sky => self.skyView(b),
            .elements => self.elementsView(b),
            .place => |*page| page.view(b, "Satellites", &self.places, @intFromFloat(self.now)),
        };
        if (self.notice_left_ms > 0) if (self.cut) |name| {
            screen.notification = b.format("Only a part of {s} is read.", .{name});
        };
        return screen;
    }

    /// The whole frame, for the snapshots, which draw it outside the runtime.
    pub fn render(self: *const Satellites, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

/// Samples over the sample place, searched and ready to draw.
pub fn initSample(self: *Satellites) void {
    self.* = .{ .places = .{ .sample = kit.place.sample } };
    self.useSamples();
    self.searchAll();
}

/// The pictures of the documents.
pub const Example = enum { list, sky, radio, data, place };

/// Puts the app into the state of a picture.
pub fn showExample(self: *Satellites, example: Example) void {
    initSample(self);
    switch (example) {
        .list => {},
        .sky, .radio => {
            self.tab = if (example == .sky) .eye else .radio;
            self.filter();
            const pass = self.passes[self.shown[0]];
            // After the top, on the way down.
            self.now = @round(pass.top.at + (pass.set.at - pass.top.at) * 0.35);
            self.openPass(pass);
        },
        .data => self.page = .elements,
        .place => self.page = .{ .place = .init(&self.places) },
    }
}

fn press(app: *Satellites, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    const action = app.handleKey(.{ .key = key, .down = true });
    _ = app.handleKey(.{ .key = key, .down = false });
    return action;
}

// Too large for the stack.
var test_app: Satellites = undefined;
var test_canvas: kit.Canvas = .{};

test "each view has its passes, in order, and a chosen one stays chosen" {
    const app = &test_app;
    initSample(app);
    try std.testing.expect(app.count > 20 and !app.isSearching());
    var last: f64 = 0;
    for (app.passes[0..app.count]) |pass| {
        try std.testing.expect(pass.rise.at >= last and pass.set.at > app.now);
        last = pass.rise.at;
    }
    try std.testing.expect(app.shown_count > 0 and app.shown_count < app.count);
    for (app.shown[0..app.shown_count]) |index| try std.testing.expect(app.passes[index].eye != null);
    _ = press(app, .{ .character = 'c' });
    try std.testing.expectEqual(.radio, app.tab);
    try std.testing.expect(app.shown_count > 0 and app.shown_count < app.count);
    _ = press(app, .{ .named = .right });
    try std.testing.expectEqual(app.count, app.shown_count);
    // The passes before it end, and it stays selected.
    for (0..5) |_| _ = press(app, .{ .character = 'x' });
    const chosen = app.passes[app.shown[5]];
    app.tick(@intFromFloat((chosen.rise.at - app.now) * 1000));
    try std.testing.expect(app.list.selected < 5);
    try std.testing.expectEqual(chosen.rise.at, app.passes[app.shown[app.list.selected]].rise.at);
}

test "the list goes on as time does" {
    const app = &test_app;
    initSample(app);
    const end = app.passes[app.count - 1].rise.at;
    for (0..8) |_| app.tick(3600 * 1000);
    app.searchAll();
    try std.testing.expect(app.passes[0].set.at > app.now);
    try std.testing.expect(app.passes[app.count - 1].rise.at > end + 6 * 3600);
    for (app.passes[1..app.count], app.passes[0 .. app.count - 1]) |pass, before| {
        try std.testing.expect(pass.satellite != before.satellite or pass.rise.at - before.rise.at > 60);
    }
}

test "the sky of a pass is live from rise to set, with the frequency to tune to" {
    const app = &test_app;
    initSample(app);
    _ = press(app, .{ .character = 'c' });
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(app.page == .sky);
    const pass = app.sky.pass;
    app.now = pass.rise.at - 5;
    app.tick(0);
    try std.testing.expect(app.sky.live == null);
    app.tick(10_000);
    try std.testing.expect(app.sky.live.?.doppler(1) > 0 and app.sky.shifts[0] > 0);
    app.now = pass.set.at - 5;
    app.tick(0);
    try std.testing.expect(app.sky.live.?.doppler(1) < 0 and app.sky.shifts[1] < 0);
    app.tick(10_000);
    try std.testing.expect(app.sky.live == null);
    try std.testing.expectEqual(.none, press(app, .{ .named = .esc }));
    try std.testing.expectEqual(.quit, press(app, .{ .named = .esc }));
}

/// Whether some text of the frame has this in it.
fn shows(app: *const Satellites, wanted: []const u8) bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, app);
    for (0..ui.count) |index| switch (ui.element(@intCast(index)).content) {
        .text => |text| if (std.mem.indexOf(u8, text, wanted) != null) return true,
        else => {},
    };
    return false;
}

test "a pass shows how old the orbit of its own satellite is" {
    const app = &test_app;
    initSample(app);
    _ = press(app, .{ .character = 'c' });
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(shows(app, "14 h Old"));
    // The rest of its list is newer.
    app.library.items[app.sky.pass.satellite].orbit.elements.epoch = app.now - 30 * 86400;
    try std.testing.expect(shows(app, "30 days Old"));
    _ = press(app, .{ .named = .esc });
    try std.testing.expect(shows(app, "Old Data"));
}

test "a frequency before the pass is told apart from the one to tune to now" {
    const app = &test_app;
    initSample(app);
    _ = press(app, .{ .character = 'c' });
    _ = press(app, .{ .named = .enter });
    app.now = app.sky.pass.rise.at - 60;
    app.tick(0);
    try std.testing.expect(shows(app, "At Rise") and shows(app, "At Set") and !shows(app, "Tune"));
    app.now = app.sky.pass.top.at;
    app.tick(0);
    try std.testing.expect(shows(app, "Tune") and !shows(app, "At Rise"));
}

test "a file over the limit is read up to its last whole line, and the screens say so" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = buffer[0 .. try directory.dir.realPath(io, &buffer) + "/own.txt".len];
    @memcpy(path[path.len - "/own.txt".len ..], "/own.txt");
    const app = &test_app;
    for ([_]usize{ library.max_file, library.max_file + 1 }) |length| {
        const text = try std.testing.allocator.alloc(u8, length);
        defer std.testing.allocator.free(text);
        @memset(text, 'x');
        text[99] = '\n';
        try directory.dir.writeFile(io, .{ .sub_path = "own.txt", .data = text });
        initSample(app);
        const is_whole = length == library.max_file;
        try std.testing.expectEqual(if (is_whole) length else 99, (try app.read(io, path, "own.txt")).len);
        try std.testing.expectEqual(!is_whole, shows(app, "Only a part of own.txt is read."));
        app.tick(notice_ms);
        try std.testing.expect(!shows(app, "Only a part"));
        _ = press(app, .{ .character = 'u' });
        try std.testing.expectEqual(!is_whole, shows(app, "Only the first 256 KiB of own.txt are read."));
    }
}

test "every screen renders in both themes, with and without data" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        const app = &test_app;
        initSample(app);
        for (0..3) |_| {
            app.render(&test_canvas, context);
            _ = press(app, .{ .named = .enter });
            for (0..3) |_| {
                app.render(&test_canvas, context);
                _ = press(app, .{ .character = 'c' });
                _ = press(app, .{ .character = 'x' });
            }
            if (app.page == .sky) {
                app.now = app.sky.pass.top.at;
                app.tick(0);
                app.render(&test_canvas, context);
                _ = press(app, .{ .named = .esc });
            }
            for ("pu") |key| {
                _ = press(app, .{ .character = key });
                app.render(&test_canvas, context);
                _ = press(app, .{ .named = .esc });
            }
            _ = press(app, .{ .character = 'c' });
        }
        // Nothing, then elements without a place, then a place without the right time.
        app.* = .{};
        app.restart();
        app.render(&test_canvas, context);
        app.useSamples();
        app.render(&test_canvas, context);
        app.places.sample = kit.place.sample;
        app.now = 0;
        app.restart();
        app.render(&test_canvas, context);
        try std.testing.expectEqual(0, app.goal);
    }
}

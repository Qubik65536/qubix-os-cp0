//! The screens of Aircraft: a radar with the user in the middle, a list with the nearest first, and
//! everything that one aircraft says. The same aircraft stays selected in all of them.

const std = @import("std");
const kit = @import("kit");
const mode_s = @import("mode_s.zig");
const samples = @import("samples.zig");
const traffic = @import("traffic.zig");

const geo = kit.geo;
const Aircraft = traffic.Aircraft;
const Element = kit.Element;

pub const Tab = enum { radar, list };

/// Kilometres from the middle of the radar to its rim. An antenna indoors hears some 50 km, and one
/// on a roof up to 400, where the Earth hides even the highest.
const ranges = [_]u16{ 25, 50, 100, 200, 400 };
const list_rows = 5;
const feet_to_metres = 0.3048;
const knots_to_kmh = 1.852;

/// Where the messages come from.
pub const Source = union(enum) {
    none,
    receiver: *kit.rtl_sdr.Receiver,
    /// Invented aircraft.
    sample: samples.Sender,
    /// A file of lines, played over and over.
    file: struct { text: []const u8, at: usize = 0 },
};

/// Lines of a file for each tick: 200 messages a second.
const lines_a_tick = 20;
/// What the antenna has to be for.
pub const band = "1090 MHz";
pub const tick_ms = 100;
const notice_ms = 4000;

/// Puts lines together from what comes in pieces.
const LineReader = struct {
    line: [64]u8 = undefined,
    length: usize = 0,

    /// The next line of the text, which is cut from its start. Null when it has no whole one.
    fn next(self: *LineReader, text: *[]const u8) ?[]const u8 {
        while (text.len > 0) {
            const byte = text.*[0];
            text.* = text.*[1..];
            if (byte == '\n') {
                defer self.length = 0;
                return self.line[0..self.length];
            }
            // No message is this long, so the rest of the line doesn't matter.
            if (self.length < self.line.len) {
                self.line[self.length] = byte;
                self.length += 1;
            }
        }
        return null;
    }
};

/// What the app needs from the system. It is null in pictures and most tests.
pub const System = struct {
    io: std.Io,
    environment: *const std.process.Environ.Map,
};

fn metres(feet: i32) f64 {
    return @as(f64, @floatFromInt(feet)) * feet_to_metres;
}

fn altitudeText(b: kit.Builder, aircraft: *const Aircraft) []const u8 {
    if (aircraft.is_on_ground) return "Ground";
    return b.format("{d:.0} m", .{metres(aircraft.altitude_ft orelse return "--")});
}

fn speedText(b: kit.Builder, aircraft: *const Aircraft) []const u8 {
    return b.format("{d:.0} km/h", .{(aircraft.speed_kt orelse return "--") * knots_to_kmh});
}

fn trackText(b: kit.Builder, aircraft: *const Aircraft) []const u8 {
    const track = aircraft.track orelse return "--";
    return b.format("{d:.0} deg {s}", .{ track, geo.compassPoint(track) });
}

fn metresASecond(climb_fpm: i32) f64 {
    return metres(climb_fpm) / 60;
}

pub const Radar = struct {
    system: ?System = null,
    source: Source = .none,
    traffic: traffic.Traffic = .{},
    places: kit.place.Places = .{},
    lines: LineReader = .{},
    /// The start of the receiver's program that the line in pieces is from.
    session: u32 = 0,
    now_ms: i64 = 0,
    /// Seconds since 1970, for the age of the fix.
    now_s: i64 = 0,

    tab: Tab = .radar,
    page: union(enum) { main, details, place: kit.place.Page } = .main,
    range: usize = 2,
    list: kit.ListState = .{ .rows = list_rows, .scroll = .as_needed },
    /// The aircraft by distance, by their place in the table.
    order: [traffic.max_aircraft]u16 = undefined,
    /// How many aircraft the order has.
    sorted: usize = 0,
    selected: ?u24 = null,

    /// Messages in the last whole second.
    rate: u64 = 0,
    counted: u64 = 0,
    counted_at: i64 = 0,
    is_changed: bool = true,
    drawn_at: i64 = 0,
    /// Another app gave up the receiver for this one, and the user was told.
    is_told: bool = false,
    /// Only the beginning of the file is played.
    is_part: bool = false,
    notice_left_ms: u32 = 0,

    fn here(self: *const Radar) ?geo.Place {
        return (self.places.current() orelse return null).place;
    }

    fn distance(self: *const Radar, aircraft: *const Aircraft) ?f64 {
        return geo.distanceKm(self.here() orelse return null, aircraft.place orelse return null);
    }

    /// The nearest first, then those without a place in the order in which they came.
    fn sort(self: *Radar) void {
        var far: [traffic.max_aircraft]f64 = undefined;
        self.sorted = self.traffic.count;
        for (self.traffic.all(), 0..) |*aircraft, index| {
            const km = self.distance(aircraft) orelse 1e6 + @as(f64, @floatFromInt(index));
            var at = index;
            while (at > 0 and far[at - 1] > km) : (at -= 1) {
                far[at] = far[at - 1];
                self.order[at] = self.order[at - 1];
            }
            far[at] = km;
            self.order[at] = @intCast(index);
        }
        // The nearest is selected until the user chooses one, and again when that one is gone.
        if (self.selected) |address| {
            for (self.order[0..self.traffic.count], 0..) |index, at| {
                if (self.traffic.items[index].address != address) continue;
                self.list.selected = at;
                return self.list.clamp(self.traffic.count);
            }
            self.selected = null;
            if (self.page == .details) self.page = .main;
        }
        self.list.reset();
    }

    fn current(self: *const Radar) ?*const Aircraft {
        if (self.traffic.count == 0) return null;
        return &self.traffic.items[self.order[@min(self.list.selected, self.traffic.count - 1)]];
    }

    fn take(self: *Radar, text: []const u8) void {
        var rest = text;
        while (self.lines.next(&rest)) |line| {
            const frame = mode_s.parseLine(line) orelse continue;
            self.traffic.take(mode_s.decode(&frame) orelse continue, self.here(), self.now_ms);
        }
    }

    /// Plays a file, or as many whole lines of it as fit into the limit.
    pub fn playFile(self: *Radar, text: []const u8, limit: usize) void {
        self.is_part = text.len > limit;
        self.source = .{ .file = .{ .text = if (self.is_part) text[0 .. std.mem.lastIndexOfScalar(u8, text[0..limit], '\n') orelse 0] else text } };
        if (self.is_part) self.notice_left_ms = notice_ms;
    }

    fn receive(self: *Radar, elapsed_ms: u32) void {
        self.notice_left_ms -|= elapsed_ms;
        switch (self.source) {
            .none => {},
            .receiver => |receiver| {
                receiver.tick(elapsed_ms);
                // The rest of a line that the last one didn't finish never comes.
                if (receiver.starts != self.session) {
                    self.session = receiver.starts;
                    self.lines.length = 0;
                }
                if (!self.is_told and receiver.other() != null) {
                    self.is_told = true;
                    self.notice_left_ms = notice_ms;
                }
                var buffer: [4096]u8 = undefined;
                // A limit, so that a program that never stops writing can't stop the keys.
                for (0..32) |_| {
                    const count = receiver.read(&buffer);
                    if (count == 0) break;
                    self.take(buffer[0..count]);
                }
            },
            .sample => |*sender| {
                // A long tick, as in the tests, goes in steps, so that the times are right.
                var left = elapsed_ms;
                const end = self.now_ms;
                while (left > 0) {
                    const step = @min(left, tick_ms);
                    left -= step;
                    self.now_ms = end - left;
                    var buffer: [4096]u8 = undefined;
                    var writer: std.Io.Writer = .fixed(&buffer);
                    sender.send(step, &writer) catch {};
                    self.take(writer.buffered());
                }
            },
            .file => |*file| for (0..lines_a_tick) |_| {
                if (file.at >= file.text.len) file.at = 0;
                const end = std.mem.indexOfScalarPos(u8, file.text, file.at, '\n') orelse file.text.len;
                self.take(file.text[file.at..end]);
                self.take("\n");
                file.at = end + 1;
            },
        }
    }

    pub fn tickInterval(self: *const Radar) ?u32 {
        return if (self.source == .none) null else tick_ms;
    }

    pub fn tick(self: *Radar, elapsed_ms: u32) void {
        self.now_ms += elapsed_ms;
        if (self.system) |system| self.now_s = std.Io.Clock.real.now(system.io).toSeconds();
        self.receive(elapsed_ms);
        const is_over = self.traffic.expire(self.now_ms);
        if (self.now_ms - self.counted_at >= 1000) {
            self.rate = (self.traffic.messages - self.counted) * 1000 / @as(u64, @intCast(self.now_ms - self.counted_at));
            self.counted = self.traffic.messages;
            self.counted_at = self.now_ms;
            self.sort();
            self.is_changed = true;
        } else if (is_over or self.sorted != self.traffic.count) self.sort();
        if (self.now_ms - self.drawn_at >= 500) {
            self.drawn_at = self.now_ms;
            self.is_changed = true;
        }
        self.list.clamp(self.traffic.count);
    }

    pub fn changed(self: *Radar) bool {
        defer self.is_changed = false;
        return self.is_changed;
    }

    /// The receiver has one user at a time, so this app lets go of it when it leaves the front.
    pub fn focused(self: *Radar, on: bool) void {
        if (self.source != .receiver) return;
        if (on) self.source.receiver.start() else self.source.receiver.stop();
        self.is_told = false;
        self.is_changed = true;
    }

    fn handlePlace(self: *Radar, page: *kit.place.Page, event: kit.KeyEvent) void {
        const system = self.system orelse {
            if (event.is(.esc)) self.page = .main;
            return;
        };
        switch (page.handleKey(&self.places, system.io, system.environment, event)) {
            .none => {},
            .changed => self.sort(),
            .closed => self.page = .main,
        }
    }

    fn handleMain(self: *Radar, event: kit.KeyEvent) kit.Action {
        if (event.key == .character and !event.repeat and !event.ctrl and !event.alt) switch (event.key.character) {
            'r' => {
                self.range = (self.range + 1) % ranges.len;
                return .none;
            },
            'p' => {
                if (self.system) |system| self.places.refresh(system.io, system.environment);
                self.page = .{ .place = .init(&self.places) };
                return .none;
            },
            else => {},
        };
        const way = kit.nav(event) orelse return .none;
        if ((way == .left or way == .right) and !event.repeat) self.tab = if (self.tab == .radar) .list else .radar;
        return self.handleSelection(event);
    }

    fn handleSelection(self: *Radar, event: kit.KeyEvent) kit.Action {
        switch (self.list.handleKey(event, self.traffic.count) orelse return .none) {
            .select => |index| self.selected = self.traffic.items[self.order[index]].address,
            .confirm => if (self.page == .main) {
                self.selected = self.current().?.address;
                self.page = .details;
            },
            .cancel => {
                if (self.page == .main) return .quit;
                self.page = .main;
            },
        }
        return .none;
    }

    pub fn handleKey(self: *Radar, event: kit.KeyEvent) kit.Action {
        // A text field also wants to know of releases.
        if (!event.down and self.page != .place) return .none;
        self.is_changed = true;
        switch (self.page) {
            .main => return self.handleMain(event),
            .details => return self.handleSelection(event),
            .place => |*page| self.handlePlace(page, event),
        }
        return .none;
    }

    /// Why nothing comes, in few words, or how much does.
    fn stateText(self: *const Radar, b: kit.Builder) struct { []const u8, kit.Role } {
        if (self.source == .receiver) if (self.source.receiver.problem) |problem| return .{ switch (problem) {
            .missing => "No rtl-sdr",
            .no_receiver, .lost => "No Receiver",
            .no_permission => "No Permission",
            .busy, .taken => "In Use",
            .failed => "Failed",
        }, .highlight };
        return .{ b.format("{d} msg/s", .{self.rate}), .text };
    }

    fn drawRadar(self: *const Radar, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const dial: kit.dial.Dial = .in(rect);
        dial.draw(canvas, theme, &.{ 0.25, 0.5, 0.75 });
        const middle = self.here() orelse return;
        const reach: f64 = @floatFromInt(ranges[self.range]);
        const chosen = if (self.current()) |aircraft| aircraft.address else 0;
        // The selected one last, over the others.
        for ([_]bool{ false, true }) |is_chosen| for (self.traffic.all()) |*aircraft| {
            if ((aircraft.address == chosen) != is_chosen) continue;
            const place = aircraft.place orelse continue;
            const share = geo.distanceKm(middle, place) / reach;
            const is_old = aircraft.hasOldPlace(self.now_ms);
            const color = if (is_old) theme.disabled else if (is_chosen) theme.highlight else theme.name;
            if (share > 1) {
                // Out of range: a mark on the rim in its direction.
                const rim = dial.at(geo.bearing(middle, place), 1);
                kit.dial.disc(canvas, rim, if (is_chosen) 3 else 1.5, color);
                if (is_chosen and is_old) kit.dial.ring(canvas, rim, 5, 1, theme.highlight);
                continue;
            }
            for (aircraft.trail[0..aircraft.trail_count]) |past| {
                const back = geo.distanceKm(middle, past) / reach;
                if (back <= 1) kit.dial.disc(canvas, dial.at(geo.bearing(middle, past), back), 0.8, if (is_chosen) theme.highlight else theme.icon);
            }
            const at = dial.at(geo.bearing(middle, place), share);
            // The selected one stays easy to find when it is as quiet as the others.
            if (is_chosen and is_old) kit.dial.ring(canvas, at, 9, 1, theme.highlight);
            if (aircraft.is_on_ground) {
                kit.dial.disc(canvas, at, 2, color);
                continue;
            }
            const track = aircraft.track orelse {
                // A circle, as a dot is one on the ground.
                kit.dial.ring(canvas, at, 3, 1, color);
                continue;
            };
            // Where it will be in a minute. From an old place that would be a guess.
            if (!is_old) if (aircraft.speed_kt) |speed| {
                const ahead = geo.moved(place, track, speed * knots_to_kmh / 60);
                const beyond = geo.distanceKm(middle, ahead) / reach;
                if (beyond <= 1) kit.dial.line(canvas, at, dial.at(geo.bearing(middle, ahead), beyond), 1, color);
            };
            kit.dial.arrow(canvas, at, track, if (is_chosen) 6 else 5, color);
        };
        kit.dial.disc(canvas, dial.centre, 2, theme.highlight);
    }

    fn reading(b: kit.Builder, label: []const u8, value: []const u8) Element {
        return b.row(.{ b.text(label).width(6 * kit.mono.advance).color(.text), b.text(value).color(.name) });
    }

    /// The name of an aircraft, copied into the frame.
    fn nameOf(b: kit.Builder, aircraft: *const Aircraft) []const u8 {
        var buffer: [8]u8 = undefined;
        return b.format("{s}", .{aircraft.name(&buffer)});
    }

    fn awayText(self: *const Radar, b: kit.Builder, aircraft: *const Aircraft) []const u8 {
        const km = self.distance(aircraft) orelse return "--";
        const was = if (aircraft.hasOldPlace(self.now_ms)) "Was " else "";
        return b.format("{s}{d:.0} km {s}", .{ was, km, geo.compassPoint(geo.bearing(self.here().?, aircraft.place.?)) });
    }

    fn radarBody(self: *const Radar, b: kit.Builder) Element {
        const state, const role = self.stateText(b);
        const side = b.column(.{}).grow().fillHeight();
        if (self.current()) |aircraft| {
            _ = side.child(.{
                b.text(nameOf(b, aircraft)).color(.highlight),
                reading(b, "Alt", altitudeText(b, aircraft)),
                reading(b, "Speed", speedText(b, aircraft)),
                reading(b, "Track", trackText(b, aircraft)),
                reading(b, "Climb", if (aircraft.climb_fpm) |climb| b.format("{s}{d:.0} m/s", .{ if (climb > 0) "+" else "", metresASecond(climb) }) else "--"),
                reading(b, "Away", self.awayText(b, aircraft)),
            });
        } else _ = side.child(b.text("Nothing Heard Yet").color(.text));
        return b.row(.{ b.paint(self, drawRadar).size(kit.ui.body_height, kit.ui.body_height), side.child(.{
            b.spacer(),
            b.row(.{ b.textf("Range {d} km", .{ranges[self.range]}).color(.text), b.spacer(), if (self.source == .sample) b.text("Sample").color(.text) else null }),
            b.row(.{ b.textf("{d} Heard", .{self.traffic.count}).color(.text), b.spacer(), b.text(state).color(role) }),
        }) }).gap(.large);
    }

    fn listBody(self: *const Radar, b: kit.Builder) Element {
        const columns = [_]kit.ui.TableColumn{ .{ .title = "Call" }, .{ .title = "m", .alignment = .end }, .{ .title = "km/h", .alignment = .end }, .{ .title = "km", .alignment = .end }, .{ .title = "Heard", .alignment = .end } };
        const count = self.traffic.count;
        const first = self.list.first(count);
        const shown = @min(count, first + list_rows) - first;
        var cells: [list_rows][columns.len][]const u8 = undefined;
        var rows: [list_rows][]const []const u8 = undefined;
        for (cells[0..shown], rows[0..shown], self.order[first..][0..shown]) |*cell, *row, index| {
            const aircraft = &self.traffic.items[index];
            cell.* = .{
                nameOf(b, aircraft),
                if (aircraft.is_on_ground) "Ground" else if (aircraft.altitude_ft) |feet| b.format("{d:.0}", .{metres(feet)}) else "--",
                if (aircraft.speed_kt) |speed| b.format("{d:.0}", .{speed * knots_to_kmh}) else "--",
                if (self.distance(aircraft)) |km| b.format("{s}{d:.0}", .{ if (aircraft.hasOldPlace(self.now_ms)) "~" else "", km }) else "--",
                b.format("{d} s", .{@divFloor(self.now_ms - aircraft.heard_at, 1000)}),
            };
            row.* = cell;
        }
        const state, const role = self.stateText(b);
        return b.column(.{
            b.table(&columns, rows[0..shown], .{ .selected = self.list.selected - first, .compact = true }),
            b.spacer(),
            b.row(.{ b.textf("{d} Heard", .{count}).color(.text), b.spacer(), if (self.source == .sample) b.text("Sample").color(.text) else null, b.spacer(), b.text(state).color(role) }).paddingX(.small),
        }).grow().fillHeight();
    }

    /// What the screen says while there is no aircraft, or no place to draw a radar around.
    fn emptyBody(self: *const Radar, b: kit.Builder) ?Element {
        if (self.source == .none) return b.emptyState("There is nothing to play.", .{ .detail = "QUBIX_ADSB names a file that can't be read." });
        if (self.traffic.count > 0) {
            if (self.tab == .list or self.here() != null) return null;
            return b.emptyState("Where are you?", .{ .detail = b.format("{d} aircraft {s} heard. P sets the place in the middle of the radar, from GPS or typed by hand. The list works without it.", .{ self.traffic.count, if (self.traffic.count == 1) "is" else "are" }) });
        }
        if (self.source == .receiver) if (self.source.receiver.problem) |problem| return b.emptyState(problem.message(), .{ .detail = problem.advice(band) });
        if (self.tab == .radar and self.here() != null) return null;
        return b.emptyState("It listens on 1090 MHz.", .{ .detail = "Nothing is heard yet. An antenna at a window or outside hears aircraft up to a few hundred km away." });
    }

    fn mainView(self: *const Radar, b: kit.Builder) kit.Screen {
        b.frame.tightHints();
        b.help(&.{ .{ .key = "F/X", .action = "Select an Aircraft" }, .{ .key = "Esc", .action = "Back" } });
        const pages: kit.widgets.PageIndicator = .{ .count = std.enums.values(Tab).len, .current = @backingInt(self.tab) };
        const empty = self.emptyBody(b);
        const range: kit.widgets.Hint = .{ .key = "R", .action = "Range" };
        const views: kit.widgets.Hint = .{ .key = "Z/C", .action = "View" };
        const place: kit.widgets.Hint = .{ .key = "P", .action = "Place" };
        const open: kit.widgets.Hint = .{ .key = "Ent", .action = "Open" };
        var title: [32]u8 = undefined;
        return .{
            .title = if (self.tab == .radar) "Aircraft / Radar" else "Aircraft / List",
            .body = empty orelse if (self.tab == .radar) self.radarBody(b) else self.listBody(b),
            .hints = if (self.traffic.count == 0 or empty != null)
                kit.Hints.of(&.{ views, place, .{ .key = "Esc", .action = "Back" } })
            else if (self.tab == .radar)
                kit.Hints.of(&.{ open, views, range, place })
            else
                kit.Hints.of(&.{ open, views, place }),
            .pages = pages,
            .notification = if (self.notice_left_ms == 0) null else if (self.is_part) "Only the first 1 MiB is played." else if (self.source != .receiver) null else if (self.source.receiver.other()) |name| b.format("{s} lets go of the receiver.", .{kit.appTitle(name, &title)}) else null,
        };
    }

    fn detailsView(self: *const Radar, b: kit.Builder) kit.Screen {
        const aircraft = self.current().?;
        const both = struct {
            fn text(builder: kit.Builder, metric: []const u8, comptime format: []const u8, value: anytype) []const u8 {
                return builder.format("{s} / " ++ format, .{ metric, value });
            }
        }.text;
        const altitude = if (aircraft.altitude_ft) |feet| both(b, altitudeText(b, aircraft), "{d} ft", feet) else altitudeText(b, aircraft);
        const speed = if (aircraft.speed_kt) |knots| b.format("{s} / {d:.0} kt{s}", .{ speedText(b, aircraft), knots, if (aircraft.is_air_speed) " in the Air" else "" }) else "--";
        const climb = if (aircraft.climb_fpm) |feet| both(b, b.format("{d:.1} m/s", .{metresASecond(feet)}), "{d} ft/min", feet) else "--";
        const is_old = aircraft.hasOldPlace(self.now_ms);
        const away = self.awayText(b, aircraft);
        // Nobody finds it in the sky where it was before.
        const look = if (is_old) "Old Place" else if (self.here() == null or aircraft.place == null or aircraft.altitude_ft == null) "--" else look: {
            var there = aircraft.place.?;
            there.altitude_km = metres(aircraft.altitude_ft.?) / 1000;
            const direction = geo.lookAt(self.here().?, geo.fromCentre(there));
            break :look b.format("{d:.0} deg Up, {d:.0} deg {s}", .{ direction.elevation, direction.azimuth, geo.compassPoint(direction.azimuth) });
        };
        var buffer: [40]u8 = undefined;
        const lines = [_]kit.Pair{
            .{ .label = "Altitude", .value = altitude },
            .{ .label = "Speed", .value = speed },
            .{ .label = if (aircraft.is_air_speed) "Heading" else "Track", .value = trackText(b, aircraft) },
            .{ .label = "Climb", .value = climb },
            .{ .label = "Away", .value = if (is_old) b.format("{s}, {d} s Ago", .{ away, @divFloor(self.now_ms - aircraft.place_at, 1000) }) else away },
            .{ .label = "Look", .value = look },
            .{ .label = "Place", .value = if (aircraft.place) |place| b.format("{s}", .{geo.write(place, &buffer)}) else "--" },
            .{ .label = "Kind", .value = mode_s.categoryName(aircraft.set, aircraft.category) orelse "Not Said" },
            .{ .label = "Address", .value = b.format("{X:0>6}", .{aircraft.address}) },
            .{ .label = "Heard", .value = b.format("{d} s Ago, {d} Messages", .{ @divFloor(self.now_ms - aircraft.heard_at, 1000), aircraft.messages }) },
        };
        const rows = b.column(.{}).paddingX(.small);
        for (lines) |each| _ = rows.child(b.row(.{ b.text(each.label).width(9 * kit.mono.advance).color(.text), b.text(each.value).color(.name) }));
        return .{
            .title = nameOf(b, aircraft),
            .body = rows,
            .hints = kit.Hints.of(&.{ .{ .key = "F/X", .action = "Other Aircraft" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }

    pub fn view(self: *const Radar, b: kit.Builder) kit.Screen {
        return switch (self.page) {
            .main => self.mainView(b),
            .details => self.detailsView(b),
            .place => |*page| page.view(b, "Aircraft", &self.places, self.now_s),
        };
    }

    /// The whole frame, for the snapshots, which draw it outside the runtime.
    pub fn render(self: *const Radar, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

/// Samples around the sample place, after they have flown for some seconds.
pub fn initSample(self: *Radar, seconds: u32) void {
    self.* = .{ .places = .{ .sample = kit.place.sample }, .source = .{ .sample = .{} } };
    for (0..seconds) |_| self.tick(1000);
}

/// The pictures of the documents.
pub const Example = enum { radar, list, details, missing };

/// Puts the app into the state of a picture. The receiver is the one that isn't there.
pub fn showExample(self: *Radar, example: Example, receiver: *kit.rtl_sdr.Receiver) void {
    initSample(self, 75);
    // One whose position didn't come for a while.
    for (self.traffic.items[0..self.traffic.count]) |*aircraft| if (aircraft.address == samples.first_address + 5) {
        aircraft.place_at = self.now_ms - 20_000;
    };
    switch (example) {
        .radar => self.selected = samples.first_address + 1,
        .list => self.tab = .list,
        .details => {
            self.selected = samples.first_address + 1;
            self.page = .details;
        },
        .missing => {
            receiver.problem = .missing;
            self.traffic.count = 0;
            self.source = .{ .receiver = receiver };
        },
    }
    self.sort();
}

fn press(app: *Radar, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    const action = app.handleKey(.{ .key = key, .down = true });
    _ = app.handleKey(.{ .key = key, .down = false });
    return action;
}

// Too large for the stack.
var test_app: Radar = undefined;
var test_canvas: kit.Canvas = .{};

/// Whether some text of the frame has this in it.
fn shows(app: *const Radar, wanted: []const u8) bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, app);
    for (0..ui.count) |index| switch (ui.element(@intCast(index)).content) {
        .text => |text| if (std.mem.indexOf(u8, text, wanted) != null) return true,
        else => {},
    };
    return false;
}

test "lines come in pieces, and one that is too long is left out" {
    const app = &test_app;
    app.* = .{};
    app.take("Tuned to 1090.00 MHz.\n*8D4840D6202C");
    try std.testing.expectEqual(0, app.traffic.count);
    app.take("C371C32CE0576098;\r\n" ++ "*8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D8D;\n*8D40621D58C382D690C8AC2863A7;\n");
    try std.testing.expectEqual(2, app.traffic.count);
    try std.testing.expectEqual(2, app.traffic.messages);
}

test "a line that the receiver didn't finish isn't joined with one of its next start" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/again", .{directory.sub_path});
    // A piece of a line at its first start, and at the second one a line in two pieces.
    const script = "if [ -e \"$1\" ]; then printf '*8D4840D6202C'; sleep 0.2; echo 'C371C32CE0576098;'; else : > \"$1\"; printf '*8D4840D6202'; fi; exec sleep 9";
    var receiver: kit.rtl_sdr.Receiver = .init(io, &.{ "sh", "-c", script, "sh", path });
    defer receiver.stop();
    const app = &test_app;
    app.* = .{ .source = .{ .receiver = &receiver } };
    app.focused(true);
    for (0..1000) |_| {
        app.tick(1);
        if (app.lines.length > 0) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expect(app.lines.length > 0);
    app.focused(false);
    app.focused(true);
    for (0..1000) |_| {
        app.tick(1);
        if (app.traffic.messages > 0) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqual(1, app.traffic.messages);
}

test "a file over the limit plays its whole lines, and the screen says so" {
    const app = &test_app;
    const line = "*8D40621D58C382D690C8AC2863A7;";
    const text = line ++ "\n" ++ line;
    for ([_]usize{ text.len, text.len - 1 }) |limit| {
        app.* = .{};
        app.playFile(text, limit);
        try std.testing.expectEqual(if (limit == text.len) text.len else line.len, app.source.file.text.len);
        try std.testing.expectEqual(limit != text.len, shows(app, "Only the first 1 MiB"));
        app.tick(notice_ms);
        try std.testing.expect(!shows(app, "Only the first"));
    }
}

test "the nearest comes first, and the selected one stays selected while they move" {
    const app = &test_app;
    initSample(app, 6);
    var last: f64 = 0;
    for (app.order[0..app.traffic.count]) |index| {
        const km = app.distance(&app.traffic.items[index]).?;
        try std.testing.expect(km >= last);
        last = km;
    }
    _ = press(app, .{ .character = 'x' });
    _ = press(app, .{ .character = 'x' });
    const address = app.current().?.address;
    for (0..200) |_| {
        app.tick(1000);
        try std.testing.expectEqual(address, app.current().?.address);
    }
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(app.page == .details);
    // It is gone a minute after its last message, and its details with it.
    app.source = .none;
    app.tick(traffic.gone_ms + 1000);
    try std.testing.expect(app.page == .main);
    try std.testing.expectEqual(0, app.traffic.count);
    try std.testing.expectEqual(.quit, press(app, .{ .named = .esc }));
}

test "an old place says so, and the radar shows it" {
    const app = &test_app;
    initSample(app, 6);
    _ = press(app, .{ .character = 'x' });
    const aircraft = &app.traffic.items[app.order[app.list.selected]];
    for ([_]bool{ false, true }) |is_old| {
        if (is_old) aircraft.place_at = app.now_ms - 20_000;
        app.page = .main;
        try std.testing.expectEqual(is_old, shows(app, "Was "));
        app.page = .details;
        try std.testing.expectEqual(is_old, shows(app, "Old Place"));
        try std.testing.expectEqual(is_old, shows(app, "20 s Ago"));
    }
}

test "a file plays over and over" {
    const app = &test_app;
    app.* = .{ .source = .{ .file = .{ .text = "*8D40621D58C382D690C8AC2863A7;\n*8D40621D58C386435CC412692AD6;" } } };
    app.tick(tick_ms);
    try std.testing.expectEqual(lines_a_tick, app.traffic.messages);
    try std.testing.expect(app.current().?.place != null);
}

test "every screen renders in both themes, with and without data" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        const app = &test_app;
        initSample(app, 30);
        for (0..ranges.len) |_| {
            app.render(&test_canvas, context);
            _ = press(app, .{ .character = 'r' });
        }
        for (0..12) |_| {
            _ = press(app, .{ .named = .enter });
            app.render(&test_canvas, context);
            _ = press(app, .{ .named = .esc });
            _ = press(app, .{ .character = 'c' });
            _ = press(app, .{ .character = 'x' });
            app.render(&test_canvas, context);
        }
        app.places.sample = null;
        for (0..2) |_| {
            app.render(&test_canvas, context);
            _ = press(app, .{ .character = 'c' });
        }
        _ = press(app, .{ .character = 'p' });
        app.render(&test_canvas, context);
        app.* = .{};
        app.render(&test_canvas, context);
        var receiver: kit.rtl_sdr.Receiver = .init(std.testing.io, &.{"rtl_adsb"});
        app.source = .{ .receiver = &receiver };
        app.render(&test_canvas, context);
        for (std.enums.values(kit.rtl_sdr.Problem)) |problem| {
            receiver.problem = problem;
            app.render(&test_canvas, context);
        }
    }
}

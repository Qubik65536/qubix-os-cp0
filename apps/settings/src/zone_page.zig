//! The time zone: a list of places to search, and the date and time to type when no network sets them.

const std = @import("std");
const kit = @import("kit");

const Place = kit.zones.Place;

/// A few lines as zone.tab has them.
const sample_places = "PT\t+3843-00908\tEurope/Lisbon\nNP\t+2743+08519\tAsia/Kathmandu\nJP\t+353916+1394441\tAsia/Tokyo\nUS\t+404251-0740023\tAmerica/New_York\n" ++
    "AU\t-3352+15113\tAustralia/Sydney\nBR\t-2332-04637\tAmerica/Sao_Paulo\nFR\t+4852+00220\tEurope/Paris\n";

pub const ZonePage = struct {
    /// Null in the emulator and in pictures, where the list is a short one.
    io: ?std.Io = null,
    database: kit.zones.Database = undefined,
    folder: [256]u8 = undefined,
    has_places: bool = false,
    field: kit.TextField = .init(24),
    list: kit.ListState = .{ .rows = 5, .scroll = .as_needed, .typing = true },
    /// The places that match, as their numbers in the database.
    found: [kit.zones.max_places]u16 = undefined,
    count: usize = 0,

    fn search(self: *ZonePage) void {
        self.count = 0;
        self.list.reset();
        if (!self.has_places) return;
        for (self.database.all(), 0..) |place, index| if (place.matches(self.field.text())) {
            self.found[self.count] = @intCast(index);
            self.count += 1;
        };
    }

    /// Opens on the zone in use.
    pub fn open(self: *ZonePage, zone: []const u8) void {
        if (self.io) |io| {
            self.has_places = self.database.load(io, "", &self.folder);
        } else {
            self.database.parse(sample_places);
            self.has_places = true;
        }
        self.field = .init(24);
        self.search();
        if (!self.has_places) return;
        for (self.database.all(), 0..) |place, index| if (std.mem.eql(u8, place.zone, zone)) {
            self.list.selected = index;
        };
        self.list.clamp(self.count);
    }

    fn offsetOf(self: *const ZonePage, place: Place) ?i16 {
        return if (self.io == null) null else self.database.offsetMinutes(place.zone);
    }

    /// The zone that was chosen, once Enter was pressed on one.
    pub const Outcome = union(enum) { none, back, chosen: []const u8 };

    pub fn handleKey(self: *ZonePage, event: kit.KeyEvent) Outcome {
        switch (self.field.handleKey(event)) {
            .changed => {
                self.search();
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        if (!event.down) return .none;
        return switch (self.list.handleKey(event, self.count) orelse return .none) {
            .select => .none,
            .confirm => |row| .{ .chosen = self.database.places[self.found[row]].zone },
            .cancel => .back,
        };
    }

    pub fn view(self: *const ZonePage, b: kit.Builder) kit.Screen {
        var items: [5]kit.ui.ListItem = undefined;
        const first = self.list.first(self.count);
        const shown = self.found[first..@min(first + items.len, self.count)];
        for (items[0..shown.len], shown) |*item, index| {
            const place = self.database.places[index];
            var buffer: [16]u8 = undefined;
            item.* = .{ .label = place.name, .value = if (self.offsetOf(place)) |minutes| b.format("{s}", .{kit.zones.printOffset(minutes, &buffer)}) else null };
        }
        return .{
            .title = "Date / Time Zone",
            .body = b.column(.{
                b.input(&self.field, "City"),
                if (self.count == 0) b.emptyState(if (self.has_places) "No place has that name." else "There is no list of time zones here.", .{}) else b.listWindow(&self.list, items[0..shown.len], self.count, .{ .density = .compact, .scroll_bar = true }),
            }).gap(.screen),
            .hints = .of(&.{ .{ .key = "^v", .action = "Select" }, .{ .key = "Ent", .action = "Use" }, .{ .key = "Esc", .action = "Back" } }),
            .focus = &self.field,
        };
    }
};

const Fields = kit.Form(.{
    .date = kit.field("Date", kit.TextField.init(10)),
    .time = kit.field("Time", kit.TextField.init(5)),
});

fn isTime(text: []const u8) bool {
    if (text.len != 5 or text[2] != ':' or std.mem.indexOfNone(u8, text, "0123456789:") != null) return false;
    const hour = std.fmt.parseInt(u8, text[0..2], 10) catch return false;
    const minute = std.fmt.parseInt(u8, text[3..], 10) catch return false;
    return hour < 24 and minute < 60;
}

pub const ClockPage = struct {
    form: Fields = .{},
    chosen: kit.Text(20) = .{},

    pub fn open(self: *ClockPage, now: kit.time.DateTime) void {
        self.form = .{};
        var buffer: [16]u8 = undefined;
        self.form.control(.date).setText(std.fmt.bufPrint(&buffer, "{d:0>4}-{d:0>2}-{d:0>2}", .{ now.year, now.month, now.day }) catch unreachable);
        self.form.control(.time).setText(std.fmt.bufPrint(&buffer, "{d:0>2}:{d:0>2}", .{ now.hour, now.minute }) catch unreachable);
    }

    /// Gives the date and time as timedatectl takes them.
    pub fn handleKey(self: *ClockPage, event: kit.KeyEvent) ZonePage.Outcome {
        if (self.form.handleKey(event) != .ignored or !event.down) return .none;
        if (event.is(.esc)) return .back;
        if (!event.is(.enter) or event.repeat) return .none;
        const date = self.form.value(.date);
        _ = kit.Date.parse(date) catch {
            self.form.reject(.date);
            return .none;
        };
        // timedatectl wants the zeros in front.
        if (date.len != 10 or date[4] != '-' or date[7] != '-') {
            self.form.reject(.date);
            return .none;
        }
        if (!isTime(self.form.value(.time))) {
            self.form.reject(.time);
            return .none;
        }
        self.chosen.print("{s} {s}:00", .{ date, self.form.value(.time) });
        return .{ .chosen = self.chosen.get() };
    }

    pub fn view(self: *const ClockPage, b: kit.Builder) kit.Screen {
        const is_wrong = self.form.invalid.count() > 0;
        return .{
            .title = "Date / Set",
            .body = b.column(.{ self.form.view(b), b.text(if (is_wrong) "Type it like 2026-12-22 and 14:05." else "Use year-month-day, and 24 hours.") }).gap(.medium).padding(.medium),
            .hints = .of(&.{ .{ .key = "Tab", .action = "Field" }, .{ .key = "Ent", .action = "Set" }, .{ .key = "Esc", .action = "Cancel" } }),
            .focus = self.form.textFocus(),
        };
    }
};

fn typeText(page: anytype, text: []const u8) void {
    for (text) |character| _ = page.handleKey(.{ .key = .{ .character = character }, .down = true });
}

test "a wrong date or time is marked, and a right one is given as timedatectl takes it" {
    var page: ClockPage = .{};
    page.open(.{ .year = 2026, .month = 2, .day = 7, .hour = 9, .minute = 5 });
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    try std.testing.expectEqualStrings("2026-02-07 09:05:00", page.handleKey(enter).chosen);
    for ([_][]const u8{ "2026-13-07", "2026-02-30", "2100-02-29", "2026-1_2-7", "+2026-12-7", "2026-1-012", "2026-12-7" }) |date| {
        page.open(.{ .year = 2026, .month = 2, .day = 7, .hour = 9, .minute = 5 });
        page.form.control(.date).setText(date);
        try std.testing.expectEqual(.none, page.handleKey(enter));
        try std.testing.expect(page.form.invalid.contains(.date));
    }
    page.form.control(.date).setText("2026-12-07");
    page.form.control(.time).setText("24:00");
    try std.testing.expectEqual(.none, page.handleKey(enter));
    try std.testing.expect(page.form.focus == .time);
    for ([_][]const u8{ "9:05", "09.05", "ab:cd", "09:60", "+9:05", "09:+5", "" }) |text| try std.testing.expect(!isTime(text));
}

var test_page: ZonePage = .{};

test "a place is found by its name, and Enter gives its zone" {
    test_page = .{ .io = std.testing.io };
    const page = &test_page;
    page.open("Europe/Lisbon");
    if (!page.has_places) return error.SkipZigTest;
    try std.testing.expectEqualStrings("Europe/Lisbon", page.handleKey(.{ .key = .{ .named = .enter }, .down = true }).chosen);
    typeText(page, "kath");
    try std.testing.expectEqual(1, page.count);
    try std.testing.expectEqualStrings("Asia/Kathmandu", page.handleKey(.{ .key = .{ .named = .enter }, .down = true }).chosen);
    typeText(page, "zz");
    try std.testing.expectEqual(.none, page.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
    try std.testing.expectEqual(.back, page.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
}

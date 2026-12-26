//! Pages of readings: the battery, the storage, and the device itself. They only show, and are read again
//! every few seconds while they are open.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

const read_every_ms = 3000;
const max_facts = 12;
const version = kit.version;

pub const Subject = enum { battery, storage, about };

const Fact = struct { label: []const u8, value: kit.Text(40) = .{} };

/// Reads a number of a line such as "POWER_SUPPLY_VOLTAGE_NOW=4102000".
fn number(text: []const u8, name: []const u8) ?i64 {
    return std.fmt.parseInt(i64, word(text, name) orelse return null, 10) catch null;
}

fn word(text: []const u8, name: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const equals = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        if (std.mem.eql(u8, line[0..equals], name)) return std.mem.trim(u8, line[equals + 1 ..], "\" \r");
    }
    return null;
}

/// A value of so many thousandths with some digits after the point, such as 4.10.
fn decimal(b: *kit.Text(40), thousandths: i64, digits: usize, unit: []const u8) void {
    const size: u64 = @abs(thousandths);
    const sign: []const u8 = if (thousandths < 0) "-" else "";
    if (digits == 1) {
        b.print("{s}{d}.{d} {s}", .{ sign, size / 1000, size % 1000 / 100, unit });
    } else b.print("{s}{d}.{d:0>2} {s}", .{ sign, size / 1000, size % 1000 / 10, unit });
}

pub const Facts = struct {
    io: std.Io = undefined,
    subject: Subject = .battery,
    is_sample: bool = true,
    /// The panel of the emulator is the battery there, also when the other pages read that computer: its battery is another one.
    has_panel: bool = false,
    /// The state of the device as the top of the screen shows it.
    status: kit.widgets.DeviceStatus = .{},
    /// What the driver of the battery said last, and how long ago. The top of the screen survives one look without an answer too.
    said: [2048]u8 = undefined,
    said_length: usize = 0,
    said_ms: u32 = 0,
    /// The root of Linux's files. Tests have a folder of their own.
    root: []const u8 = "",
    user: []const u8 = "",
    home: []const u8 = "",
    facts: [max_facts]Fact = undefined,
    count: usize = 0,
    list: kit.ListState = .{ .rows = 6, .scroll = .as_needed },
    /// The row that a key has chosen. It stays the chosen one while other rows come and go, and also while it is gone itself.
    chosen: []const u8 = "",
    left_ms: u32 = 0,

    fn add(self: *Facts, label: []const u8) *kit.Text(40) {
        self.facts[self.count] = .{ .label = label };
        self.count += 1;
        return &self.facts[self.count - 1].value;
    }

    fn put(self: *Facts, label: []const u8, comptime format: []const u8, arguments: anytype) void {
        self.add(label).print(format, arguments);
    }

    fn readFile(self: *const Facts, path: []const u8, buffer: []u8) []const u8 {
        var path_buffer: [256]u8 = undefined;
        const whole = std.fmt.bufPrint(&path_buffer, "{s}{s}", .{ self.root, path }) catch return "";
        return std.mem.trim(u8, std.Io.Dir.cwd().readFile(self.io, whole, buffer) catch return "", " \n\x00");
    }

    /// Takes what the driver of the battery says about it, in millionths and tenths. The charge and the charger are those of the top of the
    /// screen: the system read them for its warnings too, up to 5 seconds before or after this. Two looks of their own could say Charging
    /// below "Connect the charger.".
    fn takeBattery(self: *Facts, text: []const u8) void {
        const status = self.status;
        const word_of_driver = word(text, "POWER_SUPPLY_STATUS") orelse "";
        const state: []const u8 = if (status.charging)
            "Charging"
        else if (!status.plugged)
            "Discharging"
        else if (std.mem.eql(u8, word_of_driver, "Full") or (status.battery == 100 and !std.mem.eql(u8, word_of_driver, "Not charging")))
            "Full"
        else
            "Not charging";
        if (status.battery_unknown) {
            self.put("Charge", "Unknown", .{});
            if (number(text, "POWER_SUPPLY_PRESENT") orelse 1 != 1) self.put("State", "Not There", .{});
        } else {
            self.put("Charge", "{d}%", .{status.battery});
            self.put("State", "{s}", .{state});
        }
        // The charger has just come or gone, and only one of the two looks knows it. The current would contradict the state until the
        // other one follows.
        const is_later = !status.battery_unknown and word_of_driver.len > 0 and
            (std.mem.eql(u8, word_of_driver, "Charging") != status.charging or std.mem.eql(u8, word_of_driver, "Discharging") == (status.plugged or status.charging));
        const current = number(text, "POWER_SUPPLY_CURRENT_NOW");
        if (!status.battery_unknown and !status.plugged and !status.charging) if (number(text, "POWER_SUPPLY_CHARGE_NOW")) |now| if (current) |flow| {
            if (is_later) self.put("Lasts About", "...", .{}) else if (flow < -1000) {
                const minutes: u64 = @intCast(@divTrunc(now * 60, -flow));
                self.put("Lasts About", "{d} h {d} min", .{ minutes / 60, minutes % 60 });
            }
        };
        if (number(text, "POWER_SUPPLY_VOLTAGE_NOW")) |voltage| decimal(self.add("Voltage"), @divTrunc(voltage, 1000), 2, "V");
        if (current) |flow| if (is_later) self.put("Current", "...", .{}) else self.put("Current", "{d} mA", .{@divTrunc(flow, 1000)});
        if (number(text, "POWER_SUPPLY_TEMP")) |temperature| decimal(self.add("Temperature"), temperature * 100, 1, "C");
        const full = number(text, "POWER_SUPPLY_CHARGE_FULL");
        if (full) |size| self.put("Full Charge", "{d} mAh", .{@divTrunc(size, 1000)});
        if (number(text, "POWER_SUPPLY_CHARGE_FULL_DESIGN")) |design| if (design > 0) if (full) |size| self.put("Of a New Battery", "{d}%", .{@divTrunc(size * 100, design)});
        if (number(text, "POWER_SUPPLY_CYCLE_COUNT")) |cycles| self.put("Charge Cycles", "{d}", .{cycles});
    }

    /// Asks the driver. False without a gauge, beside a second one that could be meant, and when it doesn't answer.
    fn askDriver(self: *Facts) bool {
        var path: [256]u8 = undefined;
        const folder = std.fmt.bufPrint(&path, "{s}" ++ kit.battery.folder, .{self.root}) catch return false;
        var supplies = std.Io.Dir.cwd().openDir(self.io, folder, .{ .iterate = true }) catch return false;
        defer supplies.close(self.io);
        var supply = supplies.openDir(self.io, kit.battery.find(self.io, supplies) orelse return false, .{}) catch return false;
        defer supply.close(self.io);
        var buffer: [2048]u8 = undefined;
        const text = supply.readFile(self.io, "uevent", &buffer) catch return false;
        @memcpy(self.said[0..text.len], text);
        self.said_length = text.len;
        self.said_ms = 0;
        return true;
    }

    fn readBattery(self: *Facts) void {
        // An old answer goes at the second look without a new one, or when the charge is unknown. The files with the charge can still
        // answer without this one, and an old time left beside a new charge would look like a new one.
        if (!self.askDriver() and (self.status.battery_unknown or self.said_ms >= 2 * read_every_ms)) self.said_length = 0;
        self.takeBattery(self.said[0..self.said_length]);
    }

    fn takeSpace(self: *Facts, name: []const u8, space: kit.apt.Space) void {
        const sizes = [_]struct { []const u8, u64 }{ .{ name, space.total }, .{ "  Used", space.total -| space.free }, .{ "  Free", space.free } };
        for (sizes) |size| {
            const megabytes = size[1] / (1000 * 1000);
            const value = self.add(size[0]);
            if (megabytes < 1000) value.print("{d} MB", .{megabytes}) else decimal(value, @intCast(megabytes), 1, "GB");
        }
    }

    fn readStorage(self: *Facts) void {
        const places = [_][2][]const u8{ .{ "Card", if (self.home.len > 0) self.home else "/" }, .{ "Start Partition", "/boot/firmware" } };
        for (places) |place| {
            var folder = std.Io.Dir.cwd().openDir(self.io, place[1], .{}) catch continue;
            defer folder.close(self.io);
            self.takeSpace(place[0], kit.apt.spaceOf(folder) orelse continue);
        }
    }

    fn readAbout(self: *Facts) void {
        var buffer: [4096]u8 = undefined;
        const name = self.readFile("/etc/hostname", &buffer);
        if (name.len > 0) self.add("Name").setForeign(name);
        if (self.user.len > 0) self.add("User").setForeign(self.user);
        self.put("Qubix OS", "{s}", .{version});
        const model = self.readFile("/proc/device-tree/model", &buffer);
        if (model.len > 0) self.add("Computer").setForeign(if (std.mem.startsWith(u8, model, "Raspberry Pi ")) model["Raspberry Pi ".len..] else model);
        const system = word(self.readFile("/etc/os-release", &buffer), "PRETTY_NAME") orelse "";
        if (system.len > 0) {
            var short: kit.Text(40) = .{};
            // The long name of Debian has no room.
            if (std.mem.cutPrefix(u8, system, "Debian GNU/Linux ")) |release| short.print("Debian {s}", .{release}) else short.set(system);
            self.add("System").setForeign(short.get());
        }
        const release = self.readFile("/proc/sys/kernel/osrelease", &buffer);
        if (release.len > 0) self.add("Linux").setForeign(release);
        var lines = std.mem.tokenizeScalar(u8, self.readFile("/proc/meminfo", &buffer), '\n');
        while (lines.next()) |line| {
            const rest = std.mem.cutPrefix(u8, line, "MemTotal:") orelse continue;
            const size = std.mem.trim(u8, rest, " kB");
            self.put("Memory", "{d} MB", .{(std.fmt.parseInt(u64, size, 10) catch break) / 1024});
            break;
        }
        const seconds = std.fmt.parseInt(u64, std.mem.sliceTo(self.readFile("/proc/uptime", &buffer), '.'), 10) catch return;
        self.put("On For", "{d} h {d} min", .{ seconds / 3600, seconds / 60 % 60 });
    }

    /// An invented battery at the charge and on the charger that the emulator simulates. How full it is decides the time left and, roughly,
    /// the voltage. Nothing simulates the rest.
    fn takeSample(self: *Facts) void {
        const status = self.status;
        if (status.battery_unknown) return self.takeBattery("");
        const full = 1454;
        const percent: u32 = status.battery;
        var buffer: [400]u8 = undefined;
        self.takeBattery(std.fmt.bufPrint(&buffer, "POWER_SUPPLY_VOLTAGE_NOW={d}\nPOWER_SUPPLY_CURRENT_NOW={d}\nPOWER_SUPPLY_TEMP=271\n" ++
            "POWER_SUPPLY_CHARGE_NOW={d}\nPOWER_SUPPLY_CHARGE_FULL={d}\nPOWER_SUPPLY_CHARGE_FULL_DESIGN=1500000\nPOWER_SUPPLY_CYCLE_COUNT=12\n", .{
            3_338_000 + 8000 * percent, @as(i32, if (status.charging) 300_000 else if (status.plugged) 0 else -212_000), full * 10 * percent, full * 1000,
        }) catch unreachable);
    }

    fn showSample(self: *Facts) void {
        switch (self.subject) {
            .battery => self.takeSample(),
            .storage => {
                self.takeSpace("Card", .{ .total = 30_400_000_000, .free = 20_200_000_000 });
                self.takeSpace("Start Partition", .{ .total = 528_000_000, .free = 436_000_000 });
            },
            .about => {
                const values = [_][2][]const u8{ .{ "Name", "sample-device" }, .{ "User", "ada" }, .{ "Qubix OS", version }, .{ "Computer", "Compute Module 0" }, .{ "System", "Debian 13" }, .{ "Memory", "352 MB" } };
                for (values) |value| self.put(value[0], "{s}", .{value[1]});
            },
        }
    }

    fn showsSample(self: *const Facts) bool {
        return self.is_sample or (self.subject == .battery and self.has_panel);
    }

    /// Whether this row has the name that was chosen. Two rows of a page can have one name.
    fn isChosen(self: *const Facts, index: usize) bool {
        return index < self.count and std.mem.eql(u8, self.facts[index].label, self.chosen);
    }

    /// Keeps the chosen row through rows that come and go above it.
    fn keepChosen(self: *Facts) void {
        if (!self.isChosen(self.list.selected)) for (0..self.count) |index| if (self.isChosen(index)) {
            self.list.selected = index;
            break;
        };
        self.list.clamp(self.count);
    }

    fn read(self: *Facts) void {
        self.count = 0;
        self.left_ms = read_every_ms;
        if (self.showsSample()) self.showSample() else switch (self.subject) {
            .battery => self.readBattery(),
            .storage => self.readStorage(),
            .about => self.readAbout(),
        }
        self.keepChosen();
    }

    /// Takes the state of the device before a frame shows it, so that the page and the top of the screen change together. The keys then
    /// move in the rows that one sees.
    pub fn follow(self: *Facts, status: kit.widgets.DeviceStatus, is_open: bool) void {
        const before = self.status;
        self.status = status;
        if (!is_open or self.subject != .battery) return;
        if (before.battery != status.battery or before.battery_unknown != status.battery_unknown or before.charging != status.charging or before.plugged != status.plugged) self.read();
    }

    pub fn open(self: *Facts, subject: Subject) void {
        self.subject = subject;
        self.list.reset();
        self.chosen = "";
        self.said_length = 0;
        self.read();
    }

    pub fn tickInterval(self: *const Facts) ?u32 {
        return if (self.showsSample()) null else self.left_ms;
    }

    pub fn tick(self: *Facts, elapsed_ms: u32) void {
        self.left_ms -|= elapsed_ms;
        self.said_ms +|= elapsed_ms;
        if (self.left_ms == 0) self.read();
    }

    pub fn handleKey(self: *Facts, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        const outcome = self.list.handleKey(event, self.count) orelse return .none;
        if (outcome == .select) self.chosen = self.facts[self.list.selected].label;
        return if (outcome == .cancel) .back else .none;
    }

    /// The keys that move are named as soon as there are two rows, also when all of them fit: they change which row is chosen.
    fn hints(self: *const Facts) kit.Hints {
        const back: kit.widgets.Hint = .{ .key = "Esc", .action = "Back" };
        return .of(if (self.count > 1) &.{ .{ .key = "F/X", .action = "Move" }, back } else &.{back});
    }

    pub fn view(self: *const Facts, b: kit.Builder) kit.Screen {
        var items: [6]kit.ui.ListItem = undefined;
        const first = self.list.first(self.count);
        const shown = self.facts[first..@min(first + items.len, self.count)];
        for (items[0..shown.len], shown) |*item, *fact| item.* = .{ .label = fact.label, .value = b.format("{s}", .{fact.value.get()}) };
        return .{
            .title = switch (self.subject) {
                .battery => "Power / Battery",
                .storage => "Device / Storage",
                .about => "Device / About",
            },
            .body = if (self.count == 0) b.emptyState("Linux says nothing about it.", .{}) else b.listWindow(&self.list, items[0..shown.len], self.count, .{ .density = .compact, .scroll_bar = true }),
            .hints = self.hints(),
        };
    }
};

fn valueOf(facts: *const Facts, label: []const u8) ?[]const u8 {
    for (facts.facts[0..facts.count]) |*fact| if (std.mem.eql(u8, fact.label, label)) return fact.value.get();
    return null;
}

/// Follows the gauge as the system does it.
fn followGauge(facts: *Facts, directory: std.Io.Dir) !void {
    var supplies = try directory.openDir(facts.io, kit.battery.folder[1..], .{ .iterate = true });
    defer supplies.close(facts.io);
    const reading = kit.battery.read(facts.io, supplies);
    facts.follow(if (reading) |found| .{ .battery = found.percent, .charging = found.charging, .plugged = found.plugged } else .{ .battery_unknown = true }, true);
}

test "the battery's readings in units that people know" {
    var facts: Facts = .{ .status = .{ .battery = 78 } };
    facts.open(.battery);
    const expected = [_][2][]const u8{ .{ "Charge", "78%" }, .{ "Lasts About", "5 h 20 min" }, .{ "Voltage", "3.96 V" }, .{ "Current", "-212 mA" }, .{ "Temperature", "27.1 C" }, .{ "Full Charge", "1454 mAh" }, .{ "Of a New Battery", "96%" }, .{ "Charge Cycles", "12" } };
    for (expected) |pair| try std.testing.expectEqualStrings(pair[1], valueOf(&facts, pair[0]).?);
    // A charging battery lasts no time, and what the driver doesn't say gives no rows.
    facts.count = 0;
    facts.status = .{ .battery = 40, .charging = true, .plugged = true };
    facts.takeBattery("POWER_SUPPLY_CURRENT_NOW=300000\nPOWER_SUPPLY_CHARGE_NOW=100\nnonsense\n");
    try std.testing.expectEqual(3, facts.count);
}

test "the sample battery is the one that the emulator simulates" {
    const io = std.testing.io;
    const Case = struct { status: kit.widgets.DeviceStatus, charge: []const u8, state: ?[]const u8, lasts: ?[]const u8 };
    // The panel decides also in an emulator that may use that computer. It has no such gauge, or another one.
    for ([_]Facts{ .{}, .{ .io = io, .is_sample = false, .has_panel = true, .root = "/nowhere" } }) |started| {
        var facts = started;
        facts.open(.battery);
        try std.testing.expectEqual(null, facts.tickInterval());
        for ([_]Case{
            .{ .status = .{ .battery = 78 }, .charge = "78%", .state = "Discharging", .lasts = "5 h 20 min" },
            .{ .status = .{ .battery = 3 }, .charge = "3%", .state = "Discharging", .lasts = "0 h 12 min" },
            .{ .status = .{ .battery = 25, .charging = true, .plugged = true }, .charge = "25%", .state = "Charging", .lasts = null },
            // The panel has no charger of its own.
            .{ .status = .{ .battery = 25, .charging = true }, .charge = "25%", .state = "Charging", .lasts = null },
            .{ .status = .{ .battery = 100, .plugged = true }, .charge = "100%", .state = "Full", .lasts = null },
            .{ .status = .{ .battery = 40, .plugged = true }, .charge = "40%", .state = "Not charging", .lasts = null },
            .{ .status = .{ .battery = 3, .battery_unknown = true }, .charge = "Unknown", .state = null, .lasts = null },
        }) |case| {
            facts.follow(case.status, true);
            try std.testing.expectEqualStrings(case.charge, valueOf(&facts, "Charge").?);
            for ([_][]const u8{ "State", "Lasts About" }, [_]?[]const u8{ case.state, case.lasts }) |label, wanted| {
                const found = valueOf(&facts, label);
                if (wanted) |words| try std.testing.expectEqualStrings(words, found.?) else try std.testing.expectEqual(null, found);
            }
        }
        // The other pages keep their own source, and a page that isn't open waits.
        facts.follow(.{ .battery = 50 }, false);
        try std.testing.expectEqualStrings("Unknown", valueOf(&facts, "Charge").?);
        if (!facts.is_sample) {
            facts.subject = .about;
            try std.testing.expect(!facts.showsSample());
        }
    }
}

test "the chosen row stays while others come and go, and each key moves in the rows that one sees" {
    const press = struct {
        fn press(facts: *Facts, key: kit.NamedKey) void {
            _ = facts.handleKey(.{ .key = .{ .named = key }, .down = true });
        }

        fn chosen(facts: *const Facts) []const u8 {
            return facts.facts[facts.list.selected].label;
        }
    };
    var facts: Facts = .{ .status = .{ .battery = 83 } };
    facts.open(.battery);
    for (0..8) |_| press.press(&facts, .down);
    try std.testing.expectEqualStrings("Charge Cycles", press.chosen(&facts));
    facts.follow(.{ .battery = 83, .charging = true, .plugged = true }, true);
    try std.testing.expectEqualStrings("Charge Cycles", press.chosen(&facts));
    press.press(&facts, .up);
    try std.testing.expectEqualStrings("Of a New Battery", press.chosen(&facts));
    // Keys on the only row change nothing, so the place is the same afterwards.
    for ([_]bool{ false, true }) |has_keys| {
        facts.follow(.{ .battery_unknown = true }, true);
        try std.testing.expectEqualStrings("Charge", press.chosen(&facts));
        if (has_keys) {
            for (0..10) |_| press.press(&facts, .down);
            for (0..3) |_| press.press(&facts, .up);
        }
        facts.follow(.{ .battery = 87 }, true);
        try std.testing.expectEqualStrings("Of a New Battery", press.chosen(&facts));
        try std.testing.expect(facts.list.selected >= facts.list.top and facts.list.selected < facts.list.top + facts.list.rows);
    }
    // The chosen row goes itself: the next key starts from the one in its place.
    for (0..5) |_| press.press(&facts, .up);
    try std.testing.expectEqualStrings("Lasts About", press.chosen(&facts));
    facts.follow(.{ .battery = 87, .plugged = true }, true);
    try std.testing.expectEqualStrings("Voltage", press.chosen(&facts));
    press.press(&facts, .up);
    try std.testing.expectEqualStrings("State", press.chosen(&facts));
    // Two rows of the storage have one name each time.
    facts.open(.storage);
    for (0..4) |_| press.press(&facts, .down);
    facts.read();
    try std.testing.expectEqual(4, facts.list.selected);
}

test "a page names the keys that move exactly when they can" {
    for (0..max_facts + 1) |count| for ([_]kit.NamedKey{ .down, .up }) |key| {
        var facts: Facts = .{};
        for (0..count) |index| facts.put("Row", "{d}", .{index});
        if (key == .up) facts.list.selected = count -| 1;
        const before = facts.list.selected;
        _ = facts.handleKey(.{ .key = .{ .named = key }, .down = true });
        const moves = facts.list.selected != before;
        try std.testing.expectEqual(moves, count > 1);
        try std.testing.expectEqual(@as(usize, if (moves) 2 else 1), facts.hints().slice().len);
    };
}

test "the page says what the top of the screen says, whichever looks first" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.createDirPath(io, "sys/class/power_supply/bq27220-0");
    const say = struct {
        fn say(dir: std.Io.Dir, state: []const u8, flow: i32) !void {
            var buffer: [200]u8 = undefined;
            const text = try std.fmt.bufPrint(&buffer, "POWER_SUPPLY_STATUS={s}\nPOWER_SUPPLY_CHARGE_NOW=60000\nPOWER_SUPPLY_CURRENT_NOW={d}\nPOWER_SUPPLY_VOLTAGE_NOW=3500000\n", .{ state, flow });
            try dir.writeFile(std.testing.io, .{ .sub_path = "sys/class/power_supply/bq27220-0/uevent", .data = text });
        }
    }.say;
    const expect = struct {
        fn expect(facts: *const Facts, wanted: [4]?[]const u8) !void {
            for ([_][]const u8{ "Charge", "State", "Lasts About", "Current" }, wanted) |label, value| {
                const found = valueOf(facts, label);
                if (value) |words| try std.testing.expectEqualStrings(words, found orelse return error.Missing) else try std.testing.expectEqual(null, found);
            }
        }
    }.expect;
    var root: [std.fs.max_path_bytes]u8 = undefined;
    var facts: Facts = .{ .io = io, .is_sample = false, .status = .{ .battery = 6, .charging = true, .plugged = true }, .root = root[0..try directory.dir.realPathFile(io, ".", &root)] };
    try say(directory.dir, "Charging", 300_000);
    facts.open(.battery);
    try expect(&facts, .{ "6%", "Charging", null, "300 mA" });
    // The page looks first, and then the system.
    try say(directory.dir, "Discharging", -200_000);
    facts.tick(read_every_ms);
    try expect(&facts, .{ "6%", "Charging", null, "..." });
    facts.follow(.{ .battery = 4 }, true);
    try expect(&facts, .{ "4%", "Discharging", "0 h 18 min", "-200 mA" });
    // The system says it first, with a gauge that has changed once more.
    facts.follow(.{ .battery = 3, .charging = true, .plugged = true }, true);
    try expect(&facts, .{ "3%", "Charging", null, "..." });
    facts.follow(.{ .battery = 3 }, true);
    try say(directory.dir, "Charging", 300_000);
    facts.tick(read_every_ms);
    try expect(&facts, .{ "3%", "Discharging", "...", "..." });
    // What a gauge on the charger says in its own words stays, and the charge alone doesn't decide it.
    for ([_][]const u8{ "Full", "Not charging" }) |state| {
        try say(directory.dir, state, 0);
        facts.follow(.{ .battery = 97 }, true);
        facts.follow(.{ .battery = 100, .plugged = true }, true);
        try expect(&facts, .{ "100%", state, null, "0 mA" });
    }
    // One look without an answer changes nothing. When the system has given up too, the old answer goes.
    try say(directory.dir, "Discharging", -200_000);
    facts.follow(.{ .battery = 3 }, true);
    const uevent = "sys/class/power_supply/bq27220-0/uevent";
    try directory.dir.deleteFile(io, uevent);
    facts.tick(read_every_ms);
    try expect(&facts, .{ "3%", "Discharging", "0 h 18 min", "-200 mA" });
    facts.follow(.{ .battery = 3, .battery_unknown = true }, true);
    try expect(&facts, .{ "Unknown", null, null, null });
    try say(directory.dir, "Discharging", -200_000);
    facts.follow(.{ .battery = 3 }, true);
    try expect(&facts, .{ "3%", "Discharging", "0 h 18 min", "-200 mA" });
    // The files with the charge go on without this one. The charger and new charges don't make the old answer younger.
    try std.testing.expectEqualStrings("3.50 V", valueOf(&facts, "Voltage").?);
    while (!std.mem.eql(u8, facts.facts[facts.list.selected].label, "Voltage")) _ = facts.handleKey(.{ .key = .{ .named = .down }, .down = true });
    try directory.dir.deleteFile(io, uevent);
    facts.tick(read_every_ms);
    facts.follow(.{ .battery = 2 }, true);
    try expect(&facts, .{ "2%", "Discharging", "0 h 18 min", "-200 mA" });
    facts.follow(.{ .battery = 2, .charging = true, .plugged = true }, true);
    try expect(&facts, .{ "2%", "Charging", null, "..." });
    facts.tick(read_every_ms);
    try expect(&facts, .{ "2%", "Charging", null, null });
    try std.testing.expectEqual(2, facts.count);
    facts.follow(.{ .battery = 97, .plugged = true }, true);
    try expect(&facts, .{ "97%", "Not charging", null, null });
    // The next answer brings the rows back, and the chosen one with them.
    try say(directory.dir, "Not charging", 0);
    facts.tick(read_every_ms);
    try expect(&facts, .{ "97%", "Not charging", null, "0 mA" });
    try std.testing.expectEqualStrings("Voltage", facts.facts[facts.list.selected].label);
    // After a long time behind another app one look without an answer is enough.
    try directory.dir.deleteFile(io, uevent);
    facts.tick(10 * read_every_ms);
    try std.testing.expectEqual(2, facts.count);
}

test "the device's facts come from Linux's files" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_][]const u8{ "etc", "proc/device-tree", "proc/sys/kernel", "sys/class/power_supply/bq27220-0", "sys/class/power_supply/another" }) |path| try directory.dir.createDirPath(io, path);
    const files = [_][2][]const u8{
        .{ "etc/hostname", "sample-device\n" },
        .{ "etc/os-release", "NAME=Debian\nPRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\n" },
        .{ "proc/device-tree/model", "Raspberry Pi Compute Module 0 Rev 1.0\x00" },
        .{ "proc/sys/kernel/osrelease", "6.18.39\n" },
        .{ "proc/meminfo", "MemTotal:         361392 kB\nMemFree: 1 kB\n" },
        .{ "proc/uptime", "7384.35 1.0\n" },
        .{ "sys/class/power_supply/bq27220-0/type", "Battery\n" },
        .{ "sys/class/power_supply/bq27220-0/present", "1\n" },
        .{ "sys/class/power_supply/bq27220-0/capacity", "63\n" },
        .{ "sys/class/power_supply/bq27220-0/status", "Discharging\n" },
        .{ "sys/class/power_supply/bq27220-0/uevent", "POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_PRESENT=1\nPOWER_SUPPLY_CAPACITY=63\nPOWER_SUPPLY_CHARGE_NOW=900000\nPOWER_SUPPLY_CURRENT_NOW=-100000\nPOWER_SUPPLY_VOLTAGE_NOW=3900000\n" },
        // The battery of a keyboard.
        .{ "sys/class/power_supply/another/type", "Battery\n" },
        .{ "sys/class/power_supply/another/scope", "Device\n" },
        .{ "sys/class/power_supply/another/uevent", "POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_CAPACITY=3\n" },
    };
    for (files) |file| try directory.dir.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    var root: [std.fs.max_path_bytes]u8 = undefined;
    var facts: Facts = .{ .io = io, .is_sample = false, .user = "ada", .root = root[0..try directory.dir.realPathFile(io, ".", &root)] };
    facts.open(.about);
    const expected = [_][2][]const u8{ .{ "Name", "sample-device" }, .{ "User", "ada" }, .{ "Computer", "Compute Module 0 Rev 1.0" }, .{ "System", "Debian 13 (trixie)" }, .{ "Linux", "6.18.39" }, .{ "Memory", "352 MB" }, .{ "On For", "2 h 3 min" } };
    for (expected) |pair| try std.testing.expectEqualStrings(pair[1], valueOf(&facts, pair[0]).?);
    try followGauge(&facts, directory.dir);
    facts.open(.battery);
    try std.testing.expectEqualStrings("63%", valueOf(&facts, "Charge").?);
    try std.testing.expectEqualStrings("9 h 0 min", valueOf(&facts, "Lasts About").?);
    // The page agrees with the top of the screen when the battery doesn't answer in full, and still shows what may help.
    for ([_][2][]const u8{ .{ "capacity", "101\n" }, .{ "status", "Unknown\n" }, .{ "present", "0\n" } }) |file| {
        var path: [64]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "sys/class/power_supply/bq27220-0/{s}", .{file[0]}), .data = file[1] });
        try followGauge(&facts, directory.dir);
        facts.open(.battery);
        try std.testing.expectEqualStrings("Unknown", valueOf(&facts, "Charge").?);
        try std.testing.expect(valueOf(&facts, "Lasts About") == null);
        try std.testing.expectEqualStrings("3.90 V", valueOf(&facts, "Voltage").?);
    }
    try directory.dir.writeFile(io, .{ .sub_path = "sys/class/power_supply/bq27220-0/uevent", .data = "POWER_SUPPLY_PRESENT=0\nPOWER_SUPPLY_STATUS=Discharging\n" });
    facts.open(.battery);
    try std.testing.expectEqualStrings("Not There", valueOf(&facts, "State").?);
}

test "a battery that nobody can name is unknown, and shows nothing of another one" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Case = struct { files: []const [2][]const u8, charge: []const u8, count: usize };
    const good = [_][2][]const u8{ .{ "bq27220-0/type", "Battery\n" }, .{ "bq27220-0/present", "1\n" }, .{ "bq27220-0/capacity", "63\n" }, .{ "bq27220-0/status", "Discharging\n" }, .{ "bq27220-0/uevent", "POWER_SUPPLY_STATUS=Discharging\nPOWER_SUPPLY_VOLTAGE_NOW=3900000\n" } };
    const other = [_][2][]const u8{ .{ "bq27441-1/type", "Battery\n" }, .{ "bq27441-1/present", "1\n" }, .{ "bq27441-1/capacity", "3\n" }, .{ "bq27441-1/status", "Discharging\n" }, .{ "bq27441-1/uevent", "POWER_SUPPLY_VOLTAGE_NOW=3100000\n" } };
    // Linux can't be read where a file is a folder, also as root.
    const unreadable = "a folder";
    const cases = [_]Case{
        .{ .files = &good, .charge = "63%", .count = 3 },
        .{ .files = good[0..3] ++ good[4..5], .charge = "Unknown", .count = 2 },
        .{ .files = &(good ++ other), .charge = "Unknown", .count = 1 },
        .{ .files = &(good ++ other ++ .{.{ "bq27441-1/scope", "Device\n" }}), .charge = "63%", .count = 3 },
        .{ .files = &(good ++ other ++ .{.{ "bq27441-1/scope", unreadable }}), .charge = "Unknown", .count = 1 },
        .{ .files = &other, .charge = "Unknown", .count = 1 },
        .{ .files = &.{.{ "mouse/uevent", "POWER_SUPPLY_CAPACITY=3\n" }}, .charge = "Unknown", .count = 1 },
        .{ .files = &.{}, .charge = "Unknown", .count = 1 },
    };
    for (cases) |case| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        for (case.files) |entry| {
            var buffer: [100]u8 = undefined;
            const path = try std.fmt.bufPrint(&buffer, "sys/class/power_supply/{s}", .{entry[0]});
            if (std.mem.eql(u8, entry[1], unreadable)) {
                try directory.dir.createDirPath(io, path);
                continue;
            }
            try directory.dir.createDirPath(io, std.fs.path.dirname(path).?);
            try directory.dir.writeFile(io, .{ .sub_path = path, .data = entry[1] });
        }
        var root: [std.fs.max_path_bytes]u8 = undefined;
        var facts: Facts = .{ .io = io, .is_sample = false, .user = "ada", .root = root[0..try directory.dir.realPathFile(io, ".", &root)] };
        try directory.dir.createDirPath(io, kit.battery.folder[1..]);
        try followGauge(&facts, directory.dir);
        facts.open(.battery);
        try std.testing.expectEqualStrings(case.charge, valueOf(&facts, "Charge").?);
        try std.testing.expectEqual(case.count, facts.count);
    }
}

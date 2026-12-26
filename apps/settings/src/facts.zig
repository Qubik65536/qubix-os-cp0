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
    /// The root of Linux's files. Tests have a folder of their own.
    root: []const u8 = "",
    user: []const u8 = "",
    home: []const u8 = "",
    facts: [max_facts]Fact = undefined,
    count: usize = 0,
    list: kit.ListState = .{ .rows = 6, .scroll = .as_needed },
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

    /// Takes what the driver of the battery says about it, in millionths and tenths. The charge is what the top of the screen shows, or
    /// null when nobody knows it: a number that the driver still has would contradict that.
    fn takeBattery(self: *Facts, text: []const u8, charge: ?u8) void {
        const status = word(text, "POWER_SUPPLY_STATUS") orelse "";
        const current = number(text, "POWER_SUPPLY_CURRENT_NOW");
        if (charge) |percent| self.put("Charge", "{d}%", .{percent}) else self.put("Charge", "Unknown", .{});
        const is_there = number(text, "POWER_SUPPLY_PRESENT") orelse 1 == 1;
        if (!is_there) self.put("State", "Not There", .{}) else if (status.len > 0) self.put("State", "{s}", .{status});
        if (charge != null) if (number(text, "POWER_SUPPLY_CHARGE_NOW")) |now| if (current) |flow| if (flow < -1000) {
            const minutes: u64 = @intCast(@divTrunc(now * 60, -flow));
            self.put("Lasts About", "{d} h {d} min", .{ minutes / 60, minutes % 60 });
        };
        if (number(text, "POWER_SUPPLY_VOLTAGE_NOW")) |voltage| decimal(self.add("Voltage"), @divTrunc(voltage, 1000), 2, "V");
        if (current) |flow| self.put("Current", "{d} mA", .{@divTrunc(flow, 1000)});
        if (number(text, "POWER_SUPPLY_TEMP")) |temperature| decimal(self.add("Temperature"), temperature * 100, 1, "C");
        const full = number(text, "POWER_SUPPLY_CHARGE_FULL");
        if (full) |size| self.put("Full Charge", "{d} mAh", .{@divTrunc(size, 1000)});
        if (number(text, "POWER_SUPPLY_CHARGE_FULL_DESIGN")) |design| if (design > 0) if (full) |size| self.put("Of a New Battery", "{d}%", .{@divTrunc(size * 100, design)});
        if (number(text, "POWER_SUPPLY_CYCLE_COUNT")) |cycles| self.put("Charge Cycles", "{d}", .{cycles});
    }

    fn readBattery(self: *Facts) void {
        // Without a gauge, or beside a second one that could be meant, the charge is as unknown as at the top of the screen.
        defer if (self.count == 0) self.put("Charge", "Unknown", .{});
        var path: [256]u8 = undefined;
        const folder = std.fmt.bufPrint(&path, "{s}" ++ kit.battery.folder, .{self.root}) catch return;
        var supplies = std.Io.Dir.cwd().openDir(self.io, folder, .{ .iterate = true }) catch return;
        defer supplies.close(self.io);
        var supply = supplies.openDir(self.io, kit.battery.find(self.io, supplies) orelse return, .{}) catch return;
        defer supply.close(self.io);
        var buffer: [2048]u8 = undefined;
        const reading = kit.battery.read(self.io, supplies);
        self.takeBattery(supply.readFile(self.io, "uevent", &buffer) catch "", if (reading) |found| found.percent else null);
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

    /// An invented battery at the charge and on the charger that the emulator simulates, so that the page never contradicts the top of the
    /// screen. How full it is decides the time left and, roughly, the voltage. Nothing simulates the rest.
    fn takeSample(self: *Facts, status: kit.widgets.DeviceStatus) void {
        self.count = 0;
        if (status.battery_unknown) return self.put("Charge", "Unknown", .{});
        const full = 1454;
        const percent: u32 = status.battery;
        const state: []const u8 = if (status.charging) "Charging" else if (!status.plugged) "Discharging" else if (percent == 100) "Full" else "Not charging";
        var buffer: [400]u8 = undefined;
        self.takeBattery(std.fmt.bufPrint(&buffer, "POWER_SUPPLY_STATUS={s}\nPOWER_SUPPLY_VOLTAGE_NOW={d}\nPOWER_SUPPLY_CURRENT_NOW={d}\nPOWER_SUPPLY_TEMP=271\n" ++
            "POWER_SUPPLY_CHARGE_NOW={d}\nPOWER_SUPPLY_CHARGE_FULL={d}\nPOWER_SUPPLY_CHARGE_FULL_DESIGN=1500000\nPOWER_SUPPLY_CYCLE_COUNT=12\n", .{
            state, 3_338_000 + 8000 * percent, @as(i32, if (status.charging) 300_000 else if (status.plugged) 0 else -212_000), full * 10 * percent, full * 1000,
        }) catch unreachable, status.battery);
    }

    /// The page with the battery of this moment. One that doesn't answer has a single row, so the selected one may be gone.
    fn sampleAt(self: *const Facts, status: kit.widgets.DeviceStatus) Facts {
        var sample = self.*;
        sample.takeSample(status);
        sample.list.selected = @min(sample.list.selected, sample.count - 1);
        return sample;
    }

    fn showSample(self: *Facts) void {
        switch (self.subject) {
            .battery => self.takeSample(.{ .battery = 78 }),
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

    fn read(self: *Facts) void {
        self.count = 0;
        self.left_ms = read_every_ms;
        if (self.is_sample) return self.showSample();
        switch (self.subject) {
            .battery => self.readBattery(),
            .storage => self.readStorage(),
            .about => self.readAbout(),
        }
    }

    pub fn open(self: *Facts, subject: Subject) void {
        self.subject = subject;
        self.list.reset();
        self.read();
    }

    pub fn tickInterval(self: *const Facts) ?u32 {
        return if (self.is_sample) null else self.left_ms;
    }

    pub fn tick(self: *Facts, elapsed_ms: u32) void {
        self.left_ms -|= elapsed_ms;
        if (self.left_ms == 0) self.read();
    }

    pub fn handleKey(self: *Facts, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        const outcome = self.list.handleKey(event, self.count) orelse return .none;
        return if (outcome == .cancel) .back else .none;
    }

    pub fn view(self: *const Facts, b: kit.Builder) kit.Screen {
        if (self.subject != .battery or !self.is_sample) return self.page(b);
        // The simulated battery can change at any time, and only a frame hears of it.
        return self.sampleAt(b.status()).page(b);
    }

    fn page(self: *const Facts, b: kit.Builder) kit.Screen {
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
            .hints = .of(if (self.count > items.len) &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Esc", .action = "Back" } } else &.{.{ .key = "Esc", .action = "Back" }}),
        };
    }
};

// Too large for the stack.
var test_canvas: kit.Canvas = .{};

fn valueOf(facts: *const Facts, label: []const u8) ?[]const u8 {
    for (facts.facts[0..facts.count]) |*fact| if (std.mem.eql(u8, fact.label, label)) return fact.value.get();
    return null;
}

test "the battery's readings in units that people know" {
    var facts: Facts = .{};
    facts.open(.battery);
    const expected = [_][2][]const u8{ .{ "Charge", "78%" }, .{ "Lasts About", "5 h 20 min" }, .{ "Voltage", "3.96 V" }, .{ "Current", "-212 mA" }, .{ "Temperature", "27.1 C" }, .{ "Full Charge", "1454 mAh" }, .{ "Of a New Battery", "96%" }, .{ "Charge Cycles", "12" } };
    for (expected) |pair| try std.testing.expectEqualStrings(pair[1], valueOf(&facts, pair[0]).?);
    // A charging battery lasts no time, and what the driver doesn't say gives no rows.
    facts.count = 0;
    facts.takeBattery("POWER_SUPPLY_CURRENT_NOW=300000\nPOWER_SUPPLY_CHARGE_NOW=100\nnonsense\n", 40);
    try std.testing.expectEqual(2, facts.count);
}

test "the sample battery is the one that the emulator simulates" {
    const theme = kit.BuiltInTheme.default.load();
    var facts: Facts = .{};
    facts.open(.battery);
    const Case = struct { status: kit.widgets.DeviceStatus, charge: []const u8, state: ?[]const u8, lasts: ?[]const u8 };
    for ([_]Case{
        .{ .status = .{ .battery = 78 }, .charge = "78%", .state = "Discharging", .lasts = "5 h 20 min" },
        .{ .status = .{ .battery = 3 }, .charge = "3%", .state = "Discharging", .lasts = "0 h 12 min" },
        .{ .status = .{ .battery = 25, .charging = true, .plugged = true }, .charge = "25%", .state = "Charging", .lasts = null },
        .{ .status = .{ .battery = 100, .plugged = true }, .charge = "100%", .state = "Full", .lasts = null },
        .{ .status = .{ .battery = 40, .plugged = true }, .charge = "40%", .state = "Not charging", .lasts = null },
        .{ .status = .{ .battery = 3, .battery_unknown = true }, .charge = "Unknown", .state = null, .lasts = null },
    }) |case| {
        facts.list.selected = 7;
        const sample = facts.sampleAt(case.status);
        try std.testing.expect(sample.list.selected < sample.count);
        try std.testing.expectEqualStrings(case.charge, valueOf(&sample, "Charge").?);
        for ([_][]const u8{ "State", "Lasts About" }, [_]?[]const u8{ case.state, case.lasts }) |label, wanted| {
            const found = valueOf(&sample, label);
            if (wanted) |words| try std.testing.expectEqualStrings(words, found.?) else try std.testing.expectEqual(null, found);
        }
        var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = case.status });
        const shown = facts.view(ui.builder());
        ui.submit(shown);
        ui.end();
        try std.testing.expectEqual(null, ui.problem);
    }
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
    facts.open(.battery);
    try std.testing.expectEqualStrings("63%", valueOf(&facts, "Charge").?);
    try std.testing.expectEqualStrings("9 h 0 min", valueOf(&facts, "Lasts About").?);
    // The page agrees with the top of the screen when the battery doesn't answer in full, and still shows what may help.
    for ([_][2][]const u8{ .{ "capacity", "101\n" }, .{ "status", "Unknown\n" }, .{ "present", "0\n" } }) |file| {
        var path: [64]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "sys/class/power_supply/bq27220-0/{s}", .{file[0]}), .data = file[1] });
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
        .{ .files = good[0..3] ++ good[4..5], .charge = "Unknown", .count = 3 },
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
        facts.open(.battery);
        try std.testing.expectEqualStrings(case.charge, valueOf(&facts, "Charge").?);
        try std.testing.expectEqual(case.count, facts.count);
    }
}

//! OS setup on a fresh image: time zone, device name, account, connection, date and time,
//! remote login, then review, apply and restart.
//!
//! Each section is a short list of rows: a text field, a choice that Z/C change, or an action
//! that Enter runs. In a field, letters type and Tab or the arrows move. Esc goes back. What
//! changes Linux goes through the `Linux` interface: scanning for Wi-Fi, connecting, applying
//! and restarting. This version has only the simulation, which scans a sample, connects to
//! nothing, writes a summary and restarts nothing: doing it for real waits for tests on the
//! device. Places come from the time zone database when the system has one.

const std = @import("std");
const kit = @import("kit");
const wifi = @import("wifi.zig");

pub const Section = enum {
    zone,
    device,
    account,
    network,
    clock,
    ssh,

    fn label(self: Section) []const u8 {
        return switch (self) {
            .zone => "Time Zone",
            .device => "Device Name",
            .account => "Local Account",
            .network => "Connection",
            .clock => "Date and Time",
            .ssh => "Remote Login",
        };
    }
};

const section_count = std.meta.fieldNames(Section).len;

/// A sample place, with its offset from UTC in standard time, in minutes.
pub const Sample = struct { name: []const u8, zone: []const u8, minutes: i16 };

/// The places when the system has no time zone database.
pub const samples = [_]Sample{
    .{ .name = "UTC", .zone = "Etc/UTC", .minutes = 0 },
    .{ .name = "London", .zone = "Europe/London", .minutes = 0 },
    .{ .name = "Lisbon", .zone = "Europe/Lisbon", .minutes = 0 },
    .{ .name = "Paris", .zone = "Europe/Paris", .minutes = 60 },
    .{ .name = "Berlin", .zone = "Europe/Berlin", .minutes = 60 },
    .{ .name = "Helsinki", .zone = "Europe/Helsinki", .minutes = 120 },
    .{ .name = "Cairo", .zone = "Africa/Cairo", .minutes = 120 },
    .{ .name = "Lagos", .zone = "Africa/Lagos", .minutes = 60 },
    .{ .name = "Nairobi", .zone = "Africa/Nairobi", .minutes = 180 },
    .{ .name = "Dubai", .zone = "Asia/Dubai", .minutes = 240 },
    .{ .name = "Kolkata", .zone = "Asia/Kolkata", .minutes = 330 },
    .{ .name = "Kathmandu", .zone = "Asia/Kathmandu", .minutes = 345 },
    .{ .name = "Shanghai", .zone = "Asia/Shanghai", .minutes = 480 },
    .{ .name = "Hong Kong", .zone = "Asia/Hong_Kong", .minutes = 480 },
    .{ .name = "Tokyo", .zone = "Asia/Tokyo", .minutes = 540 },
    .{ .name = "Adelaide", .zone = "Australia/Adelaide", .minutes = 570 },
    .{ .name = "Sydney", .zone = "Australia/Sydney", .minutes = 600 },
    .{ .name = "Auckland", .zone = "Pacific/Auckland", .minutes = 720 },
    .{ .name = "Honolulu", .zone = "Pacific/Honolulu", .minutes = -600 },
    .{ .name = "Los Angeles", .zone = "America/Los_Angeles", .minutes = -480 },
    .{ .name = "Denver", .zone = "America/Denver", .minutes = -420 },
    .{ .name = "Chicago", .zone = "America/Chicago", .minutes = -360 },
    .{ .name = "New York", .zone = "America/New_York", .minutes = -300 },
    .{ .name = "Sao Paulo", .zone = "America/Sao_Paulo", .minutes = -180 },
};

/// A host name: letters, digits and hyphens inside, 1 to 63 of them.
pub fn isHostname(name: []const u8) bool {
    if (name.len == 0 or name.len > 63 or name[0] == '-' or name[name.len - 1] == '-') return false;
    for (name) |character| if (!std.ascii.isAlphanumeric(character) and character != '-') return false;
    return true;
}

/// A Linux user name: a lowercase letter or _, then up to 31 lowercase letters, digits, _ or -.
pub fn isUsername(name: []const u8) bool {
    if (name.len == 0 or name.len > 32 or std.mem.eql(u8, name, "root")) return false;
    if (!std.ascii.isLower(name[0]) and name[0] != '_') return false;
    for (name[1..]) |character| {
        if (!std.ascii.isLower(character) and !std.ascii.isDigit(character) and character != '_' and character != '-') return false;
    }
    return true;
}

pub fn isIpv4(text: []const u8) bool {
    var parts = std.mem.splitScalar(u8, text, '.');
    var count: usize = 0;
    while (parts.next()) |part| : (count += 1) {
        if (part.len == 0 or part.len > 3) return false;
        _ = std.fmt.parseInt(u8, part, 10) catch return false;
    }
    return count == 4;
}

/// An address with its prefix, such as 192.0.2.10/24.
pub fn isIpv4WithPrefix(text: []const u8) bool {
    const slash = std.mem.indexOfScalar(u8, text, '/') orelse return false;
    const prefix = std.fmt.parseInt(u8, text[slash + 1 ..], 10) catch return false;
    return prefix <= 32 and isIpv4(text[0..slash]);
}

/// A date that the calendar has, as YYYY-MM-DD.
pub fn isDate(text: []const u8) bool {
    if (text.len != 10 or text[4] != '-' or text[7] != '-') return false;
    const year = std.fmt.parseInt(u16, text[0..4], 10) catch return false;
    const month = std.fmt.parseInt(u8, text[5..7], 10) catch return false;
    const day = std.fmt.parseInt(u8, text[8..10], 10) catch return false;
    if (month < 1 or month > 12 or day < 1) return false;
    const is_leap = year % 4 == 0 and (year % 100 != 0 or year % 400 == 0);
    const days = [_]u8{ 31, if (is_leap) 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    return day <= days[month - 1];
}

/// A time of the 24-hour clock, as HH:MM.
pub fn isTime(text: []const u8) bool {
    if (text.len != 5 or text[2] != ':') return false;
    const hour = std.fmt.parseInt(u8, text[0..2], 10) catch return false;
    const minute = std.fmt.parseInt(u8, text[3..5], 10) catch return false;
    return hour < 24 and minute < 60;
}

pub const Connection = enum { none, wifi, ethernet_automatic, ethernet_manual, offline };

/// What setup will apply. The password itself is never written anywhere by the simulation.
pub const Choices = struct {
    /// The zone of the database, such as Europe/Paris.
    zone: ?[]const u8 = null,
    device: []const u8 = "",
    user: []const u8 = "",
    connection: Connection = .none,
    wifi_name: []const u8 = "",
    wifi_open: bool = false,
    address: []const u8 = "",
    gateway: []const u8 = "",
    dns: []const u8 = "",
    /// Null for network time.
    date: ?[]const u8 = null,
    time: []const u8 = "",
    ssh: bool = false,

    /// The summary as `key value` lines.
    pub fn format(self: *const Choices, out: *std.Io.Writer) !void {
        try out.print("zone {s}\nhostname {s}\nuser {s}\npassword set\n", .{ self.zone orelse "", self.device, self.user });
        switch (self.connection) {
            .none => try out.writeAll("network none\n"),
            .offline => try out.writeAll("network offline\n"),
            .wifi => try out.print("network wifi {s} {s}\n", .{ if (self.wifi_open) "open" else "personal", self.wifi_name }),
            .ethernet_automatic => try out.writeAll("network ethernet dhcp\n"),
            .ethernet_manual => try out.print("network ethernet {s} gateway {s} dns {s}\n", .{ self.address, self.gateway, if (self.dns.len > 0) self.dns else "none" }),
        }
        if (self.date) |date| try out.print("clock manual {s} {s}\n", .{ date, self.time }) else try out.writeAll("clock network\n");
        try out.print("ssh {s}\n", .{if (self.ssh) "allow" else "off"});
    }
};

/// What setup asks of Linux: the networks nearby, a connection, the choices, and a restart.
/// Each can fail, and setup offers to try again.
pub const Linux = struct {
    context: *const anyopaque,
    scanFn: *const fn (context: *const anyopaque, scan: *wifi.Scan) anyerror!void,
    connectFn: *const fn (context: *const anyopaque, choices: *const Choices) anyerror!void,
    applyFn: *const fn (context: *const anyopaque, choices: *const Choices) anyerror!void,
    restartFn: *const fn (context: *const anyopaque) anyerror!void,

    pub fn scan(self: Linux, found: *wifi.Scan) anyerror!void {
        return self.scanFn(self.context, found);
    }

    pub fn connect(self: Linux, choices: *const Choices) anyerror!void {
        return self.connectFn(self.context, choices);
    }

    pub fn apply(self: Linux, choices: *const Choices) anyerror!void {
        return self.applyFn(self.context, choices);
    }

    pub fn restart(self: Linux) anyerror!void {
        return self.restartFn(self.context);
    }
};

/// The only Linux so far: it scans a sample, connects to nothing, writes the summary to a file
/// and restarts nothing.
pub const Simulation = struct {
    io: std.Io,
    path: []const u8,
    /// The saved scan to read, or null for the sample of wifi.zig.
    scan_path: ?[]const u8 = null,

    fn scanErased(context: *const anyopaque, found: *wifi.Scan) anyerror!void {
        const self: *const Simulation = @ptrCast(@alignCast(context));
        found.* = if (self.scan_path) |path| try wifi.readFile(self.io, path) else wifi.parse(wifi.sample);
    }

    fn connectErased(context: *const anyopaque, choices: *const Choices) anyerror!void {
        _ = .{ context, choices };
    }

    fn applyErased(context: *const anyopaque, choices: *const Choices) anyerror!void {
        const self: *const Simulation = @ptrCast(@alignCast(context));
        var buffer: [1024]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);
        try choices.format(&out);
        const cwd = std.Io.Dir.cwd();
        if (std.fs.path.dirname(self.path)) |folder| try cwd.createDirPath(self.io, folder);
        try cwd.writeFile(self.io, .{ .sub_path = self.path, .data = out.buffered() });
    }

    fn restartErased(context: *const anyopaque) anyerror!void {
        _ = context;
    }

    pub fn linux(self: *const Simulation) Linux {
        return .{ .context = self, .scanFn = scanErased, .connectFn = connectErased, .applyFn = applyErased, .restartFn = restartErased };
    }
};

const Field = enum { place, device, user, password, confirm, wifi_name, wifi_password, address, gateway, dns, date, time };

fn fieldLabel(field: Field) []const u8 {
    return switch (field) {
        .place => "Place",
        .device => "Device Name",
        .user => "Username",
        .password => "Password",
        .confirm => "Confirm",
        .wifi_name => "Network Name",
        .wifi_password => "Wi-Fi Password",
        .address => "Address / Prefix",
        .gateway => "Gateway",
        .dns => "DNS",
        .date => "Date",
        .time => "Time",
    };
}

fn isSecret(field: Field) bool {
    return field == .password or field == .confirm or field == .wifi_password;
}

/// The fields, empty. Those for passwords have no input method.
fn emptyFields() std.EnumArray(Field, kit.TextField) {
    var fields: std.EnumArray(Field, kit.TextField) = .initFill(.init(64));
    for (std.enums.values(Field)) |field| if (isSecret(field)) fields.set(field, .initSecret(64));
    return fields;
}

const Choice = enum { hidden_security, clock_mode, ssh };

const Action = union(enum) {
    place: usize,
    sample_name,
    proceed,
    wifi,
    ethernet,
    offline,
    /// A network of the scan, by its place in it.
    network: usize,
    hidden,
    scan,
    automatic,
    manual,
    retry,
    change,
    edit: Section,
    apply,
};

const Row = struct {
    label: []const u8,
    kind: union(enum) { field: Field, choice: Choice, action: Action },
    value: []const u8 = "",
};

const max_rows = 8;
/// Rows that show at once, with the line above them and the one below.
const visible_rows = 4;
/// Places that show for a search: the list scrolls no further.
const shown_places = 5;

const Screen = enum { section, wifi, no_networks, wifi_join, ethernet, manual_ipv4, connection_failed, review, confirm, done, failed };

/// What a key asks of the walkthrough.
pub const Outcome = enum { none, finished };

/// The question before the choices apply. Apply starts selected, so Enter on the review's Apply
/// row and Enter again apply.
const apply_question: kit.Confirmation = .init(.{
    .message = "Apply these choices? The device restarts after setup.",
    .confirm_label = "Apply",
    .cancel_label = "Review",
    .default_choice = .confirm,
    .order = .confirm_first,
});

pub const Setup = struct {
    section: Section = .zone,
    screen: Screen = .section,
    row: usize = 0,
    done: std.EnumSet(Section) = .empty,
    /// Opened from review: Continue returns there.
    from_review: bool = false,
    problem: ?[]const u8 = null,
    fields: std.EnumArray(Field, kit.TextField) = emptyFields(),
    /// The place picked, in the list of places.
    zone: ?usize = null,
    connection: Connection = .none,
    /// The networks nearby, from the last scan.
    scan: wifi.Scan = .{},
    /// The network to join: one of the scan, or a hidden one whose name is typed.
    joining: ?usize = null,
    hidden_open: bool = false,
    /// Ctrl+P shows the passwords instead of stars.
    shows_secrets: bool = false,
    /// The connection that failed, which Retry tries again.
    pending: Connection = .none,
    manual_clock: bool = false,
    ssh: bool = false,
    /// The confirmation before apply. Apply is selected first, as before the kit had one.
    question: kit.Confirmation = apply_question,
    /// The places of the time zone database, or null for the samples.
    database: ?*const kit.zones.Database = null,
    linux: ?Linux = null,
    failure: ?anyerror = null,

    fn text(self: *const Setup, field: Field) []const u8 {
        return self.fields.getPtrConst(field).text();
    }

    fn placeCount(self: *const Setup) usize {
        return if (self.database) |database| database.count else samples.len;
    }

    fn place(self: *const Setup, index: usize) kit.zones.Place {
        if (self.database) |database| return database.places[index];
        return .{ .name = samples[index].name, .zone = samples[index].zone };
    }

    /// The offset of a place now: from its zone file, or the standard offset of a sample.
    fn offsetOf(self: *const Setup, index: usize) ?i16 {
        if (self.database) |database| return database.offsetMinutes(database.places[index].zone);
        return samples[index].minutes;
    }

    fn printPlaceOffset(self: *const Setup, index: usize, buffer: *[16]u8) []const u8 {
        return if (self.offsetOf(index)) |minutes| kit.zones.printOffset(minutes, buffer) else "";
    }

    fn joinsHidden(self: *const Setup) bool {
        return self.joining == null;
    }

    fn needsPassword(self: *const Setup) bool {
        if (self.joinsHidden()) return !self.hidden_open;
        return self.scan.networks[self.joining.?].security == .personal;
    }

    /// The rows of the screen, with values that last for the frame: kept by the Ui when there is
    /// one.
    fn rows(self: *const Setup, buffer: *[max_rows]Row, ui: ?*kit.Ui) []const Row {
        var count: usize = 0;
        const add = struct {
            fn add(list: *[max_rows]Row, length: *usize, row: Row) void {
                if (length.* == max_rows) return;
                list[length.*] = row;
                length.* += 1;
            }
        }.add;
        const proceed: Row = .{ .label = "Continue", .kind = .{ .action = .proceed }, .value = "Enter" };
        const offline: Row = .{ .label = "Continue Offline", .kind = .{ .action = .offline }, .value = "Manual Time" };
        switch (self.screen) {
            .section => switch (self.section) {
                .zone => {
                    add(buffer, &count, .{ .label = "Place", .kind = .{ .field = .place } });
                    var shown: usize = 0;
                    for (0..self.placeCount()) |index| {
                        const each = self.place(index);
                        if (!each.matches(self.text(.place)) or shown == shown_places) continue;
                        shown += 1;
                        var offset: [16]u8 = undefined;
                        const value = if (ui) |frame| frame.keepBytes(self.printPlaceOffset(index, &offset)) else "";
                        add(buffer, &count, .{ .label = each.name, .kind = .{ .action = .{ .place = index } }, .value = value });
                    }
                    add(buffer, &count, .{ .label = "Continue", .kind = .{ .action = .proceed }, .value = if (self.zone) |index| self.place(index).name else "Required" });
                },
                .device => {
                    add(buffer, &count, .{ .label = "Device Name", .kind = .{ .field = .device } });
                    add(buffer, &count, .{ .label = "Use Sample", .kind = .{ .action = .sample_name }, .value = sample_name });
                    add(buffer, &count, proceed);
                },
                .account => {
                    add(buffer, &count, .{ .label = "Username", .kind = .{ .field = .user } });
                    add(buffer, &count, .{ .label = "Password", .kind = .{ .field = .password } });
                    add(buffer, &count, .{ .label = "Confirm", .kind = .{ .field = .confirm } });
                    add(buffer, &count, proceed);
                },
                .network => {
                    add(buffer, &count, .{ .label = "Wi-Fi", .kind = .{ .action = .wifi }, .value = "Scan" });
                    add(buffer, &count, .{ .label = "Ethernet", .kind = .{ .action = .ethernet }, .value = "Cable" });
                    add(buffer, &count, offline);
                },
                .clock => {
                    add(buffer, &count, .{ .label = "Clock", .kind = .{ .choice = .clock_mode }, .value = if (self.manual_clock) "Manual" else "Network Time" });
                    if (self.manual_clock) {
                        add(buffer, &count, .{ .label = "Date", .kind = .{ .field = .date } });
                        add(buffer, &count, .{ .label = "Time", .kind = .{ .field = .time } });
                    }
                    add(buffer, &count, proceed);
                },
                .ssh => {
                    add(buffer, &count, .{ .label = "SSH Server", .kind = .{ .choice = .ssh }, .value = if (self.ssh) "Allow Inbound" else "Off" });
                    add(buffer, &count, proceed);
                },
            },
            .wifi => {
                for (self.scan.all(), 0..) |*network, index| add(buffer, &count, .{ .label = network.name(), .kind = .{ .action = .{ .network = index } }, .value = network.security.label() });
                add(buffer, &count, .{ .label = "Hidden Network", .kind = .{ .action = .hidden }, .value = "Manual" });
                add(buffer, &count, .{ .label = "Scan Again", .kind = .{ .action = .scan } });
            },
            .no_networks => {
                add(buffer, &count, .{ .label = "Scan Again", .kind = .{ .action = .scan } });
                add(buffer, &count, .{ .label = "Hidden Network", .kind = .{ .action = .hidden }, .value = "Manual" });
                add(buffer, &count, offline);
            },
            .wifi_join => {
                if (self.joinsHidden()) {
                    add(buffer, &count, .{ .label = "Network Name", .kind = .{ .field = .wifi_name } });
                    add(buffer, &count, .{ .label = "Security", .kind = .{ .choice = .hidden_security }, .value = if (self.hidden_open) "Open" else "Personal" });
                }
                if (self.needsPassword()) add(buffer, &count, .{ .label = "Wi-Fi Password", .kind = .{ .field = .wifi_password } });
                add(buffer, &count, .{ .label = "Connect", .kind = .{ .action = .proceed }, .value = if (self.needsPassword()) "Personal" else "Open" });
            },
            .ethernet => {
                add(buffer, &count, .{ .label = "Automatic", .kind = .{ .action = .automatic }, .value = "DHCP" });
                add(buffer, &count, .{ .label = "Manual IPv4", .kind = .{ .action = .manual } });
            },
            .manual_ipv4 => {
                add(buffer, &count, .{ .label = "Address / Prefix", .kind = .{ .field = .address } });
                add(buffer, &count, .{ .label = "Gateway", .kind = .{ .field = .gateway } });
                add(buffer, &count, .{ .label = "DNS", .kind = .{ .field = .dns } });
                add(buffer, &count, proceed);
            },
            .connection_failed => {
                add(buffer, &count, .{ .label = "Retry", .kind = .{ .action = .retry }, .value = "Enter" });
                add(buffer, &count, .{ .label = "Change Connection", .kind = .{ .action = .change } });
                add(buffer, &count, offline);
            },
            .review, .confirm => {
                for (std.enums.values(Section)) |section| {
                    var value_buffer: [40]u8 = undefined;
                    const value = if (!self.done.contains(section)) "Required" else if (ui) |frame| frame.keepBytes(self.summary(section, &value_buffer)) else "";
                    add(buffer, &count, .{ .label = section.label(), .kind = .{ .action = .{ .edit = section } }, .value = value });
                }
                add(buffer, &count, .{ .label = if (self.done.count() == section_count) "Apply Settings" else "Finish Required Steps", .kind = .{ .action = .apply }, .value = "Enter" });
            },
            .done, .failed => {},
        }
        return buffer[0..count];
    }

    /// A section's value as review shows it.
    fn summary(self: *const Setup, section: Section, buffer: *[40]u8) []const u8 {
        return switch (section) {
            .zone => zone: {
                const index = self.zone orelse break :zone "";
                var offset: [16]u8 = undefined;
                break :zone std.fmt.bufPrint(buffer, "{s} {s}", .{ self.place(index).name, self.printPlaceOffset(index, &offset) }) catch "";
            },
            .device => self.text(.device),
            .account => self.text(.user),
            .network => switch (self.connection) {
                .none => "Choose",
                .wifi => self.text(.wifi_name),
                .ethernet_automatic => "Ethernet / DHCP",
                .ethernet_manual => "Ethernet / Manual",
                .offline => "Offline",
            },
            .clock => if (self.manual_clock) std.fmt.bufPrint(buffer, "{s} {s}", .{ self.text(.date), self.text(.time) }) catch "" else "Network Time",
            .ssh => if (self.ssh) "Allow" else "Off",
        };
    }

    /// The choices, with this connection.
    fn choicesWith(self: *const Setup, connection: Connection) Choices {
        return .{
            .zone = if (self.zone) |index| self.place(index).zone else null,
            .device = self.text(.device),
            .user = self.text(.user),
            .connection = connection,
            .wifi_name = self.text(.wifi_name),
            .wifi_open = !self.needsPassword(),
            .address = self.text(.address),
            .gateway = self.text(.gateway),
            .dns = self.text(.dns),
            .date = if (self.manual_clock) self.text(.date) else null,
            .time = self.text(.time),
            .ssh = self.ssh,
        };
    }

    pub fn choices(self: *const Setup) Choices {
        return self.choicesWith(self.connection);
    }

    fn open(self: *Setup, screen: Screen, row: usize) void {
        self.leaveField();
        self.screen = screen;
        self.row = row;
        self.problem = null;
    }

    fn openSection(self: *Setup, section: Section) void {
        self.section = section;
        // Offline, the clock can only be set by hand.
        if (section == .clock and self.connection == .offline) self.manual_clock = true;
        self.open(.section, 0);
    }

    /// The section is done: on to the next one, or back to review.
    fn finishSection(self: *Setup) void {
        self.done.insert(self.section);
        if (self.from_review or self.section == .ssh) {
            self.from_review = false;
            return self.open(.review, 0);
        }
        self.openSection(@fromBackingInt(@intCast(@backingInt(self.section) + 1)));
    }

    /// Connects, and goes on when it worked. A failed connection offers retry, another
    /// connection, or offline.
    fn connect(self: *Setup, connection: Connection) void {
        self.section = .network;
        if (connection != .offline) if (self.linux) |linux| linux.connect(&self.choicesWith(connection)) catch |err| {
            self.failure = err;
            self.pending = connection;
            return self.open(.connection_failed, 0);
        };
        // Another kind of connection changes what the clock can do.
        if (connection != self.connection) {
            self.done.remove(.clock);
            self.manual_clock = connection == .offline;
        }
        self.connection = connection;
        self.finishSection();
    }

    /// Scans for networks, and lists them, or says that there are none.
    fn scanNetworks(self: *Setup) void {
        self.scan = .{};
        self.failure = null;
        if (self.linux) |linux| {
            linux.scan(&self.scan) catch |err| {
                self.scan = .{};
                self.failure = err;
            };
        } else self.scan = wifi.parse(wifi.sample);
        self.open(if (self.scan.count == 0) .no_networks else .wifi, 0);
    }

    fn join(self: *Setup, network: ?usize) void {
        self.joining = network;
        self.fields.getPtr(.wifi_password).setText("");
        if (network) |index| self.fields.getPtr(.wifi_name).setText(self.scan.networks[index].name());
        self.open(.wifi_join, 0);
    }

    /// Checks the section and goes on, or says what to fix.
    fn submit(self: *Setup) void {
        switch (self.screen) {
            .wifi_join => {
                if (self.text(.wifi_name).len == 0 or self.text(.wifi_name).len > wifi.max_name) return self.fail("The network name needs 1 to 32 bytes.");
                if (self.needsPassword() and (self.text(.wifi_password).len < 8 or self.text(.wifi_password).len > 63)) return self.fail("The password needs 8 to 63 characters.");
                return self.connect(.wifi);
            },
            .manual_ipv4 => {
                if (!isIpv4WithPrefix(self.text(.address))) return self.failAt("Type an address like 192.0.2.10/24.", 0);
                if (!isIpv4(self.text(.gateway))) return self.failAt("Type a gateway like 192.0.2.1.", 1);
                if (self.text(.dns).len > 0 and !isIpv4(self.text(.dns))) return self.failAt("Type DNS like 192.0.2.53, or nothing.", 2);
                return self.connect(.ethernet_manual);
            },
            else => {},
        }
        switch (self.section) {
            .zone => if (self.zone == null) return self.fail("Pick a place from the list."),
            .device => if (!isHostname(self.text(.device))) return self.failAt("Use letters, digits and inner hyphens.", 0),
            .account => {
                if (!isUsername(self.text(.user))) return self.failAt("Use a lowercase name, but not root.", 0);
                if (self.text(.password).len == 0) return self.failAt("Choose a password.", 1);
                if (!std.mem.eql(u8, self.text(.password), self.text(.confirm))) {
                    // Only the confirmation is typed again.
                    self.fields.getPtr(.confirm).setText("");
                    return self.failAt("The password differs. Type it again.", 2);
                }
            },
            .clock => if (self.manual_clock and (!isDate(self.text(.date)) or !isTime(self.text(.time)))) return self.failAt("Check the date and the time.", 1),
            .network, .ssh => {},
        }
        self.finishSection();
    }

    fn fail(self: *Setup, message: []const u8) void {
        self.problem = message;
    }

    fn failAt(self: *Setup, message: []const u8, row: usize) void {
        self.leaveField();
        self.row = row;
        self.problem = message;
    }

    fn leaveField(self: *Setup) void {
        var buffer: [max_rows]Row = undefined;
        const shown = self.rows(&buffer, null);
        if (self.row < shown.len and shown[self.row].kind == .field) self.fields.getPtr(shown[self.row].kind.field).leave();
    }

    fn run(self: *Setup, action: Action) Outcome {
        switch (action) {
            .place => |index| {
                self.zone = index;
                self.done.remove(.zone);
                var buffer: [max_rows]Row = undefined;
                self.row = self.rows(&buffer, null).len - 1;
            },
            .sample_name => {
                self.fields.getPtr(.device).setText(sample_name);
                self.row = 2;
            },
            .proceed => self.submit(),
            .wifi => self.scanNetworks(),
            .ethernet => self.open(.ethernet, 0),
            .offline => self.connect(.offline),
            .network => |index| if (self.scan.networks[index].security == .enterprise) self.fail("It is unsupported. Choose another.") else self.join(index),
            .hidden => {
                self.fields.getPtr(.wifi_name).setText("");
                self.join(null);
            },
            .scan => {
                self.scanNetworks();
                if (self.screen == .wifi) self.problem = "The list is updated.";
            },
            .automatic => self.connect(.ethernet_automatic),
            .manual => self.open(.manual_ipv4, 0),
            .retry => self.connect(self.pending),
            .change => self.openSection(.network),
            .edit => |section| {
                self.from_review = true;
                self.openSection(section);
            },
            .apply => {
                const missing = for (std.enums.values(Section)) |section| {
                    if (!self.done.contains(section)) break section;
                } else null;
                if (missing) |section| {
                    self.from_review = true;
                    self.openSection(section);
                } else {
                    self.question = apply_question;
                    self.screen = .confirm;
                }
            },
        }
        return .none;
    }

    fn change(self: *Setup, choice: Choice) void {
        switch (choice) {
            .hidden_security => self.hidden_open = !self.hidden_open,
            .clock_mode => if (self.connection != .offline) {
                self.manual_clock = !self.manual_clock;
                self.done.remove(.clock);
            },
            .ssh => self.ssh = !self.ssh,
        }
    }

    fn back(self: *Setup) void {
        switch (self.screen) {
            .wifi, .no_networks, .ethernet, .connection_failed => return self.open(.section, 0),
            .wifi_join => return self.open(if (self.scan.count == 0) .no_networks else .wifi, self.joining orelse self.scan.count),
            .manual_ipv4 => return self.open(.ethernet, 1),
            .confirm, .failed => return self.open(.review, section_count),
            .review => return self.openSection(.ssh),
            .done => return,
            .section => {},
        }
        if (self.from_review) {
            self.from_review = false;
            return self.open(.review, @backingInt(self.section));
        }
        if (self.section != .zone) self.openSection(@fromBackingInt(@intCast(@backingInt(self.section) - 1)));
    }

    fn applyChoices(self: *Setup) void {
        const linux = self.linux orelse {
            self.failure = error.NoApplier;
            self.screen = .failed;
            return;
        };
        if (linux.apply(&self.choices())) |_| {
            self.problem = null;
            self.screen = .done;
        } else |err| {
            self.failure = err;
            self.screen = .failed;
        }
    }

    /// The choices are applied: restart. A failed restart is tried again on its own.
    fn restart(self: *Setup) Outcome {
        if (self.linux) |linux| linux.restart() catch |err| {
            self.failure = err;
            self.problem = "The restart failed. Enter retries.";
            return .none;
        };
        return .finished;
    }

    pub fn handleKey(self: *Setup, event: kit.KeyEvent) Outcome {
        switch (self.screen) {
            .confirm => {
                switch (self.question.handleKey(event)) {
                    .pending => {},
                    .confirmed => self.applyChoices(),
                    .cancelled => self.back(),
                }
                return .none;
            },
            .failed => {
                if (!event.down) return .none;
                if (event.is(.enter)) self.applyChoices();
                if (event.is(.esc)) self.back();
                return .none;
            },
            .done => return if (event.down and event.is(.enter)) self.restart() else .none,
            else => {},
        }
        var buffer: [max_rows]Row = undefined;
        const shown = self.rows(&buffer, null);
        self.row = @min(self.row, shown.len - 1);
        const selected = shown[self.row];
        if (selected.kind == .field) {
            const field = selected.kind.field;
            if (isSecret(field) and kit.isShowKey(event)) {
                self.shows_secrets = !self.shows_secrets;
                return .none;
            }
            switch (self.fields.getPtr(field).handleKey(event)) {
                .changed => {
                    self.problem = null;
                    // A changed value needs Continue again.
                    if (self.screen == .section) self.done.remove(self.section);
                    if (field == .place and self.zone != null) self.zone = null;
                    return .none;
                },
                .used => return .none,
                .ignored => {},
            }
        }
        if (!event.down) return .none;
        if (event.is(.esc)) {
            self.back();
            return .none;
        }
        const step: isize = if (event.is(.tab) or event.is(.down) or (selected.kind != .field and event.key == .character and event.key.character == 'x'))
            1
        else if (event.is(.up) or (selected.kind != .field and event.key == .character and event.key.character == 'f'))
            -1
        else
            0;
        if (step != 0) {
            self.leaveField();
            self.row = @intCast(@mod(@as(isize, @intCast(self.row)) + step, @as(isize, @intCast(shown.len))));
            return .none;
        }
        if (event.is(.enter)) return switch (selected.kind) {
            .action => |action| self.run(action),
            .field, .choice => moved: {
                self.leaveField();
                self.row = @min(self.row + 1, shown.len - 1);
                break :moved .none;
            },
        };
        if (selected.kind == .choice) if (kit.nav(event)) |direction| if (direction == .left or direction == .right) self.change(selected.kind.choice);
        return .none;
    }

    fn title(self: *const Setup) []const u8 {
        return switch (self.screen) {
            .section => switch (self.section) {
                .zone => "Time Zone",
                .device => "Device Name",
                .account => "Local Account",
                .network => "Connection",
                .clock => "Date and Time",
                .ssh => "Remote Login",
            },
            .wifi => "Wi-Fi / Scan",
            .no_networks => "No Networks Found",
            .wifi_join => "Wi-Fi / Join",
            .ethernet => "Ethernet",
            .manual_ipv4 => "Manual IPv4",
            .connection_failed => "Connection Failed",
            .review, .confirm => "Review",
            .done, .failed => "Setup / Finish",
        };
    }

    /// The line under the rows: a problem, or what the screen is about.
    fn info(self: *const Setup, ui: *kit.Ui) []const u8 {
        if (self.problem) |problem| return problem;
        return switch (self.screen) {
            .section => switch (self.section) {
                .zone => if (self.zone) |index| self.place(index).zone else "Type a city or region. Tab goes to it.",
                .device => "Use letters, digits and hyphens.",
                .account => "You sign in with this account.",
                .network => "Choose Wi-Fi, a cable or offline.",
                .clock => if (self.manual_clock) "YYYY-MM-DD   HH:MM" else "The network sets the clock.",
                .ssh => "SSH gives access to this device.",
            },
            .wifi => "The strongest network comes first.",
            .no_networks => if (self.failure) |err| ui.print("The scan failed: {t}.", .{err}) else "No network answered the scan.",
            .wifi_join => if (self.joinsHidden()) "Esc returns to the list." else self.text(.wifi_name),
            .manual_ipv4 => "Esc returns to the list.",
            .ethernet => "The cable is connected.",
            .connection_failed => ui.print("It can't connect: {t}.", .{self.failure orelse error.Unknown}),
            .review, .confirm => if (self.done.count() == section_count) "The settings are ready to apply." else ui.print("{d} Required Steps Left", .{section_count - self.done.count()}),
            .done, .failed => "",
        };
    }

    fn rowElement(self: *const Setup, ui: *kit.Ui, row: Row, selected: bool) *kit.ui.Element {
        if (row.kind == .field) {
            const field = row.kind.field;
            const typed = self.text(field);
            const is_hidden = isSecret(field) and !self.shows_secrets;
            if (selected and !is_hidden) return ui.input(self.fields.getPtrConst(field), "");
            const stars = "****************";
            const value = if (typed.len == 0) "Empty" else if (is_hidden) stars[0..@min(typed.len, stars.len)] else typed;
            return ui.listRow(.{ .label = row.label, .value = value }, selected).height(if (selected) kit.ui.field_height else kit.ui.compact_height);
        }
        return ui.listRow(.{ .label = row.label, .value = row.value }, selected).height(kit.ui.compact_height);
    }

    fn viewFinish(self: *const Setup, ui: *kit.Ui) void {
        ui.title("Setup / Finish");
        if (self.screen == .done) {
            ui.hint("Ent", if (self.problem != null) "Retry" else "Restart");
            ui.add(.{
                ui.text("Setup Complete").color(.highlight).paddingX(.small),
                ui.text("Restart to use Qubix.").color(.name).paddingX(.small),
                if (self.problem != null)
                    ui.textf("The restart failed: {t}.", .{self.failure orelse error.Unknown}).wrap().color(.highlight).paddingX(.small)
                else
                    ui.text("This is simulated: Linux is unchanged.").paddingX(.small),
            });
            return;
        }
        ui.hints(&.{ .{ .key = "Ent", .action = "Retry" }, .{ .key = "Esc", .action = "Review" } });
        ui.add(.{
            ui.text("Setup Interrupted").color(.highlight).paddingX(.small),
            ui.text("The changes couldn't be applied.").color(.name).paddingX(.small),
            ui.textf("Retry, or review the choices: {t}.", .{self.failure orelse error.Unknown}).wrap().paddingX(.small),
        });
    }

    pub fn view(self: *const Setup, ui: *kit.Ui) void {
        if (self.screen == .done or self.screen == .failed) return self.viewFinish(ui);
        var buffer: [max_rows]Row = undefined;
        const shown = self.rows(&buffer, ui);
        const row = @min(self.row, shown.len - 1);
        const selected = shown[row];
        const editing = selected.kind == .field;
        var title_buffer: [32]u8 = undefined;
        ui.title(if (editing) ui.keepBytes(self.fields.getPtrConst(selected.kind.field).title(self.title(), &title_buffer)) else self.title());
        if (self.screen != .confirm) ui.hints(switch (selected.kind) {
            // Enter goes on as Tab does.
            .field => |field| if (isSecret(field)) &.{ .{ .key = "Tab", .action = "Next" }, kit.showHint(self.shows_secrets), .{ .key = "Esc", .action = "Back" } } else &.{ .{ .key = "Tab", .action = "Next Field" }, .{ .key = "Ent", .action = "Next" }, .{ .key = "Esc", .action = "Back" } },
            .choice => &.{ .{ .key = "Z/C", .action = "Change" }, .{ .key = "Ent", .action = "Next" }, .{ .key = "Esc", .action = "Back" } },
            .action => &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } },
        });
        const heading = if (editing)
            selected.label
        else if (self.screen == .review or self.screen == .confirm)
            "Enter edits a row."
        else
            ui.print("OS Setup {d}/{d}", .{ @backingInt(self.section) + 1, section_count });
        const list = ui.column().gap(.px(kit.ui.screen_gap));
        const first = @min((row + 1) -| visible_rows, shown.len -| visible_rows);
        for (shown[first..@min(first + visible_rows, shown.len)], first..) |each, index| _ = list.child(self.rowElement(ui, each, index == row));
        ui.add(.{
            ui.row().paddingX(.small).children(.{
                ui.text(heading).color(.highlight).grow(),
                ui.textf("{d} / {d}", .{ row + 1, shown.len }),
            }),
            list,
            ui.spacer(),
            ui.text(self.info(ui)).ellipsis().color(if (self.problem != null) .highlight else .text).paddingX(.small),
        });
        if (self.screen == .confirm) ui.confirmation(&self.question);
    }
};

/// The name that Use sample gives: fictional, as every example name.
const sample_name = "qubix-demo";

fn type_(setup: *Setup, keys: []const u8) void {
    for (keys) |character| _ = setup.handleKey(switch (character) {
        '\n' => .{ .key = .{ .named = .enter }, .down = true },
        '\t' => .{ .key = .{ .named = .tab }, .down = true },
        '^' => .{ .key = .{ .named = .up }, .down = true },
        '>' => .{ .key = .{ .named = .right }, .down = true },
        '~' => .{ .key = .{ .named = .esc }, .down = true },
        else => .{ .key = .{ .character = character }, .down = true },
    });
}

test "names, addresses, dates and times are checked" {
    try std.testing.expect(isHostname("qubix-demo") and !isHostname("-demo") and !isHostname("a b") and !isHostname(""));
    try std.testing.expect(isUsername("sample_user") and !isUsername("root") and !isUsername("Sample") and !isUsername("1user"));
    try std.testing.expect(isIpv4WithPrefix("192.0.2.10/24") and !isIpv4WithPrefix("192.0.2.10") and !isIpv4WithPrefix("192.0.2.300/24"));
    try std.testing.expect(isIpv4("198.51.100.1") and !isIpv4("198.51.100"));
    try std.testing.expect(isDate("2028-02-29") and !isDate("2026-02-29") and !isDate("2026-13-01") and !isDate("2026-1-01"));
    try std.testing.expect(isTime("23:59") and !isTime("24:00") and !isTime("9:00"));
}

test "places match the start of a word or of their zone" {
    const setup: Setup = .{};
    try std.testing.expect(setup.place(19).matches("ang")); // Los Angeles
    try std.testing.expect(setup.place(3).matches("par") and setup.place(3).matches("europe"));
    try std.testing.expect(!setup.place(3).matches("aris"));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("UTC+5:45", kit.zones.printOffset(345, &buffer));
    try std.testing.expectEqualStrings("UTC-8", kit.zones.printOffset(-480, &buffer));
}

test "a whole setup, with a mismatched password and a review edit" {
    var setup: Setup = .{};
    // Continue needs a pick.
    type_(&setup, "par\t\t");
    try std.testing.expectEqual(2, setup.row); // Continue, after Paris
    type_(&setup, "\n");
    try std.testing.expect(setup.problem != null);
    type_(&setup, "^\n\n");
    try std.testing.expectEqual(Section.device, setup.section);
    type_(&setup, "-bad\t\t\n");
    try std.testing.expect(setup.problem != null and setup.row == 0);
    type_(&setup, "\t\n\n");
    try std.testing.expectEqual(Section.account, setup.section);
    type_(&setup, "sampleuser\tsecret1\tsecret2\t\n");
    try std.testing.expectEqual(2, setup.row);
    try std.testing.expectEqualStrings("", setup.text(.confirm));
    type_(&setup, "secret1\t\n");
    try std.testing.expectEqual(Section.network, setup.section);
    type_(&setup, "xx\n");
    try std.testing.expectEqual(Section.clock, setup.section);
    try std.testing.expect(setup.manual_clock);
    type_(&setup, "\t2026-02-30\t12:00\t\n");
    try std.testing.expect(setup.problem != null);
    for (0..2) |_| _ = setup.handleKey(.{ .key = .{ .named = .backspace }, .down = true });
    type_(&setup, "28\t\t\n");
    try std.testing.expectEqual(Section.ssh, setup.section);
    type_(&setup, ">\t\n");
    try std.testing.expectEqual(.review, setup.screen);
    try std.testing.expect(setup.ssh);
    // Edit the device name from review, and come back.
    type_(&setup, "x\n");
    try std.testing.expectEqual(Section.device, setup.section);
    type_(&setup, "\t\n\n");
    try std.testing.expectEqual(.review, setup.screen);
    try std.testing.expectEqualStrings(sample_name, setup.text(.device));
}

test "wi-fi and manual ethernet check their fields" {
    var setup: Setup = .{ .section = .network };
    type_(&setup, "\n\n");
    try std.testing.expectEqual(.wifi_join, setup.screen);
    type_(&setup, "short\t\n");
    try std.testing.expect(setup.problem != null);
    type_(&setup, "^ent\t\n");
    try std.testing.expectEqual(Connection.wifi, setup.connection);
    try std.testing.expectEqual(Section.clock, setup.section);
    setup = .{ .section = .network };
    type_(&setup, "x\nx\n192.0.2.10/24\t192.0.2.1\t\t\n");
    try std.testing.expectEqual(Connection.ethernet_manual, setup.connection);
}

fn failing(context: *const anyopaque, choices: *const Choices) anyerror!void {
    _ = context;
    _ = choices;
    return error.ReadOnlyFileSystem;
}

test "apply asks first, can fail and be retried, and the simulation writes a summary" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &path_buffer);
    var file_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&file_buffer, "{s}/os-setup.conf", .{path_buffer[0..length]});

    var setup: Setup = .{ .screen = .review, .zone = 3, .connection = .offline, .manual_clock = true };
    setup.done = .full;
    setup.fields.getPtr(.device).setText(sample_name);
    setup.fields.getPtr(.user).setText("sampleuser");
    setup.fields.getPtr(.password).setText("never written");
    setup.fields.getPtr(.date).setText("2026-12-19");
    setup.fields.getPtr(.time).setText("12:00");
    setup.linux = .{ .context = &setup, .scanFn = undefined, .connectFn = undefined, .applyFn = failing, .restartFn = undefined };
    setup.row = section_count;
    type_(&setup, "\n");
    try std.testing.expectEqual(.confirm, setup.screen);
    type_(&setup, "\n");
    try std.testing.expectEqual(.failed, setup.screen);
    const simulation: Simulation = .{ .io = io, .path = path };
    setup.linux = simulation.linux();
    type_(&setup, "\n");
    try std.testing.expectEqual(.done, setup.screen);
    try std.testing.expectEqual(.finished, setup.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
    var read_buffer: [1024]u8 = undefined;
    const written = try std.Io.Dir.cwd().readFile(io, path, &read_buffer);
    try std.testing.expectEqualStrings(
        \\zone Europe/Paris
        \\hostname qubix-demo
        \\user sampleuser
        \\password set
        \\network offline
        \\clock manual 2026-12-19 12:00
        \\ssh off
        \\
    , written);
}

test "an Enter held on Apply opens the question once, and only a fresh Enter applies" {
    var setup: Setup = .{ .screen = .review, .zone = 3, .connection = .offline, .manual_clock = true };
    setup.done = .full;
    setup.linux = .{ .context = &setup, .scanFn = undefined, .connectFn = undefined, .applyFn = failing, .restartFn = undefined };
    setup.row = section_count;
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    _ = setup.handleKey(enter);
    var held = enter;
    held.repeat = true;
    _ = setup.handleKey(held);
    try std.testing.expectEqual(.confirm, setup.screen);
    _ = setup.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    _ = setup.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expectEqual(.review, setup.screen);
    _ = setup.handleKey(enter);
    _ = setup.handleKey(enter);
    try std.testing.expectEqual(.failed, setup.screen);
}

/// A Linux for the tests: its scan, and how often connecting and restarting fail first.
const Fake = struct {
    scan_text: ?[]const u8 = wifi.sample,
    connect_failures: usize = 0,
    restart_failures: usize = 0,
    connects: usize = 0,
    restarts: usize = 0,

    fn scanErased(context: *const anyopaque, found: *wifi.Scan) anyerror!void {
        const self: *const Fake = @ptrCast(@alignCast(context));
        found.* = wifi.parse(self.scan_text orelse return error.FileNotFound);
    }

    fn connectErased(context: *const anyopaque, choices: *const Choices) anyerror!void {
        const self: *Fake = @ptrCast(@alignCast(@constCast(context)));
        _ = choices;
        self.connects += 1;
        if (self.connects <= self.connect_failures) return error.NetworkUnreachable;
    }

    fn restartErased(context: *const anyopaque) anyerror!void {
        const self: *Fake = @ptrCast(@alignCast(@constCast(context)));
        self.restarts += 1;
        if (self.restarts <= self.restart_failures) return error.Busy;
    }

    fn linux(self: *Fake) Linux {
        return .{ .context = self, .scanFn = scanErased, .connectFn = connectErased, .applyFn = Simulation.connectErased, .restartFn = restartErased };
    }
};

test "a field for a password has no input method" {
    var setup: Setup = .{};
    for (std.enums.values(Field)) |field| {
        const typed = setup.fields.getPtr(field);
        _ = typed.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
        _ = typed.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
        for ("ni1") |character| _ = typed.handleKey(.{ .key = .{ .character = character }, .down = true });
        const language: kit.InputLanguage = if (isSecret(field)) .english else .chinese;
        try std.testing.expectEqual(language, typed.language());
        if (isSecret(field)) try std.testing.expectEqualStrings("ni1", typed.text());
    }
}

test "Ctrl+P shows the passwords of the account, and hides them again" {
    var setup: Setup = .{ .section = .account, .screen = .section, .row = 1 };
    for ("abc") |character| _ = setup.handleKey(.{ .key = .{ .character = character }, .down = true });
    const show_key: kit.KeyEvent = .{ .key = .{ .character = 'p' }, .down = true, .ctrl = true };
    _ = setup.handleKey(show_key);
    try std.testing.expect(setup.shows_secrets);
    _ = setup.handleKey(show_key);
    try std.testing.expect(!setup.shows_secrets);
    try std.testing.expectEqualStrings("abc", setup.text(.password));
}

test "the scan lists its networks; an empty or failed one offers another way" {
    var fake: Fake = .{};
    var setup: Setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "\n");
    try std.testing.expectEqual(.wifi, setup.screen);
    // Three networks, then Hidden network and Scan again.
    var buffer: [max_rows]Row = undefined;
    try std.testing.expectEqual(5, setup.rows(&buffer, null).len);
    type_(&setup, "xx\n");
    try std.testing.expectEqualStrings("It is unsupported. Choose another.", setup.problem.?);
    // The open network needs no password.
    type_(&setup, "f\n\n");
    try std.testing.expectEqual(Connection.wifi, setup.connection);
    try std.testing.expectEqualStrings("Open network", setup.choices().wifi_name);
    try std.testing.expect(setup.choices().wifi_open);

    fake.scan_text = "";
    setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "\n");
    try std.testing.expectEqual(.no_networks, setup.screen);
    // Hidden network, typed, from the empty scan.
    type_(&setup, "x\nhidden-lab\t\tsecret123\t\n");
    try std.testing.expectEqual(Connection.wifi, setup.connection);
    try std.testing.expectEqualStrings("hidden-lab", setup.choices().wifi_name);
    try std.testing.expect(!setup.choices().wifi_open);

    fake.scan_text = null;
    setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "\n");
    try std.testing.expectEqual(.no_networks, setup.screen);
    try std.testing.expectEqual(error.FileNotFound, setup.failure.?);
    type_(&setup, "xx\n");
    try std.testing.expectEqual(Connection.offline, setup.connection);
}

test "a failed connection offers retry, another connection, or offline" {
    var fake: Fake = .{ .connect_failures = 2 };
    var setup: Setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "x\n\n");
    try std.testing.expectEqual(.connection_failed, setup.screen);
    try std.testing.expectEqual(Section.network, setup.section);
    // Retry fails again, then works.
    type_(&setup, "\n");
    try std.testing.expectEqual(.connection_failed, setup.screen);
    type_(&setup, "\n");
    try std.testing.expectEqual(Connection.ethernet_automatic, setup.connection);
    try std.testing.expectEqual(Section.clock, setup.section);

    fake = .{ .connect_failures = 1 };
    setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "x\n\nx\n");
    try std.testing.expectEqual(.section, setup.screen);
    try std.testing.expectEqual(Section.network, setup.section);
    try std.testing.expectEqual(Connection.none, setup.connection);
    fake = .{ .connect_failures = 1 };
    setup = .{ .section = .network, .linux = fake.linux() };
    type_(&setup, "x\n\nxx\n");
    try std.testing.expectEqual(Connection.offline, setup.connection);
    try std.testing.expect(setup.manual_clock);
}

test "a failed restart retries only the restart" {
    var fake: Fake = .{ .restart_failures = 1 };
    var setup: Setup = .{ .screen = .done, .linux = fake.linux() };
    try std.testing.expectEqual(.none, setup.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
    try std.testing.expect(setup.problem != null);
    try std.testing.expectEqual(.done, setup.screen);
    try std.testing.expectEqual(.finished, setup.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
    try std.testing.expectEqual(2, fake.restarts);
    try std.testing.expectEqual(0, fake.connects);
}

test "places come from the time zone database, with their offset now" {
    var database: kit.zones.Database = undefined;
    var path: [256]u8 = undefined;
    if (!database.load(std.testing.io, "", &path)) return error.SkipZigTest;
    database.now = 1_797_768_420; // Dec 20, 2026
    var setup: Setup = .{ .database = &database };
    type_(&setup, "kathm\t\n");
    try std.testing.expectEqualStrings("Asia/Kathmandu", setup.choices().zone.?);
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Kathmandu UTC+5:45", setup.summary(.zone, &buffer));
    // utc finds UTC, first.
    setup = .{ .database = &database };
    type_(&setup, "utc\t\n");
    try std.testing.expectEqualStrings("Etc/UTC", setup.choices().zone.?);
}

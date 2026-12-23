//! The Bluetooth devices: this device's name, whether others can see it, and the devices that it knows or
//! finds. Enter pairs and connects one, and Tab has the rest. BlueZ does the work, over D-Bus.
//!
//! BlueZ asks this page, its agent, before a device pairs. A device that the user chose here may come
//! back by itself later: it is marked as trusted. One that asked from outside, while others could see
//! this device, needs the user's yes, and isn't.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

const dbus = kit.dbus;

const call_ms = 5000;
/// Pairing waits for a person, and connecting for a slow device.
const pair_ms = 65_000;
const connect_ms = 30_000;
/// How long others can see this device. BlueZ stops by itself after it too.
const visible_ms = 180_000;
const retry_ms = 5000;
const message_ms = 5000;
const max_devices = 48;
/// The name, the visibility and Forget All, before the devices.
const own_rows = 3;

const agent_path = "/qubix/settings/agent";
const adapter_interface = "org.bluez.Adapter1";
const agent_interface = "org.bluez.Agent1";
const device_interface = "org.bluez.Device1";
const manager_interface = "org.bluez.AgentManager1";
const properties = "org.freedesktop.DBus.Properties";
const objects = "org.freedesktop.DBus.ObjectManager";
const rejected = "org.bluez.Error.Rejected";

const max_path = 128;
const Path = kit.Text(max_path);

pub const Device = struct {
    path: Path = .{},
    name: kit.Text(48) = .{},
    /// It told its own name, rather than BlueZ taking its address for one.
    is_named: bool = false,
    is_paired: bool = false,
    is_connected: bool = false,
    is_trusted: bool = false,

    fn comesBefore(_: void, a: Device, b: Device) bool {
        const rank = struct {
            fn rank(device: Device) u8 {
                if (device.is_connected) return 0;
                return if (device.is_paired) 1 else 2;
            }
        }.rank;
        if (rank(a) != rank(b)) return rank(a) < rank(b);
        const order = std.ascii.orderIgnoreCase(a.name.get(), b.name.get());
        return if (order == .eq) std.mem.lessThan(u8, a.path.get(), b.path.get()) else order == .lt;
    }
};

/// What BlueZ asks while a device pairs.
const Question = struct {
    kind: enum {
        /// Both screens must show the same code.
        same_code,
        /// The other device shows nothing.
        allow,
        /// The code is typed on the other device, such as a keyboard.
        shown_code,
        /// The code of the other device is typed here.
        typed_code,
    },
    /// A PIN is text, and a passkey a number.
    is_number: bool = false,
    code: kit.Text(16) = .{},
    name: kit.Text(48) = .{},
    caller: dbus.Caller = undefined,
    /// A shown code needs no answer.
    is_open: bool = true,
};

const State = enum { asking, no_service, no_access, no_adapter, off, ready };

const Entry = enum {
    connect,
    disconnect,
    forget,

    fn label(self: Entry) []const u8 {
        return switch (self) {
            .connect => "Connect",
            .disconnect => "Disconnect",
            .forget => "Forget",
        };
    }
};

/// Why something with a device failed, in words.
fn failure(name: []const u8, words: []const u8) []const u8 {
    const known = [_][2][]const u8{
        .{ "AuthenticationFailed", "The code didn't fit." },
        .{ "AuthenticationCanceled", "Pairing was stopped." },
        .{ "AuthenticationRejected", "The other device said no." },
        .{ "AuthenticationTimeout", "The other device didn't answer." },
        .{ "ConnectionAttemptFailed", "It doesn't answer. Is it on?" },
        .{ "NoReply", "It doesn't answer. Is it on?" },
        .{ "page-timeout", "It doesn't answer. Is it on?" },
        .{ "profile-unavailable", "It has nothing that works here." },
        .{ "ProfileUnavailable", "It has nothing that works here." },
        .{ "InProgress", "Something else is on its way." },
        .{ "NotReady", "Bluetooth is off." },
    };
    for (known) |pair| for ([_][]const u8{ name, words }) |text| if (std.mem.indexOf(u8, text, pair[0]) != null) return pair[1];
    return "It didn't work.";
}

/// The large font has digits alone.
fn isDigits(text: []const u8) bool {
    for (text) |character| if (!std.ascii.isDigit(character)) return false;
    return true;
}

/// Whether a line of Keyboard's list, such as "computer linux 02:00:00:00:00:01 Laptop", is about the
/// device of a path such as /org/bluez/hci0/dev_02_00_00_00_00_01.
fn isLineOf(line: []const u8, path: []const u8) bool {
    const start = std.mem.lastIndexOf(u8, path, "dev_") orelse return false;
    var address: [17]u8 = undefined;
    if (path.len - start - 4 != address.len) return false;
    for (&address, path[start + 4 ..]) |*out, letter| out.* = if (letter == '_') ':' else letter;
    var words = std.mem.tokenizeScalar(u8, line, ' ');
    if (!std.mem.eql(u8, words.next() orelse return false, "computer")) return false;
    _ = words.next() orelse return false;
    return std.ascii.eqlIgnoreCase(words.next() orelse return false, &address);
}

/// Takes a device off the list of the app Keyboard, which reads it when it opens or comes to the front.
/// Its line would still offer to connect, though the pairing is gone.
fn takeOffKeyboard(io: std.Io, file_path: []const u8, device: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    // More than the app ever writes.
    var old_buffer: [2048]u8 = undefined;
    const old = cwd.readFile(io, file_path, &old_buffer) catch |err| return if (err == error.FileNotFound) {} else err;
    if (old.len == old_buffer.len) return error.FileTooBig;
    var new_buffer: [2048]u8 = undefined;
    var new: std.Io.Writer = .fixed(&new_buffer);
    var lines = std.mem.splitScalar(u8, old, '\n');
    while (lines.next()) |line| {
        if (isLineOf(line, device)) continue;
        try new.writeAll(line);
        if (lines.peek() != null) try new.writeByte('\n');
    }
    if (new.buffered().len == old.len) return;
    var temporary_buffer: [1100]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{file_path});
    errdefer cwd.deleteFile(io, temporary) catch {};
    try cwd.writeFile(io, .{ .sub_path = temporary, .data = new.buffered() });
    try cwd.rename(temporary, cwd, file_path, io);
}

// Large, and an app has one connection.
var the_bus: dbus.Bus = .{};

pub const Bluetooth = struct {
    io: std.Io = undefined,
    /// Invented devices, in the emulator and in pictures.
    is_sample: bool = false,
    environment: ?*const std.process.Environ.Map = null,
    bus: *dbus.Bus = &the_bus,
    state: State = .asking,
    /// BlueZ's own name on the bus: only what comes from it counts.
    owner: Path = .{},
    adapter: Path = .{},
    is_powered: bool = false,
    name: kit.Text(48) = .{},
    is_discoverable: bool = false,
    /// It could be seen before the user asked for it here, so it stays so.
    was_discoverable: bool = false,
    visible_left_ms: ?u32 = null,
    is_looking: bool = false,
    devices: [max_devices]Device = undefined,
    device_count: usize = 0,
    list: kit.ListState = .{ .rows = 6, .scroll = .as_needed },
    /// The device that is selected, as the order changes while others come. Empty on the own rows.
    selected: Path = .{},
    mode: enum { list, menu, name, question } = .list,
    menu: kit.TabsState = .{ .vertical = true, .wrap = false },
    field: kit.TextField = .init(32),
    forgetting: ?kit.Confirmation = null,
    /// The question is about every saved device.
    forgets_all: bool = false,
    text: kit.Text(96) = .{},
    asked: ?Question = null,
    /// The answer to a question with yes and no.
    answer: ?kit.Confirmation = null,
    answer_text: kit.Text(96) = .{},
    /// The device that is being paired, connected or left.
    target: Path = .{},
    doing: enum { nothing, pairing, connecting, disconnecting } = .nothing,
    message: kit.Text(96) = .{},
    message_left_ms: u32 = 0,
    asked_owner: u32 = 0,
    asked_objects: u32 = 0,
    asked_change: u32 = 0,
    retry_left_ms: u32 = 0,
    sample_ms: u32 = 0,

    // What follows talks to BlueZ. The page is after it.

    fn call(self: *Bluetooth, path: []const u8, interface: []const u8, member: []const u8, signature: []const u8, body: ?*const dbus.Writer, limit_ms: u32) u32 {
        if (self.owner.length == 0 or path.len == 0) return 0;
        return self.bus.call(.{ .destination = self.owner.get(), .path = path, .interface = interface, .member = member, .signature = signature }, body, limit_ms);
    }

    fn callWithPath(self: *Bluetooth, path: []const u8, interface: []const u8, member: []const u8, object: []const u8) void {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(object);
        _ = self.call(path, interface, member, "o", &body, call_ms);
    }

    fn set(self: *Bluetooth, path: []const u8, interface: []const u8, property: []const u8, value: union(enum) { on: bool, number: u32, text: []const u8 }) void {
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(interface);
        body.string(property);
        switch (value) {
            .on => |on| body.variantBoolean(on),
            .number => |number| body.variantNumber(number),
            .text => |text| body.variantString(text),
        }
        _ = self.call(path, properties, "Set", "ssv", &body, call_ms);
    }

    fn say(self: *Bluetooth, comptime format: []const u8, arguments: anytype) void {
        self.message.print(format, arguments);
        self.message_left_ms = message_ms;
    }

    fn fail(self: *Bluetooth, state: State) void {
        self.owner = .{};
        self.adapter = .{};
        self.device_count = 0;
        self.is_powered = false;
        self.is_looking = false;
        self.visible_left_ms = null;
        self.doing = .nothing;
        self.endQuestion();
        self.state = state;
        self.retry_left_ms = retry_ms;
    }

    fn connect(self: *Bluetooth) void {
        self.bus.open(self.io, self.environment orelse return self.fail(.no_service));
        if (self.bus.state == .closed) return self.fail(.no_service);
        self.bus.match("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.bluez'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ properties ++ "',member='PropertiesChanged'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ objects ++ "'");
        var buffer: [64]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string("org.bluez");
        self.asked_owner = self.bus.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "GetNameOwner", .signature = "s" }, &body, call_ms);
    }

    fn takeOwner(self: *Bluetooth, name: []const u8) void {
        self.fail(.asking);
        self.owner = .init(name);
        var buffer: [128]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(agent_path);
        body.string("KeyboardDisplay");
        _ = self.call("/org/bluez", manager_interface, "RegisterAgent", "os", &body, call_ms);
        self.callWithPath("/org/bluez", manager_interface, "RequestDefaultAgent", agent_path);
        self.asked_objects = self.call("/", objects, "GetManagedObjects", "", null, call_ms);
    }

    fn find(self: *Bluetooth, path: []const u8) ?*Device {
        for (self.devices[0..self.device_count]) |*device| if (std.mem.eql(u8, device.path.get(), path)) return device;
        return null;
    }

    fn findOrAdd(self: *Bluetooth, path: []const u8) ?*Device {
        if (self.find(path)) |device| return device;
        if (path.len > max_path) return null;
        const place = if (self.device_count < max_devices) new: {
            self.device_count += 1;
            break :new &self.devices[self.device_count - 1];
        } else for (self.devices[0..self.device_count]) |*device| {
            // One that nobody can see makes room.
            if (!isShown(device)) break device;
        } else return null;
        place.* = .{ .path = .init(path) };
        return place;
    }

    fn remove(self: *Bluetooth, path: []const u8) void {
        const device = self.find(path) orelse return;
        self.device_count -= 1;
        device.* = self.devices[self.device_count];
    }

    fn deviceChanged(device: *Device, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Alias")) device.name.setForeign(value.string() orelse return);
        if (std.mem.eql(u8, name, "Name")) device.is_named = true;
        if (std.mem.eql(u8, name, "Paired")) device.is_paired = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "Trusted")) device.is_trusted = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "Connected")) device.is_connected = value.boolean() orelse return;
    }

    fn adapterChanged(self: *Bluetooth, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Powered")) self.is_powered = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "Alias")) self.name.setForeign(value.string() orelse return);
        if (std.mem.eql(u8, name, "Discoverable")) {
            self.is_discoverable = value.boolean() orelse return;
            // BlueZ's own time limit.
            if (!self.is_discoverable) self.visible_left_ms = null;
        }
    }

    fn apply(self: *Bluetooth, path: []const u8, interface: []const u8, entries: *dbus.Reader) dbus.Error!void {
        const is_adapter = std.mem.eql(u8, interface, adapter_interface);
        // The first adapter is the one of this device. Others are plugged in.
        if (is_adapter and self.adapter.length == 0) self.adapter = .init(path);
        while (try dbus.nextEntry(entries)) |entry| {
            if (is_adapter) {
                if (std.mem.eql(u8, self.adapter.get(), path)) self.adapterChanged(entry.name, entry.value);
            } else if (std.mem.eql(u8, interface, device_interface)) {
                if (self.findOrAdd(path)) |device| deviceChanged(device, entry.name, entry.value);
            }
        }
    }

    fn applyObject(self: *Bluetooth, path: []const u8, reader: *dbus.Reader) dbus.Error!void {
        var interfaces = try reader.array(8);
        while (interfaces.more()) {
            try interfaces.alignTo(8);
            const interface = try interfaces.string();
            var entries = try interfaces.array(8);
            try self.apply(path, interface, &entries);
        }
    }

    fn signal(self: *Bluetooth, message: *const dbus.Message) dbus.Error!void {
        if (message.is("org.freedesktop.DBus", "NameOwnerChanged")) {
            var body = try message.body("sss");
            if (!std.mem.eql(u8, try body.string(), "org.bluez")) return;
            _ = try body.string();
            const owner = try body.string();
            return if (owner.len > 0) self.takeOwner(owner) else self.fail(.no_service);
        }
        if (!std.mem.eql(u8, self.owner.get(), message.sender)) return;
        if (message.is(properties, "PropertiesChanged")) {
            var body = try message.body("sa{sv}as");
            const interface = try body.string();
            var entries = try body.array(8);
            return self.apply(message.path, interface, &entries);
        }
        if (message.is(objects, "InterfacesAdded")) {
            var body = try message.body("oa{sa{sv}}");
            const path = try body.string();
            return self.applyObject(path, &body);
        }
        if (message.is(objects, "InterfacesRemoved")) {
            var body = try message.body("oas");
            const path = try body.string();
            var interfaces = try body.array(4);
            while (interfaces.more()) if (std.mem.eql(u8, try interfaces.string(), device_interface)) self.remove(path);
        }
    }

    /// Shows a question of BlueZ's. One at a time.
    fn ask(self: *Bluetooth, question: Question, path: []const u8) void {
        if (self.asked != null) return self.bus.fail(&question.caller, rejected, "busy");
        const is_ours = self.doing == .pairing and std.mem.eql(u8, self.target.get(), path);
        // From outside only while others may see this device.
        if (!is_ours and self.visible_left_ms == null) return self.bus.fail(&question.caller, rejected, "not now");
        // The user has just chosen it here, and there is no code to compare.
        if (is_ours and question.kind == .allow) return self.bus.reply(&question.caller, "", null);
        self.asked = question;
        const asked = &self.asked.?;
        if (self.find(path)) |device| asked.name = device.name;
        if (asked.name.length == 0) asked.name.set("A Device Without a Name");
        self.forgetting = null;
        self.mode = .question;
        switch (question.kind) {
            .same_code, .allow => {
                if (question.kind == .same_code) {
                    self.answer_text.print("Does {s} show {s} too?", .{ asked.name.get(), asked.code.get() });
                } else self.answer_text.print("Let {s} pair with this device?", .{asked.name.get()});
                self.answer = .init(.{ .message = self.answer_text.get(), .confirm_label = "Yes", .cancel_label = "No", .default_choice = .cancel });
            },
            .shown_code => {
                asked.is_open = false;
                self.bus.reply(&question.caller, "", null);
            },
            .typed_code => self.field = .init(if (question.is_number) 6 else 16),
        }
    }

    fn endQuestion(self: *Bluetooth) void {
        self.asked = null;
        self.answer = null;
        if (self.mode == .question) self.mode = .list;
    }

    /// The user's answer. A typed code goes along.
    fn reply(self: *Bluetooth, is_yes: bool) void {
        const asked = if (self.asked) |*question| question else return;
        defer self.endQuestion();
        if (!asked.is_open) {
            // A shown code can only be given up, by ending the pairing.
            _ = self.call(self.target.get(), device_interface, "CancelPairing", "", null, call_ms);
            return;
        }
        if (!is_yes) return self.bus.fail(&asked.caller, rejected, "refused");
        if (asked.kind != .typed_code) return self.bus.reply(&asked.caller, "", null);
        var buffer: [64]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        if (asked.is_number) body.int(u32, std.fmt.parseInt(u32, self.field.text(), 10) catch 0) else body.string(self.field.text());
        self.bus.reply(&asked.caller, if (asked.is_number) "u" else "s", &body);
    }

    /// BlueZ calls the agent.
    fn called(self: *Bluetooth, message: *const dbus.Message) dbus.Error!void {
        const caller = message.caller();
        if (!std.mem.eql(u8, self.owner.get(), message.sender) or !std.mem.eql(u8, message.path, agent_path) or !std.mem.eql(u8, message.interface, agent_interface))
            return self.bus.fail(&caller, "org.freedesktop.DBus.Error.UnknownMethod", "no such method");
        const member = message.member;
        if (std.mem.eql(u8, member, "Release") or std.mem.eql(u8, member, "Cancel")) {
            self.endQuestion();
            return self.bus.reply(&caller, "", null);
        }
        var question: Question = .{ .kind = .allow, .caller = caller };
        if (std.mem.eql(u8, member, "RequestConfirmation")) {
            var body = try message.body("ou");
            const path = try body.string();
            const code = try body.int(u32);
            question.kind = .same_code;
            question.code.print("{d:0>3} {d:0>3}", .{ code / 1000 % 1000, code % 1000 });
            return self.ask(question, path);
        }
        if (std.mem.eql(u8, member, "RequestAuthorization")) {
            var body = try message.body("o");
            return self.ask(question, try body.string());
        }
        if (std.mem.eql(u8, member, "DisplayPasskey")) {
            var body = try message.body("ouq");
            const path = try body.string();
            const code = try body.int(u32);
            // It comes again with each key that is typed over there.
            if (self.asked != null) return self.bus.reply(&caller, "", null);
            question.kind = .shown_code;
            question.code.print("{d:0>6}", .{code % 1_000_000});
            return self.ask(question, path);
        }
        if (std.mem.eql(u8, member, "DisplayPinCode")) {
            var body = try message.body("os");
            const path = try body.string();
            question.kind = .shown_code;
            question.code.setForeign(try body.string());
            return self.ask(question, path);
        }
        if (std.mem.eql(u8, member, "RequestPinCode") or std.mem.eql(u8, member, "RequestPasskey")) {
            var body = try message.body("o");
            question.kind = .typed_code;
            question.is_number = std.mem.eql(u8, member, "RequestPasskey");
            return self.ask(question, try body.string());
        }
        if (std.mem.eql(u8, member, "AuthorizeService")) {
            var body = try message.body("os");
            const path = try body.string();
            // Only for those chosen here. Music asks for its own.
            const is_ours = std.mem.eql(u8, self.target.get(), path) and self.doing != .nothing;
            if (is_ours or if (self.find(path)) |device| device.is_trusted else false) return self.bus.reply(&caller, "", null);
        }
        self.bus.fail(&caller, rejected, "refused");
    }

    fn answered(self: *Bluetooth, message: *const dbus.Message) dbus.Error!void {
        const is_failure = message.type == .failure;
        if (message.answers(self.asked_owner)) {
            if (is_failure) return self.fail(.no_service);
            var body = try message.body("s");
            return self.takeOwner(try body.string());
        }
        if (message.answers(self.asked_objects)) {
            self.asked_objects = 0;
            if (is_failure) return self.fail(if (message.isFailure("org.freedesktop.DBus.Error.AccessDenied")) .no_access else .no_service);
            var body = try message.body("a{oa{sa{sv}}}");
            var entries = try body.array(8);
            while (entries.more()) {
                try entries.alignTo(8);
                const path = try entries.string();
                try self.applyObject(path, &entries);
            }
            self.was_discoverable = self.is_discoverable;
            return;
        }
        if (!message.answers(self.asked_change)) return;
        self.asked_change = 0;
        const done = self.doing;
        self.doing = .nothing;
        self.endQuestion();
        const device = self.find(self.target.get()) orelse return;
        const name = device.name.get();
        if (is_failure and !(done == .pairing and std.mem.endsWith(u8, message.problem, "AlreadyExists"))) {
            var body = message.body("s") catch null;
            const words = if (body) |*reader| reader.string() catch "" else "";
            std.log.info("bluetooth: {t}: {s}, {s}", .{ done, message.problem, words });
            return self.say("{s}", .{failure(message.problem, words)});
        }
        switch (done) {
            .pairing => {
                self.set(self.target.get(), device_interface, "Trusted", .{ .on = true });
                self.begin(.connecting, "Connect", connect_ms);
            },
            .connecting => self.say("{s} is connected.", .{name}),
            .disconnecting => self.say("{s} is disconnected.", .{name}),
            .nothing => {},
        }
    }

    fn begin(self: *Bluetooth, doing: @FieldType(Bluetooth, "doing"), member: []const u8, limit_ms: u32) void {
        self.asked_change = self.call(self.target.get(), device_interface, member, "", null, limit_ms);
        if (self.asked_change != 0) self.doing = doing else self.say("Bluetooth doesn't answer.", .{});
    }

    /// Looks for devices while the page is open and Bluetooth is on.
    fn update(self: *Bluetooth) void {
        if (self.owner.length == 0 or self.asked_objects != 0) return;
        self.state = if (self.adapter.length == 0) .no_adapter else if (!self.is_powered) .off else .ready;
        if (self.state != .ready) {
            self.is_looking = false;
            self.visible_left_ms = null;
        } else if (!self.is_looking) {
            self.is_looking = true;
            _ = self.call(self.adapter.get(), adapter_interface, "StartDiscovery", "", null, call_ms);
        }
        self.arrange();
    }

    fn isShown(device: *const Device) bool {
        return device.is_paired or device.is_connected or device.is_named and device.name.length > 0;
    }

    /// Puts the devices in order, those that aren't shown last, and keeps the selection on its device.
    fn arrange(self: *Bluetooth) void {
        std.mem.sort(Device, self.devices[0..self.device_count], {}, struct {
            fn before(_: void, a: Device, b: Device) bool {
                if (isShown(&a) != isShown(&b)) return isShown(&a);
                return Device.comesBefore({}, a, b);
            }
        }.before);
        if (self.selected.length > 0) {
            for (self.devices[0..self.shownCount()], own_rows..) |*device, row| {
                if (std.mem.eql(u8, device.path.get(), self.selected.get())) self.list.selected = row;
            }
        }
        self.list.clamp(self.rowCount());
        self.keepSelected();
    }

    fn shownCount(self: *const Bluetooth) usize {
        for (self.devices[0..self.device_count], 0..) |*device, index| if (!isShown(device)) return index;
        return self.device_count;
    }

    fn rowCount(self: *const Bluetooth) usize {
        return own_rows + self.shownCount();
    }

    fn savedCount(self: *const Bluetooth) usize {
        var count: usize = 0;
        for (self.devices[0..self.device_count]) |*device| count += @intFromBool(device.is_paired);
        return count;
    }

    fn chosen(self: *const Bluetooth) ?*const Device {
        if (self.list.selected < own_rows or self.list.selected >= self.rowCount()) return null;
        return &self.devices[self.list.selected - own_rows];
    }

    fn keepSelected(self: *Bluetooth) void {
        self.selected = if (self.chosen()) |device| device.path else .{};
    }

    /// Invented devices.
    fn showSample(self: *Bluetooth) void {
        self.state = .ready;
        self.is_powered = true;
        self.name.set("sample-device");
        self.device_count = 0;
        const samples = [_]struct { []const u8, bool, bool }{
            .{ "Sample Headphones", true, true },
            .{ "Sample Laptop", true, false },
            .{ "Pocket Keyboard", false, false },
            .{ "Kitchen Radio", false, false },
        };
        for (samples, 0..) |sample, index| {
            var path: Path = .{};
            path.print("/sample/{d}", .{index});
            self.devices[index] = .{ .path = path, .name = .init(sample[0]), .is_named = true, .is_paired = sample[1], .is_connected = sample[2] };
            self.device_count += 1;
        }
        self.arrange();
    }

    // The page.

    pub fn open(self: *Bluetooth, io: std.Io, environment: ?*const std.process.Environ.Map, is_sample: bool) void {
        self.io = io;
        self.environment = environment;
        self.is_sample = is_sample;
        self.mode = .list;
        self.message.length = 0;
        self.list.reset();
        self.selected = .{};
        if (is_sample) return self.showSample();
        self.state = .asking;
        self.connect();
    }

    /// The page goes away: nobody can see this device any more, and nothing is looked for. BlueZ ends the
    /// search and the agent by itself with the connection.
    pub fn close(self: *Bluetooth) void {
        if (self.is_sample or self.bus.state == .closed) return;
        self.setVisible(false);
        if (self.asked != null) self.reply(false);
        self.bus.settle(100);
        self.bus.close();
        self.fail(.asking);
    }

    fn setVisible(self: *Bluetooth, on: bool) void {
        if (on == (self.visible_left_ms != null) or self.state != .ready) return;
        self.visible_left_ms = if (on) visible_ms else null;
        if (self.is_sample) return;
        if (on) {
            self.set(self.adapter.get(), adapter_interface, "DiscoverableTimeout", .{ .number = visible_ms / 1000 });
            self.set(self.adapter.get(), adapter_interface, "Pairable", .{ .on = true });
        }
        self.set(self.adapter.get(), adapter_interface, "Discoverable", .{ .on = on or self.was_discoverable });
    }

    fn rename(self: *Bluetooth) void {
        self.mode = .list;
        const name = std.mem.trim(u8, self.field.text(), " ");
        if (self.is_sample) return self.name.set(if (name.len > 0) name else "sample-device");
        // Without a name BlueZ goes back to that of the computer.
        self.set(self.adapter.get(), adapter_interface, "Alias", .{ .text = name });
    }

    fn act(self: *Bluetooth, entry: Entry) void {
        self.mode = .list;
        const device = self.chosen() orelse return;
        self.target = device.path;
        if (entry == .forget) {
            self.text.print("Forget {s}? It must pair again to connect.", .{device.name.get()});
            self.forgetting = .init(.{ .message = self.text.get(), .confirm_label = "Forget", .cancel_label = "Keep", .default_choice = .cancel });
            self.forgets_all = false;
            return;
        }
        if (self.is_sample) {
            const own = self.find(self.target.get()).?;
            own.is_connected = entry == .connect;
            own.is_paired = true;
            return self.arrange();
        }
        if (entry == .disconnect) return self.begin(.disconnecting, "Disconnect", call_ms);
        if (device.is_paired) self.begin(.connecting, "Connect", connect_ms) else self.begin(.pairing, "Pair", pair_ms);
    }

    fn forget(self: *Bluetooth) void {
        const device = self.find(self.target.get()) orelse return;
        self.say("Forgot {s}.", .{device.name.get()});
        if (self.is_sample) {
            device.is_paired = false;
            device.is_connected = false;
            return self.arrange();
        }
        self.removePairing(self.target.get());
    }

    /// BlueZ takes the pairing away and deletes its files of the device. Keyboard forgets it too.
    fn removePairing(self: *Bluetooth, path: []const u8) void {
        self.callWithPath(self.adapter.get(), adapter_interface, "RemoveDevice", path);
        var buffer: [1024]u8 = undefined;
        const file_path = kit.paths.config(self.environment orelse return, "keyboard.conf", &buffer) orelse return;
        takeOffKeyboard(self.io, file_path, path) catch |err| std.log.info("bluetooth: can't change {s}: {t}", .{ file_path, err });
    }

    fn askAboutAll(self: *Bluetooth) void {
        const count = self.savedCount();
        if (count == 0) return self.say("No device is saved.", .{});
        if (count == 1) self.text.set("Forget the saved device? Forget this one there too.") else self.text.print("Forget all {d} devices? Forget this one on each of them too.", .{count});
        self.forgetting = .init(.{ .message = self.text.get(), .confirm_label = "Forget All", .cancel_label = "Keep", .default_choice = .cancel });
        self.forgets_all = true;
    }

    /// Takes every pairing away. BlueZ says when each device has gone.
    fn forgetAll(self: *Bluetooth) void {
        const count = self.savedCount();
        for (self.devices[0..self.device_count]) |*device| {
            if (!device.is_paired) continue;
            if (self.is_sample) {
                device.is_paired = false;
                device.is_connected = false;
            } else self.removePairing(device.path.get());
        }
        self.say("Forgot {d} device{s}.", .{ count, if (count == 1) "" else "s" });
        if (self.is_sample) self.arrange();
    }

    fn offers(self: *const Bluetooth, buffer: *[2]Entry) []const Entry {
        const device = self.chosen() orelse return buffer[0..0];
        buffer[0] = if (device.is_connected) .disconnect else .connect;
        buffer[1] = .forget;
        return buffer[0..if (device.is_paired) 2 else 1];
    }

    fn openMenu(self: *Bluetooth) void {
        if (self.chosen() == null) return;
        self.menu.selected = 0;
        self.mode = .menu;
    }

    fn choose(self: *Bluetooth) void {
        if (self.state != .ready) return;
        switch (self.list.selected) {
            0 => {
                self.field = .init(32);
                self.field.setText(self.name.get());
                self.mode = .name;
            },
            1 => self.setVisible(self.visible_left_ms == null),
            2 => self.askAboutAll(),
            else => {
                const device = self.chosen() orelse return;
                if (device.is_connected) self.openMenu() else self.act(.connect);
            },
        }
    }

    fn handleQuestion(self: *Bluetooth, event: kit.KeyEvent) void {
        const asked = if (self.asked) |*question| question else return self.endQuestion();
        if (self.answer) |*answer| switch (answer.handleKey(event)) {
            .pending => return,
            .cancelled => return self.reply(false),
            .confirmed => return self.reply(true),
        };
        if (asked.kind == .typed_code) if (self.field.handleKey(event) != .ignored) return;
        if (!event.down or event.repeat) return;
        if (event.is(.esc)) return self.reply(false);
        if (event.is(.enter) and asked.kind == .typed_code and self.field.text().len > 0) self.reply(true);
    }

    pub fn handleKey(self: *Bluetooth, event: kit.KeyEvent) kit.Action {
        if (self.forgetting) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => if (self.forgets_all) self.forgetAll() else self.forget(),
            }
            self.forgetting = null;
            return .none;
        }
        switch (self.mode) {
            .question => self.handleQuestion(event),
            .name => {
                if (self.field.handleKey(event) != .ignored or !event.down) return .none;
                if (event.is(.esc)) self.mode = .list;
                if (event.is(.enter) and !event.repeat) self.rename();
            },
            .menu => {
                if (!event.down) return .none;
                var buffer: [2]Entry = undefined;
                const offered = self.offers(&buffer);
                if (event.is(.esc) or event.is(.tab) or offered.len == 0) {
                    self.mode = .list;
                } else if (event.is(.enter)) {
                    if (!event.repeat) self.act(offered[@min(self.menu.selected, offered.len - 1)]);
                } else _ = self.menu.handleKey(event, offered.len);
            },
            .list => {
                if (!event.down) return .none;
                if (event.is(.tab)) {
                    if (!event.repeat and self.doing == .nothing) self.openMenu();
                    return .none;
                }
                if (self.list.selected == 1) if (kit.nav(event)) |direction| switch (direction) {
                    .left, .right => self.setVisible(direction == .right),
                    else => {},
                };
                switch (self.list.handleKey(event, if (self.state == .ready) self.rowCount() else 0) orelse return .none) {
                    .select => self.keepSelected(),
                    .confirm => if (self.doing == .nothing) self.choose(),
                    .cancel => return .back,
                }
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const Bluetooth) ?u32 {
        if (self.is_sample) return if (self.visible_left_ms != null or self.message.length > 0) 500 else null;
        return if (self.state == .asking or self.doing != .nothing) 100 else 300;
    }

    /// Takes what has come from BlueZ, and lets the time pass. Never waits.
    pub fn tick(self: *Bluetooth, elapsed_ms: u32) void {
        self.message_left_ms -|= elapsed_ms;
        if (self.message_left_ms == 0) self.message.length = 0;
        if (self.visible_left_ms) |left| if (left <= elapsed_ms) self.setVisible(false) else {
            self.visible_left_ms = left - elapsed_ms;
        };
        if (self.is_sample) return;
        while (self.bus.next()) |message| {
            const result = switch (message.type) {
                .reply, .failure => self.answered(&message),
                .signal => self.signal(&message),
                .call => self.called(&message),
                else => {},
            };
            result catch std.log.info("bluetooth: a message that isn't as expected: {s}", .{message.member});
            self.update();
        }
        if (self.bus.state == .closed) {
            if (self.state != .no_service) self.fail(.no_service);
            self.retry_left_ms -|= elapsed_ms;
            if (self.retry_left_ms == 0) self.connect();
        }
    }

    /// The page leaves the front.
    pub fn leave(self: *Bluetooth) void {
        self.field.leave();
    }

    fn rows(self: *const Bluetooth, b: kit.Builder) kit.Element {
        switch (self.state) {
            .ready => {},
            .asking => return b.emptyState("Asking Bluetooth", .{}),
            .off => return b.emptyState("Bluetooth is off.", .{ .detail = "Go back and turn it on with C." }),
            .no_adapter => return b.emptyState("There is no Bluetooth here.", .{}),
            .no_service => return b.emptyState("BlueZ isn't running.", .{ .detail = "It does Bluetooth's work in Linux." }),
            .no_access => return b.emptyState("You have no right to use Bluetooth.", .{}),
        }
        const total = self.rowCount();
        const first = self.list.first(total);
        var items: [6]kit.ui.ListItem = undefined;
        const count = @min(items.len, total - first);
        for (items[0..count], first..) |*item, row| item.* = switch (row) {
            0 => .{ .label = "This Device", .value = b.format("{s} >", .{self.name.get()}) },
            1 => .{
                .label = "Visible to Others",
                .value = if (self.visible_left_ms) |left| b.format("{d}:{d:0>2}", .{ left / 60_000, left / 1000 % 60 }) else "Off",
                .value_color = if (self.visible_left_ms != null) .highlight else null,
            },
            2 => .{ .label = "Forget All Devices", .value = if (self.savedCount() == 0) "None Saved" else b.format("{d} Saved >", .{self.savedCount()}) },
            else => device: {
                const device = &self.devices[row - own_rows];
                break :device .{
                    .label = b.format("{s}", .{device.name.get()}),
                    .value = if (device.is_connected) "Connected" else if (device.is_paired) "Saved" else "New",
                    .value_color = if (device.is_connected) .highlight else null,
                };
            },
        };
        return b.listWindow(&self.list, items[0..count], total, .{ .density = .compact, .scroll_bar = true });
    }

    fn status(self: *const Bluetooth) ?[]const u8 {
        return switch (self.doing) {
            .pairing => "Pairing...",
            .connecting => "Connecting...",
            .disconnecting => "Disconnecting...",
            .nothing => if (self.message.length > 0) self.message.get() else null,
        };
    }

    fn questionScreen(self: *const Bluetooth, b: kit.Builder, asked: *const Question) kit.Screen {
        const esc: kit.widgets.Hint = .{ .key = "Esc", .action = "Cancel" };
        return switch (asked.kind) {
            .same_code, .allow => .{ .title = "Settings / Devices", .body = self.rows(b), .modal = b.dialog(&self.answer.?) },
            .shown_code => .{
                .title = "Devices / Pair",
                .body = b.column(.{
                    b.textf("Type this on {s}, then Enter.", .{asked.name.get()}).wrap(),
                    b.text(b.format("{s}", .{asked.code.get()})).font(if (isDigits(asked.code.get())) .clock else .mono).color(.highlight),
                }).gap(.medium).padding(.medium),
                .hints = .of(&.{esc}),
            },
            .typed_code => .{
                .title = "Devices / Pair",
                .body = b.column(.{
                    b.textf("Type the code of {s}.", .{asked.name.get()}).wrap(),
                    b.input(&self.field, ""),
                    b.text("Without a screen it is often 0000."),
                }).gap(.medium).padding(.medium),
                .hints = .of(&.{ .{ .key = "Ent", .action = "Pair" }, esc }),
                .focus = &self.field,
            },
        };
    }

    pub fn view(self: *const Bluetooth, b: kit.Builder) kit.Screen {
        switch (self.mode) {
            .question => if (self.asked) |*asked| return self.questionScreen(b, asked),
            .name => return .{
                .title = "Devices / Name",
                .body = b.column(.{ b.text("Others see this device by this name."), b.input(&self.field, "") }).gap(.medium).padding(.medium),
                .hints = .of(&.{ .{ .key = "Ent", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } }),
                .focus = &self.field,
            },
            .menu => if (self.chosen()) |device| {
                var buffer: [2]Entry = undefined;
                var labels: [2][]const u8 = undefined;
                const offered = self.offers(&buffer);
                for (labels[0..offered.len], offered) |*label, entry| label.* = entry.label();
                return .{
                    .title = b.format("Devices / {s}", .{device.name.get()}),
                    .body = b.menu(&self.menu, labels[0..offered.len]),
                    .hints = .of(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Back" } }),
                };
            },
            .list => {},
        }
        const on_device = self.chosen() != null;
        const ready = self.state == .ready;
        return .{
            .title = if (self.is_looking) "Settings / Looking" else "Settings / Devices",
            .body = self.rows(b),
            .notification = self.status(),
            .modal = if (self.forgetting) |*question| b.dialog(question) else null,
            .hints = .of(if (!ready) &.{.{ .key = "Esc", .action = "Back" }} else if (on_device)
                &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Connect" }, .{ .key = "Tab", .action = "More" } }
            else if (self.list.selected == 1)
                &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Z/C", .action = "Change" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.list.selected == 2)
                &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Forget All" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Rename" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }
};

const test_io = std.testing.io;
const adapter_path = "/org/bluez/hci0";
const headphones = adapter_path ++ "/dev_00_00_5E_00_53_01";
const keyboard = adapter_path ++ "/dev_00_00_5E_00_53_02";

// Too large for the stack.
var test_bluetooth: Bluetooth = .{};
var test_canvas: kit.Canvas = .{};

/// BlueZ on a bus of its own: it knows headphones, and finds a keyboard once it is asked to look.
const FakeBluez = if (!builtin.is_test) void else struct {
    const Self = @This();

    bus: dbus.StandIn = undefined,
    is_powered: bool = true,
    refuses_connect: bool = false,
    /// The Pair call that waits for the user.
    pair_serial: u32 = 0,
    agent_serial: u32 = 0,
    agent_answer: enum { none, yes, no } = .none,
    agent_number: u32 = 0,
    discoverable: bool = false,
    alias: kit.Text(32) = .init("sample-device"),
    told: std.EnumSet(enum { StartDiscovery, Pair, Connect, Disconnect, RemoveDevice, CancelPairing, Trusted }) = .{},

    fn device(body: *dbus.Writer, name: ?[]const u8, is_paired: bool, is_connected: bool) void {
        const interfaces = body.array(8);
        body.alignTo(8);
        body.string(device_interface);
        const values = body.array(8);
        if (name) |own| {
            body.alignTo(8);
            body.string("Name");
            body.variantString(own);
        }
        body.alignTo(8);
        body.string("Alias");
        body.variantString(name orelse "00-00-5E-00-53-09");
        body.alignTo(8);
        body.string("Paired");
        body.variantBoolean(is_paired);
        body.alignTo(8);
        body.string("Connected");
        body.variantBoolean(is_connected);
        body.endArray(values);
        body.endArray(interfaces);
    }

    fn adapter(self: *Self, body: *dbus.Writer) void {
        const interfaces = body.array(8);
        body.alignTo(8);
        body.string(adapter_interface);
        const values = body.array(8);
        body.alignTo(8);
        body.string("Powered");
        body.variantBoolean(self.is_powered);
        body.alignTo(8);
        body.string("Alias");
        body.variantString(self.alias.get());
        body.alignTo(8);
        body.string("Discoverable");
        body.variantBoolean(self.discoverable);
        body.endArray(values);
        body.endArray(interfaces);
    }

    fn found(self: *Self, path: []const u8, name: ?[]const u8) !void {
        var buffer: [1024]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        device(&body, name, false, false);
        try self.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesAdded", .signature = "oa{sa{sv}}" }, &body);
    }

    fn changed(self: *Self, path: []const u8, interface: []const u8, name: []const u8, on: bool) !void {
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(interface);
        const values = body.array(8);
        body.alignTo(8);
        body.string(name);
        body.variantBoolean(on);
        body.endArray(values);
        body.endArray(body.array(4));
        try self.bus.signal(.{ .path = path, .interface = properties, .member = "PropertiesChanged", .signature = "sa{sv}as" }, &body);
    }

    /// Asks the page's agent about a device, with a code or without.
    fn askAgent(self: *Self, member: []const u8, signature: []const u8, path: []const u8, code: ?u32) !void {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        if (code) |number| body.int(u32, number);
        if (std.mem.eql(u8, signature, "ouq")) body.int(u16, 0);
        self.agent_answer = .none;
        self.agent_serial = try self.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = member, .signature = signature }, &body);
    }

    fn handle(self: *Self, message: *const dbus.Message) !void {
        if (message.type != .call) {
            if (message.reply_to != self.agent_serial) return;
            self.agent_answer = if (message.type == .reply) .yes else .no;
            var body = message.body("u") catch return;
            self.agent_number = body.int(u32) catch 0;
            return;
        }
        var buffer: [2048]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        const member = message.member;
        if (std.mem.eql(u8, member, "GetNameOwner")) {
            body.string(":1.2");
            return self.bus.answer(message.serial, "s", &body);
        }
        if (std.mem.eql(u8, member, "GetManagedObjects")) {
            const paths = body.array(8);
            body.alignTo(8);
            body.string(adapter_path);
            self.adapter(&body);
            body.alignTo(8);
            body.string(headphones);
            device(&body, "Sample \x1bHeadphones", true, false);
            body.endArray(paths);
            return self.bus.answer(message.serial, "a{oa{sa{sv}}}", &body);
        }
        if (std.mem.eql(u8, member, "Set")) {
            var values = try message.body("ssv");
            _ = try values.string();
            const name = try values.string();
            const value = try values.variant();
            if (std.mem.eql(u8, name, "Discoverable")) self.discoverable = value.boolean().?;
            if (std.mem.eql(u8, name, "Alias")) self.alias.set(value.string().?);
            if (std.mem.eql(u8, name, "Trusted")) self.told.insert(.Trusted);
        }
        if (std.meta.stringToEnum(@TypeOf(self.told).Key, member)) |known| {
            self.told.insert(known);
            switch (known) {
                .StartDiscovery => {
                    try self.found(keyboard, "Pocket Keyboard");
                    try self.found(adapter_path ++ "/dev_00_00_5E_00_53_09", null);
                },
                // The answer comes when the user has decided.
                .Pair => {
                    self.pair_serial = message.serial;
                    return;
                },
                .Connect => {
                    if (self.refuses_connect) return self.bus.refuse(message.serial, "org.bluez.Error.ConnectionAttemptFailed");
                    try self.changed(message.path, device_interface, "Connected", true);
                },
                .Disconnect => try self.changed(message.path, device_interface, "Connected", false),
                .RemoveDevice => {
                    var text: [256]u8 = undefined;
                    var gone: dbus.Writer = .{ .buffer = &text };
                    var asked = try message.body("o");
                    gone.string(try asked.string());
                    const interfaces = gone.array(4);
                    gone.string(device_interface);
                    gone.endArray(interfaces);
                    try self.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesRemoved", .signature = "oas" }, &gone);
                },
                .CancelPairing, .Trusted => {},
            }
        }
        try self.bus.answer(message.serial, "", null);
    }

    /// Lets both sides work until neither has news.
    fn pass(self: *Self, elapsed_ms: u32) !void {
        test_bluetooth.tick(elapsed_ms);
        var quiet: usize = 0;
        while (quiet < 5) {
            var is_quiet = true;
            while (try self.bus.next()) |message| {
                try self.handle(&message);
                is_quiet = false;
            }
            test_bluetooth.tick(0);
            quiet = if (is_quiet) quiet + 1 else 0;
            if (is_quiet) test_io.sleep(.fromMilliseconds(1), .awake) catch {};
        }
    }

    fn begin(self: *Self) !void {
        try self.bus.init();
        test_bluetooth = .{};
        test_bluetooth.open(test_io, &self.bus.environment, false);
        try self.pass(0);
    }
};

fn press(text: []const u8) void {
    for (text) |character| _ = test_bluetooth.handleKey(.{ .key = switch (character) {
        '\n' => .{ .named = .enter },
        '\t' => .{ .named = .tab },
        '<' => .{ .named = .esc },
        ' ' => .{ .named = .space },
        else => .{ .character = character },
    }, .down = true });
}

fn expectSaid(text: []const u8) !void {
    try std.testing.expectEqualStrings(text, test_bluetooth.message.get());
}

test "a device that is chosen here pairs after its code is compared, and then connects" {
    var bluez: FakeBluez = .{};
    try bluez.begin();
    defer bluez.bus.deinit();
    const page = &test_bluetooth;
    defer page.close();
    try std.testing.expectEqual(.ready, page.state);
    // The one without a name isn't shown, and a name can't carry control characters.
    try std.testing.expectEqual(own_rows + 2, page.rowCount());
    try std.testing.expectEqualStrings("Sample  Headphones", page.devices[0].name.get());

    press("xxxx\n");
    try bluez.pass(0);
    try std.testing.expectEqual(.pairing, page.doing);
    try bluez.askAgent("RequestConfirmation", "ou", keyboard, 7042);
    try bluez.pass(0);
    try std.testing.expectEqualStrings("Does Pocket Keyboard show 007 042 too?", page.answer_text.get());
    // Enter alone says no.
    press("c\n");
    try bluez.pass(0);
    try std.testing.expectEqual(.yes, bluez.agent_answer);
    try bluez.changed(keyboard, device_interface, "Paired", true);
    try bluez.bus.answer(bluez.pair_serial, "", null);
    try bluez.pass(0);
    try std.testing.expect(bluez.told.contains(.Trusted) and bluez.told.contains(.Connect));
    try expectSaid("Pocket Keyboard is connected.");
    // It is now the first device, and still the selected one.
    try std.testing.expectEqualStrings(keyboard, page.chosen().?.path.get());
    try std.testing.expectEqual(own_rows, page.list.selected);

    press("\n");
    try std.testing.expectEqual(.menu, page.mode);
    press("\n");
    try bluez.pass(0);
    try expectSaid("Pocket Keyboard is disconnected.");
    press("\tx\nc\n");
    try bluez.pass(0);
    try std.testing.expect(bluez.told.contains(.RemoveDevice));
    try std.testing.expectEqual(own_rows + 1, page.rowCount());
}

test "a code to type is shown until Esc ends the pairing, and one of the other device is typed here" {
    var bluez: FakeBluez = .{};
    try bluez.begin();
    defer bluez.bus.deinit();
    const page = &test_bluetooth;
    defer page.close();
    press("xxxx\n");
    try bluez.pass(0);
    try bluez.askAgent("DisplayPasskey", "ouq", keyboard, 1234);
    try bluez.pass(0);
    try std.testing.expectEqual(.yes, bluez.agent_answer);
    try std.testing.expectEqualStrings("001234", page.asked.?.code.get());
    const theme = kit.BuiltInTheme.default.load();
    kit.ui.draw(page, &test_canvas, .{ .theme = &theme, .status = .{} });
    press("<");
    try bluez.pass(0);
    try std.testing.expect(bluez.told.contains(.CancelPairing));
    try bluez.bus.refuse(bluez.pair_serial, "org.bluez.Error.AuthenticationCanceled");
    try bluez.pass(0);
    try expectSaid("Pairing was stopped.");
    try std.testing.expectEqual(.list, page.mode);

    press("\n");
    try bluez.pass(0);
    try bluez.askAgent("RequestPasskey", "o", keyboard, null);
    try bluez.pass(0);
    press("0815\n");
    try bluez.pass(0);
    try std.testing.expectEqual(.yes, bluez.agent_answer);
    try std.testing.expectEqual(815, bluez.agent_number);
}

test "others can pair only while this device is visible, and only after a yes" {
    var bluez: FakeBluez = .{};
    try bluez.begin();
    defer bluez.bus.deinit();
    const page = &test_bluetooth;
    try bluez.askAgent("RequestAuthorization", "o", keyboard, null);
    try bluez.pass(0);
    try std.testing.expectEqual(.no, bluez.agent_answer);
    try std.testing.expectEqual(.list, page.mode);

    press("xc");
    try bluez.pass(0);
    try std.testing.expect(bluez.discoverable);
    try bluez.askAgent("RequestAuthorization", "o", keyboard, null);
    try bluez.pass(0);
    try std.testing.expectEqual(.question, page.mode);
    press("\n");
    try bluez.pass(0);
    try std.testing.expectEqual(.no, bluez.agent_answer);

    // It ends by itself, and with the page.
    try bluez.pass(visible_ms);
    try std.testing.expect(!bluez.discoverable);
    press("c");
    try bluez.pass(0);
    try std.testing.expect(bluez.discoverable);
    page.close();
    // The page has hung up, so BlueZ can't answer.
    while (try bluez.bus.next()) |message| bluez.handle(&message) catch |err| try std.testing.expectEqual(error.WriteFailed, err);
    try std.testing.expect(!bluez.discoverable);
}

test "Forget All Devices asks first, and takes only the saved ones away" {
    var bluez: FakeBluez = .{};
    try bluez.begin();
    defer bluez.bus.deinit();
    const page = &test_bluetooth;
    defer page.close();
    try bluez.changed(keyboard, device_interface, "Paired", true);
    try bluez.pass(0);
    press("xx\n");
    try std.testing.expectEqualStrings("Forget all 2 devices? Forget this one on each of them too.", page.text.get());
    // Enter alone keeps them.
    press("\n");
    try bluez.pass(0);
    try std.testing.expect(!bluez.told.contains(.RemoveDevice) and page.savedCount() == 2);
    press("\nc\n");
    try bluez.pass(0);
    try expectSaid("Forgot 2 devices.");
    try std.testing.expect(page.savedCount() == 0 and page.rowCount() == own_rows);
    press("\n");
    try expectSaid("No device is saved.");
    try std.testing.expect(page.forgetting == null);
}

test "a forgotten device leaves the list of Keyboard, and the others stay" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const before = "# Keyboard and mouse: the system of each computer.\nusb linux\ncomputer macos 00:00:5e:00:53:01 Laptop\ncomputer linux 00:00:5E:00:53:02 Phone\ncomputer linux Old PC\n";
    try directory.dir.writeFile(test_io, .{ .sub_path = "keyboard.conf", .data = before });
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(test_io, "keyboard.conf", &buffer);
    const file_path = buffer[0..length];
    var read: [512]u8 = undefined;
    try takeOffKeyboard(test_io, file_path, adapter_path ++ "/dev_00_00_5E_00_53_09");
    try std.testing.expectEqualStrings(before, try directory.dir.readFile(test_io, "keyboard.conf", &read));
    try takeOffKeyboard(test_io, file_path, headphones);
    try std.testing.expectEqualStrings("# Keyboard and mouse: the system of each computer.\nusb linux\ncomputer linux 00:00:5E:00:53:02 Phone\ncomputer linux Old PC\n", try directory.dir.readFile(test_io, "keyboard.conf", &read));
    // Without Keyboard's file there is nothing to do.
    try directory.dir.deleteFile(test_io, "keyboard.conf");
    try takeOffKeyboard(test_io, file_path, headphones);
}

test "a failure is told in words, the name can be changed, and off says so" {
    var bluez: FakeBluez = .{ .refuses_connect = true };
    try bluez.begin();
    defer bluez.bus.deinit();
    const page = &test_bluetooth;
    defer page.close();
    press("xxx\n");
    try bluez.pass(0);
    try expectSaid("It doesn't answer. Is it on?");
    press("fff\n2\n");
    try bluez.pass(0);
    try std.testing.expectEqualStrings("sample-device2", bluez.alias.get());
    try bluez.changed(adapter_path, adapter_interface, "Powered", false);
    try bluez.pass(0);
    try std.testing.expectEqual(.off, page.state);
    press("\n\tc");
    try std.testing.expectEqual(.list, page.mode);
}

test "random keys on the invented devices keep the page in order" {
    var prng: std.Random.DefaultPrng = .init(0xb1e);
    const random = prng.random();
    const theme = kit.BuiltInTheme.default.load();
    const keys = "fxzc\n\t<a 1xx\n";
    test_bluetooth = .{};
    test_bluetooth.open(test_io, null, true);
    for (0..3000) |step| {
        press(&.{keys[random.uintLessThan(usize, keys.len)]});
        test_bluetooth.tick(200);
        try std.testing.expect(test_bluetooth.list.selected < test_bluetooth.rowCount());
        if (step % 5 == 0) kit.ui.draw(&test_bluetooth, &test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

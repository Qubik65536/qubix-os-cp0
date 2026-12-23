//! Transports: how reports reach the computer. The simulated one records every report for the
//! emulator and the tests. The USB gadget and Bluetooth LE ones are for the device. Bluetooth LE, in
//! bluetooth.zig, has been used there with a Mac. A computer has seen the USB keyboard once, but no key has reached one yet.

const std = @import("std");
const kit = @import("kit");
const BluetoothLe = @import("bluetooth.zig").BluetoothLe;
const computers = @import("computers.zig");
const gadget = @import("gadget.zig");
const hid = @import("hid.zig");

pub const Kind = enum {
    usb,
    bluetooth,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .usb => "USB",
            .bluetooth => "Bluetooth LE",
        };
    }
};

/// What the user opens: the cable, a new computer, or a saved one by its address.
pub const Target = union(enum) {
    usb,
    /// With those that are saved already.
    pair: []const computers.Computer,
    saved: ?computers.Address,

    pub fn kind(self: Target) Kind {
        return if (self == .usb) .usb else .bluetooth;
    }
};

/// A new computer that wants the keyboard, for the question on the screen.
pub const Asking = struct {
    /// Tells one question from the next.
    number: u32,
    name: []const u8,
    /// The code that the computer shows too, when it can.
    code: ?u32,
    /// It has paired with this device before, for something else.
    is_paired: bool = false,
};

/// The computer of a session. One on the cable has no address, and says no name.
pub const Peer = struct { name: []const u8, address: ?computers.Address };

/// How far forgetting a saved computer is.
pub const Forgetting = @FieldType(BluetoothLe, "forgetting");

pub const State = enum {
    idle,
    /// Waiting for a cable, a pairing or a saved computer.
    waiting,
    /// sudo asks for the user's password before USB can be set up.
    needs_password,
    connected,
    /// The connection dropped. The computer lets go of every key by itself.
    lost,
    /// This transport can't work here, such as without USB device mode.
    unavailable,
};

/// What the simulated computer holds down, as the reports it got say.
pub const Computer = struct {
    keyboard: hid.KeyboardReport = .{},
    buttons: hid.Buttons = .{},
    consumer: u16 = 0,

    pub fn apply(self: *Computer, report: hid.Report) void {
        switch (report) {
            .keyboard => |keyboard| self.keyboard = keyboard,
            .mouse => |mouse| self.buttons = mouse.buttons,
            .consumer => |consumer| self.consumer = consumer.usage,
        }
    }

    /// No key, button or media key is down.
    pub fn isIdle(self: Computer) bool {
        return self.keyboard.isEmpty() and self.buttons.isEmpty() and self.consumer == 0;
    }
};

pub const Record = struct {
    at_ms: u64,
    /// Counts connections, so that a test can see which one a report went to.
    connection: u32,
    report: hid.Report,
};

/// A computer that answers after a delay and records every report it gets.
pub const Simulated = struct {
    pub const capacity = 4096;

    kind: Kind = .usb,
    link: State = .idle,
    /// How long the simulated computer takes to answer, as a cable or a pairing would.
    delay_ms: u32 = 1200,
    waited_ms: u32 = 0,
    /// The name a computer gives when it pairs.
    peer: []const u8 = "Laptop",
    /// A new computer needs the user's yes, as over Bluetooth LE.
    asks: bool = false,
    /// It came over its connection for sound, which carries no keys.
    is_classic: bool = false,
    is_new: bool = false,
    question: enum { none, open, refused } = .none,
    is_forgotten: bool = false,
    connection: u32 = 0,
    computer: Computer = .{},
    /// The last reports, oldest first once the ring has wrapped.
    records: [capacity]Record = undefined,
    sent: usize = 0,

    fn answerNow(self: *Simulated) void {
        if (!self.asks or !self.is_new) {
            self.link = .connected;
        } else if (self.question == .none) self.question = .open;
    }

    pub fn start(self: *Simulated, to: Target) void {
        self.kind = to.kind();
        self.is_new = to == .pair;
        self.question = .none;
        self.link = .waiting;
        self.waited_ms = 0;
        self.connection += 1;
        self.computer = .{};
        if (self.delay_ms == 0) self.answerNow();
    }

    pub fn advance(self: *Simulated, elapsed_ms: u32) void {
        if (self.link != .waiting) return;
        self.waited_ms +|= elapsed_ms;
        if (self.waited_ms >= self.delay_ms) self.answerNow();
    }

    pub fn send(self: *Simulated, report: hid.Report, at_ms: u64) !void {
        if (self.link != .connected) return error.NotConnected;
        self.records[self.sent % capacity] = .{ .at_ms = at_ms, .connection = self.connection, .report = report };
        self.sent += 1;
        self.computer.apply(report);
    }

    /// Ends the session as the app does. The computer keeps what the last reports said.
    pub fn end(self: *Simulated) void {
        self.link = .idle;
    }

    /// The cable comes out or the radio link breaks.
    pub fn drop(self: *Simulated) void {
        if (self.link == .idle) return;
        self.link = .lost;
        self.computer = .{};
    }

    /// A report from the end: 0 is the last one sent.
    pub fn recent(self: *const Simulated, back: usize) ?Record {
        if (back >= self.sent or back >= capacity) return null;
        return self.records[(self.sent - 1 - back) % capacity];
    }
};

/// The USB gadget: a boot keyboard, and the mouse and media keys on a second device. A helper
/// that runs as root sets it up when a session starts and takes it away when it ends (see
/// gadget.zig); this side writes the reports. No key has reached a computer yet. It needs the side
/// switch on Slave, which turns off the internal hub with Ethernet and the other ports.
pub const UsbGadget = struct {
    const check_ms = 250;
    /// The computer asks for reports every few milliseconds. One that takes none for this long
    /// is asleep or gone, and an app that waited for it would stand still.
    const write_timeout_ms = 500;
    /// How long a computer must have the gadget before the session starts. The device's own
    /// service starts ADB over a second or two after that, which unplugs everything once more.
    const settled_ms = 3000;

    io: std.Io,
    helper: kit.helper.Helper = .{},
    /// The tests put a helper and folders of their own here.
    helper_options: kit.helper.Helper.Options = .{ .root = true },
    controllers: []const u8 = "/sys/class/udc",
    nodes: []const u8 = "/dev/hidg",
    link: State = .idle,
    keyboard_node: ?std.Io.File = null,
    pointer_node: ?std.Io.File = null,
    /// What the helper said: the controller, and the numbers of the two devices.
    controller: [64]u8 = undefined,
    controller_len: usize = 0,
    numbers: [2]u32 = undefined,
    since_check_ms: u32 = 0,
    configured_ms: u32 = 0,

    /// Why it is unavailable, for the screen.
    pub fn reason(self: *const UsbGadget) []const u8 {
        return self.helper.text();
    }

    /// The controller's state, such as "configured" once a computer has taken the gadget.
    fn controllerState(self: *UsbGadget, buffer: []u8) ?[]const u8 {
        var path: [160]u8 = undefined;
        const state_path = std.fmt.bufPrint(&path, "{s}/{s}/state", .{ self.controllers, self.controller[0..self.controller_len] }) catch return null;
        const text = std.Io.Dir.cwd().readFile(self.io, state_path, buffer) catch return null;
        return std.mem.trim(u8, text, " \n");
    }

    fn openNode(self: *UsbGadget, number: u32) !std.Io.File {
        var buffer: [512]u8 = undefined;
        const path = std.fmt.bufPrint(&buffer, "{s}{d}", .{ self.nodes, number }) catch return error.NameTooLong;
        return std.Io.Dir.cwd().openFile(self.io, path, .{ .mode = .write_only });
    }

    fn openNodes(self: *UsbGadget) !void {
        if (self.keyboard_node == null) self.keyboard_node = try self.openNode(self.numbers[0]);
        if (self.pointer_node == null) self.pointer_node = try self.openNode(self.numbers[1]);
    }

    fn closeNodes(self: *UsbGadget) void {
        if (self.keyboard_node) |node| node.close(self.io);
        if (self.pointer_node) |node| node.close(self.io);
        self.keyboard_node = null;
        self.pointer_node = null;
    }

    /// Reads "<controller> <number> <number>".
    fn readAnswer(self: *UsbGadget, text: []const u8) !void {
        var words = std.mem.tokenizeScalar(u8, text, ' ');
        const name = words.next() orelse return error.NoController;
        if (name.len > self.controller.len) return error.NameTooLong;
        for (&self.numbers) |*number| number.* = try std.fmt.parseInt(u32, words.next() orelse return error.NoNumber, 10);
        @memcpy(self.controller[0..name.len], name);
        self.controller_len = name.len;
    }

    /// `given` says that the user has just given the password.
    pub fn start(self: *UsbGadget, given: bool) void {
        self.closeNodes();
        self.controller_len = 0;
        self.since_check_ms = check_ms;
        self.configured_ms = 0;
        self.link = .waiting;
        var options = self.helper_options;
        options.given = given;
        self.helper.start(self.io, gadget.step_name, options);
        if (self.helper.state == .failed) self.link = .unavailable;
    }

    fn followHelper(self: *UsbGadget) void {
        const state = self.helper.poll();
        if (self.link != .waiting and self.link != .connected) return;
        switch (state) {
            .ready => if (self.controller_len == 0) self.readAnswer(self.helper.text()) catch {
                self.link = .unavailable;
            },
            .refused => self.link = .needs_password,
            .failed => {
                self.closeNodes();
                self.link = if (self.link == .connected) .lost else .unavailable;
            },
            else => {},
        }
    }

    pub fn advance(self: *UsbGadget, elapsed_ms: u32) void {
        self.followHelper();
        if (self.controller_len == 0 or (self.link != .waiting and self.link != .connected)) return;
        self.since_check_ms +|= elapsed_ms;
        if (self.since_check_ms < check_ms) return;
        const since_ms = self.since_check_ms;
        self.since_check_ms = 0;
        var buffer: [32]u8 = undefined;
        const is_configured = if (self.controllerState(&buffer)) |state| std.mem.eql(u8, state, "configured") else false;
        self.configured_ms = if (is_configured) self.configured_ms +| since_ms else 0;
        if (self.configured_ms >= settled_ms and self.link == .waiting) {
            self.openNodes() catch |err| {
                std.log.info("usb: the devices {d} and {d}: {t}", .{ self.numbers[0], self.numbers[1], err });
                return;
            };
            self.link = .connected;
        } else if (!is_configured and self.link == .connected) {
            self.closeNodes();
            self.link = .lost;
        }
    }

    pub fn send(self: *UsbGadget, report: hid.Report) !void {
        if (self.link != .connected) return error.NotConnected;
        var buffer: [9]u8 = undefined;
        const node = switch (report) {
            .keyboard => self.keyboard_node,
            .mouse, .consumer => self.pointer_node,
        } orelse return error.NotConnected;
        const ids: hid.ReportIds = if (report == .keyboard) .{} else hid.usb_pointer_ids;
        // A report goes out whole or not at all.
        const result = try self.io.operateTimeout(.{ .file_write_streaming = .{
            .file = node,
            .data = &.{hid.encode(report, ids, &buffer)},
        } }, .{ .duration = .{ .raw = .fromMilliseconds(write_timeout_ms), .clock = .awake } });
        _ = try result.file_write_streaming;
    }

    /// Takes the gadget away, so that the computer sees the keyboard unplugged. The helper does
    /// it, also when this app is gone.
    pub fn end(self: *UsbGadget) void {
        self.closeNodes();
        self.helper.end();
        self.link = .idle;
    }
};

/// The transports of the device, one at a time.
pub const Device = struct {
    kind: Kind = .usb,
    usb: UsbGadget,
    bluetooth: BluetoothLe,
};

pub const Transport = union(enum) {
    simulated: Simulated,
    device: Device,

    pub fn start(self: *Transport, to: Target) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.start(to),
            .device => |*device| {
                device.kind = to.kind();
                switch (to) {
                    .usb => device.usb.start(false),
                    .pair => |saved| device.bluetooth.pair(saved),
                    .saved => |address| device.bluetooth.reconnect(address),
                }
            },
        }
    }

    /// Puts back what a crash of this app has left behind.
    pub fn recover(self: *Transport) void {
        if (self.* == .device) self.device.bluetooth.recover();
    }

    /// The new computer that waits for the user's answer.
    pub fn asking(self: *const Transport) ?Asking {
        switch (self.*) {
            .simulated => |*simulated| return if (simulated.link == .waiting and simulated.question == .open)
                .{ .number = simulated.connection, .name = simulated.peer, .code = 482913 }
            else
                null,
            .device => |*device| {
                const question = if (device.bluetooth.question) |*found| found else return null;
                return .{ .number = device.bluetooth.questions, .name = question.name.get(), .code = question.code, .is_paired = question.is_paired };
            },
        }
    }

    pub fn answer(self: *Transport, is_allowed: bool) void {
        switch (self.*) {
            .simulated => |*simulated| {
                simulated.question = .refused;
                if (is_allowed) simulated.link = .connected;
            },
            .device => |*device| device.bluetooth.answer(is_allowed),
        }
    }

    /// The name by which other computers find this device as a keyboard.
    pub fn ownName(self: *const Transport) computers.Name {
        return switch (self.*) {
            .simulated => .init("Qubix Keyboard"),
            .device => |*device| if (device.bluetooth.name.length == 0) .init("This Device") else device.bluetooth.shownName(),
        };
    }

    /// The name of a phone or computer that came over its connection for sound. Keys can't go that way.
    pub fn classicName(self: *const Transport) ?[]const u8 {
        return switch (self.*) {
            .simulated => |*simulated| if (simulated.is_classic) simulated.peer else null,
            .device => |*device| device.bluetooth.classicName(),
        };
    }

    /// A code that the user has to type on the computer, as an older one may want.
    pub fn passkey(self: *const Transport) ?u32 {
        return if (self.* == .device) self.device.bluetooth.passkey else null;
    }

    /// Takes the pairing of a saved computer back.
    pub fn forget(self: *Transport, address: computers.Address) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.is_forgotten = true,
            .device => |*device| {
                device.kind = .bluetooth;
                device.bluetooth.forget(address);
            },
        }
    }

    pub fn forgetting(self: *const Transport) Forgetting {
        return switch (self.*) {
            .simulated => |*simulated| if (simulated.is_forgotten) .done else .none,
            .device => |*device| device.bluetooth.forgetting,
        };
    }

    /// Starts USB again after the user gave the password.
    pub fn startWithPassword(self: *Transport) void {
        if (self.* == .device) self.device.usb.start(true);
    }

    /// The program that checks the password.
    pub fn sudo(self: *const Transport) []const u8 {
        return switch (self.*) {
            .simulated => "sudo",
            .device => |*device| device.usb.helper_options.sudo,
        };
    }

    pub fn advance(self: *Transport, elapsed_ms: u32) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.advance(elapsed_ms),
            .device => |*device| {
                device.usb.advance(elapsed_ms);
                device.bluetooth.work(elapsed_ms);
            },
        }
    }

    pub fn state(self: *const Transport) State {
        return switch (self.*) {
            .simulated => |*simulated| simulated.link,
            .device => |*device| switch (device.kind) {
                .usb => device.usb.link,
                .bluetooth => device.bluetooth.link,
            },
        };
    }

    /// Why the transport is unavailable, short enough for the line above the list.
    pub fn reason(self: *const Transport) []const u8 {
        return switch (self.*) {
            .simulated => "Not Available",
            .device => |*device| switch (device.kind) {
                .usb => device.usb.reason(),
                .bluetooth => device.bluetooth.problem,
            },
        };
    }

    /// USB is still being set up, before a cable can be found.
    pub fn isSettingUp(self: *const Transport) bool {
        if (self.* != .device or self.device.kind != .usb) return false;
        const usb = &self.device.usb;
        return usb.helper.state == .working or (usb.link == .waiting and usb.configured_ms > 0);
    }

    /// How often the transport needs time to pass, or never.
    pub fn pollInterval(self: *const Transport) ?u32 {
        if (self.* == .device) {
            // Until everything is put back, also after the session.
            const bluetooth = self.device.bluetooth.interval();
            if (self.device.usb.helper.state == .ending) return @min(100, bluetooth orelse 100);
            if (bluetooth != null) return bluetooth;
        }
        return switch (self.state()) {
            .waiting => 100,
            .connected => if (self.* == .device) UsbGadget.check_ms else null,
            .idle, .needs_password, .lost, .unavailable => null,
        };
    }

    pub fn send(self: *Transport, report: hid.Report, at_ms: u64) !void {
        switch (self.*) {
            .simulated => |*simulated| try simulated.send(report, at_ms),
            .device => |*device| switch (device.kind) {
                .usb => try device.usb.send(report),
                .bluetooth => try device.bluetooth.send(report),
            },
        }
    }

    pub fn end(self: *Transport) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.end(),
            .device => |*device| switch (device.kind) {
                .usb => device.usb.end(),
                .bluetooth => device.bluetooth.end(),
            },
        }
    }

    /// Waits a moment until Bluetooth is back as it was, before the app ends.
    pub fn finish(self: *Transport) void {
        if (self.* == .device) self.device.bluetooth.finish();
    }

    /// The computer of the session.
    pub fn peer(self: *const Transport) Peer {
        return switch (self.*) {
            .simulated => |*simulated| .{ .name = simulated.peer, .address = .parse("02:00:00:00:00:01") },
            .device => |*device| if (device.kind == .bluetooth) device.bluetooth.peer() orelse .{ .name = "", .address = null } else .{ .name = "", .address = null },
        };
    }
};

test "the simulated computer answers after its delay" {
    var simulated: Simulated = .{ .delay_ms = 300 };
    simulated.start(.{ .saved = null });
    try std.testing.expectEqual(State.waiting, simulated.link);
    try std.testing.expectError(error.NotConnected, simulated.send(.{ .keyboard = .{} }, 0));
    simulated.advance(200);
    try std.testing.expectEqual(State.waiting, simulated.link);
    simulated.advance(100);
    try std.testing.expectEqual(State.connected, simulated.link);
}

// Too large for the stack.
var test_simulated: Simulated = .{};

test "the simulated computer records reports and holds what they say" {
    test_simulated = .{ .delay_ms = 0 };
    const simulated = &test_simulated;
    simulated.start(.usb);
    try simulated.send(.{ .keyboard = .{ .keys = .{ 4, 0, 0, 0, 0, 0 } } }, 10);
    try simulated.send(.{ .mouse = .{ .buttons = .{ .left = true } } }, 20);
    try std.testing.expect(!simulated.computer.isIdle());
    try std.testing.expectEqual(20, simulated.recent(0).?.at_ms);
    try std.testing.expectEqual(4, simulated.recent(1).?.report.keyboard.keys[0]);
    try std.testing.expectEqual(null, simulated.recent(2));
    // A dropped link lets go of everything, as a computer does when a keyboard goes.
    simulated.drop();
    try std.testing.expectEqual(State.lost, simulated.link);
    try std.testing.expect(simulated.computer.isIdle());
    try std.testing.expectError(error.NotConnected, simulated.send(.{ .consumer = .{ .usage = 0xcd } }, 30));
}

test "the record ring keeps the newest reports" {
    test_simulated = .{ .delay_ms = 0 };
    const simulated = &test_simulated;
    simulated.start(.usb);
    for (0..Simulated.capacity + 5) |at| try simulated.send(.{ .mouse = .{} }, at);
    try std.testing.expectEqual(Simulated.capacity + 4, simulated.recent(0).?.at_ms);
    try std.testing.expectEqual(5, simulated.recent(Simulated.capacity - 1).?.at_ms);
    try std.testing.expectEqual(null, simulated.recent(Simulated.capacity));
}

test "a new simulated computer waits for the answer, and a saved one doesn't" {
    var transport: Transport = .{ .simulated = .{ .delay_ms = 0, .asks = true } };
    transport.start(.{ .pair = &.{} });
    try std.testing.expectEqualStrings("Laptop", transport.asking().?.name);
    try std.testing.expectEqual(State.waiting, transport.state());
    transport.answer(false);
    transport.advance(1000);
    try std.testing.expect(transport.asking() == null and transport.state() == .waiting);
    transport.start(.{ .saved = null });
    try std.testing.expectEqual(State.connected, transport.state());
}

/// A helper that stands in for sudo and the root side, and files that stand in for the kernel's.
pub const FakeUsb = struct {
    directory: std.testing.TmpDir,
    sudo: [1024]u8 = undefined,
    controllers: [1024]u8 = undefined,
    nodes: [1024]u8 = undefined,

    pub fn init(self: *FakeUsb, script: []const u8) !UsbGadget {
        const io = std.testing.io;
        self.directory = std.testing.tmpDir(.{});
        const dir = self.directory.dir;
        try dir.createDirPath(io, "udc/port");
        try dir.writeFile(io, .{ .sub_path = "udc/port/state", .data = "configured\n" });
        for ([_][]const u8{ "hidg3", "hidg4" }) |name| try dir.writeFile(io, .{ .sub_path = name, .data = "" });
        try dir.writeFile(io, .{ .sub_path = "sudo", .data = script, .flags = .{ .permissions = .fromMode(0o755) } });
        var here: [900]u8 = undefined;
        const path = here[0..try dir.realPathFile(io, ".", &here)];
        return .{
            .io = io,
            .helper_options = .{ .root = true, .program = "/bin/qubix-keyboard", .sudo = try std.fmt.bufPrint(&self.sudo, "{s}/sudo", .{path}) },
            .controllers = try std.fmt.bufPrint(&self.controllers, "{s}/udc", .{path}),
            .nodes = try std.fmt.bufPrint(&self.nodes, "{s}/hidg", .{path}),
        };
    }
};

const working_helper = "#!/bin/sh\necho 'ready port 3 4'\nread line\n";

/// Lets time pass until the gadget is in a state.
fn advanceUntil(usb: *UsbGadget, wanted: State) !void {
    for (0..2000) |_| {
        usb.advance(UsbGadget.check_ms);
        if (usb.link == wanted) return;
        usb.io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    return error.TestUnexpectedResult;
}

test "a USB session writes to the devices that the helper names, again and again" {
    if (!kit.helper.supported) return error.SkipZigTest;
    var fake: FakeUsb = undefined;
    var usb = try fake.init(working_helper);
    defer fake.directory.cleanup();
    for (0..2) |_| {
        usb.start(false);
        try std.testing.expectEqual(State.waiting, usb.link);
        try advanceUntil(&usb, .connected);
        try usb.send(.{ .keyboard = .{ .keys = .{ 4, 0, 0, 0, 0, 0 } } });
        usb.end();
        try std.testing.expectEqual(State.idle, usb.link);
    }
    // The last helper ends once its pipe has closed.
    for (0..2000) |_| {
        usb.advance(100);
        if (!usb.helper.isRunning()) break;
        usb.io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.TestUnexpectedResult;
    var buffer: [32]u8 = undefined;
    const sent = try fake.directory.dir.readFile(std.testing.io, "hidg3", &buffer);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 4, 0, 0, 0, 0, 0 }, sent);
}

test "a session starts once the gadget has stayed with the computer" {
    if (!kit.helper.supported) return error.SkipZigTest;
    var fake: FakeUsb = undefined;
    var usb = try fake.init(working_helper);
    defer fake.directory.cleanup();
    usb.start(false);
    for (0..2000) |_| {
        usb.advance(0);
        if (usb.helper.state == .ready) break;
        usb.io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    // ADB starts over two seconds after the computer took the gadget.
    for ([_][]const u8{ "configured\n", "not attached\n", "configured\n" }, [_]u32{ 2000, 1000, 2750 }) |state, ms| {
        try fake.directory.dir.writeFile(std.testing.io, .{ .sub_path = "udc/port/state", .data = state });
        for (0..ms / UsbGadget.check_ms) |_| {
            usb.advance(UsbGadget.check_ms);
            try std.testing.expectEqual(State.waiting, usb.link);
        }
    }
    usb.advance(UsbGadget.check_ms);
    try std.testing.expectEqual(State.connected, usb.link);
    usb.end();
}

test "a computer that goes and a helper that dies end the session" {
    if (!kit.helper.supported) return error.SkipZigTest;
    var fake: FakeUsb = undefined;
    var usb = try fake.init(working_helper);
    usb.start(false);
    try advanceUntil(&usb, .connected);
    try fake.directory.dir.writeFile(std.testing.io, .{ .sub_path = "udc/port/state", .data = "not attached\n" });
    try advanceUntil(&usb, .lost);
    try std.testing.expectError(error.NotConnected, usb.send(.{ .keyboard = .{} }));
    usb.end();
    fake.directory.cleanup();

    // It dies when it is told to, however long this takes to connect.
    usb = try fake.init("#!/bin/sh\necho 'ready port 3 4'\nuntil [ -e \"$(dirname \"$0\")/die\" ]; do sleep 0.02; done\n");
    defer fake.directory.cleanup();
    usb.start(false);
    try advanceUntil(&usb, .connected);
    try fake.directory.dir.writeFile(std.testing.io, .{ .sub_path = "die", .data = "" });
    try advanceUntil(&usb, .lost);
    usb.end();
}

test "USB that can't be set up says why, for each way it can fail" {
    if (!kit.helper.supported) return error.SkipZigTest;
    for ([_][2][]const u8{
        .{ "#!/bin/sh\necho 'failed The USB port is in use.'\n", "The USB port is in use." },
    }) |case| {
        var fake: FakeUsb = undefined;
        var transport: Transport = .{ .device = .{ .usb = try fake.init(case[0]), .bluetooth = .{ .io = std.testing.io } } };
        defer fake.directory.cleanup();
        transport.start(.usb);
        try std.testing.expect(transport.isSettingUp());
        try advanceUntil(&transport.device.usb, .unavailable);
        try std.testing.expectEqualStrings(case[1], transport.reason());
        try std.testing.expect(!transport.isSettingUp());
        transport.end();
    }
}

test "USB waits for the password when sudo asks, and says so when sudo refuses after it" {
    if (!kit.helper.supported) return error.SkipZigTest;
    var fake: FakeUsb = undefined;
    var transport: Transport = .{ .device = .{ .usb = try fake.init("#!/bin/sh\nexit 1\n"), .bluetooth = .{ .io = std.testing.io } } };
    defer fake.directory.cleanup();
    transport.start(.usb);
    try advanceUntil(&transport.device.usb, .needs_password);
    try std.testing.expect(!transport.isSettingUp());
    try std.testing.expectEqual(null, transport.pollInterval());
    transport.startWithPassword();
    try advanceUntil(&transport.device.usb, .unavailable);
    try std.testing.expectEqualStrings("sudo refused the step.", transport.reason());
    transport.end();
}

test "a computer that takes no reports doesn't stop the app" {
    if (!kit.helper.supported) return error.SkipZigTest;
    const io = std.testing.io;
    // A pipe that nobody reads fills up, as the queue of a sleeping computer does.
    const ends = try std.Io.Threaded.pipe2(.{});
    const reader: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer reader.close(io);
    var usb: UsbGadget = .{ .io = io, .link = .connected };
    usb.keyboard_node = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer usb.closeNodes();
    const failure = for (0..100_000) |_| {
        usb.send(.{ .keyboard = .{} }) catch |err| break err;
    } else return error.NeverFull;
    try std.testing.expectEqual(error.Timeout, failure);
}

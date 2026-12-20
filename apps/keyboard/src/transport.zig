//! Transports: how reports reach the computer. The simulated one records every report for the
//! emulator and the tests. The USB gadget and Bluetooth LE ones are for the device: the USB
//! gadget is untested, and Bluetooth LE is planned and only reports its state.

const std = @import("std");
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

pub const State = enum {
    idle,
    /// Waiting for a cable, a pairing or a saved computer.
    waiting,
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
    connection: u32 = 0,
    computer: Computer = .{},
    /// The last reports, oldest first once the ring has wrapped.
    records: [capacity]Record = undefined,
    sent: usize = 0,

    pub fn start(self: *Simulated, kind: Kind) void {
        self.kind = kind;
        self.link = .waiting;
        self.waited_ms = 0;
        self.connection += 1;
        self.computer = .{};
        if (self.delay_ms == 0) self.link = .connected;
    }

    pub fn advance(self: *Simulated, elapsed_ms: u32) void {
        if (self.link != .waiting) return;
        self.waited_ms +|= elapsed_ms;
        if (self.waited_ms >= self.delay_ms) self.link = .connected;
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

/// The USB gadget: a boot keyboard on /dev/hidg0, and the mouse and media keys on /dev/hidg1,
/// set up through configfs. Untested: it needs root, the dwc2 controller in device mode and the
/// side switch on Slave, which turns off the internal hub with Ethernet and the other ports.
pub const UsbGadget = struct {
    const root = "/sys/kernel/config/usb_gadget/qubix-keyboard";
    const controllers = "/sys/class/udc";
    const check_ms = 250;

    io: std.Io,
    link: State = .idle,
    keyboard_node: ?std.Io.File = null,
    pointer_node: ?std.Io.File = null,
    controller: [64]u8 = undefined,
    controller_len: usize = 0,
    since_check_ms: u32 = 0,

    fn setting(self: *UsbGadget, comptime sub_path: []const u8, value: []const u8) !void {
        try std.Io.Dir.cwd().writeFile(self.io, .{ .sub_path = root ++ "/" ++ sub_path, .data = value });
    }

    fn folder(self: *UsbGadget, comptime sub_path: []const u8) !void {
        try std.Io.Dir.cwd().createDirPath(self.io, root ++ "/" ++ sub_path);
    }

    fn function(self: *UsbGadget, comptime name: []const u8, protocol: []const u8, length: []const u8, descriptor: []const u8) !void {
        try self.folder("functions/hid." ++ name);
        try self.setting("functions/hid." ++ name ++ "/protocol", protocol);
        try self.setting("functions/hid." ++ name ++ "/subclass", protocol);
        try self.setting("functions/hid." ++ name ++ "/report_length", length);
        try self.setting("functions/hid." ++ name ++ "/report_desc", descriptor);
        std.Io.Dir.cwd().symLink(self.io, root ++ "/functions/hid." ++ name, root ++ "/configs/c.1/hid." ++ name, .{}) catch |err| switch (err) {
            error.PathAlreadyExists => {},
            else => return err,
        };
    }

    /// The first USB device controller, such as the dwc2 one.
    fn findController(self: *UsbGadget) !void {
        var dir = try std.Io.Dir.cwd().openDir(self.io, controllers, .{ .iterate = true });
        defer dir.close(self.io);
        var entries = dir.iterate();
        const entry = try entries.next(self.io) orelse return error.NoController;
        if (entry.name.len > self.controller.len) return error.NameTooLong;
        @memcpy(self.controller[0..entry.name.len], entry.name);
        self.controller_len = entry.name.len;
    }

    /// The keyboard function is made first, so that it gets /dev/hidg0.
    fn setUp(self: *UsbGadget) !void {
        try self.findController();
        try self.folder("strings/0x409");
        try self.folder("configs/c.1/strings/0x409");
        try self.setting("idVendor", "0x1d6b"); // the Linux Foundation, for gadgets
        try self.setting("idProduct", "0x0104"); // a composite gadget
        try self.setting("bcdDevice", "0x0100");
        try self.setting("bcdUSB", "0x0200");
        try self.setting("strings/0x409/manufacturer", "Qubix");
        try self.setting("strings/0x409/product", "Qubix keyboard and mouse");
        try self.setting("strings/0x409/serialnumber", "qubix");
        try self.setting("configs/c.1/strings/0x409/configuration", "Keyboard and mouse");
        // Self-powered: the device has its own battery.
        try self.setting("configs/c.1/bmAttributes", "0xc0");
        try self.setting("configs/c.1/MaxPower", "100");
        try self.function("keyboard", "1", "8", hid.usb_keyboard_descriptor);
        try self.function("pointer", "0", "6", hid.usb_pointer_descriptor);
        try self.setting("UDC", self.controller[0..self.controller_len]);
    }

    /// The controller's state, such as "configured" once a computer has taken the gadget.
    fn controllerState(self: *UsbGadget, buffer: []u8) ?[]const u8 {
        var path: [160]u8 = undefined;
        const state_path = std.fmt.bufPrint(&path, "{s}/{s}/state", .{ controllers, self.controller[0..self.controller_len] }) catch return null;
        const text = std.Io.Dir.cwd().readFile(self.io, state_path, buffer) catch return null;
        return std.mem.trim(u8, text, " \n");
    }

    fn openNodes(self: *UsbGadget) !void {
        const cwd = std.Io.Dir.cwd();
        if (self.keyboard_node == null) self.keyboard_node = try cwd.openFile(self.io, "/dev/hidg0", .{ .mode = .write_only });
        if (self.pointer_node == null) self.pointer_node = try cwd.openFile(self.io, "/dev/hidg1", .{ .mode = .write_only });
    }

    fn closeNodes(self: *UsbGadget) void {
        if (self.keyboard_node) |node| node.close(self.io);
        if (self.pointer_node) |node| node.close(self.io);
        self.keyboard_node = null;
        self.pointer_node = null;
    }

    pub fn start(self: *UsbGadget) void {
        self.setUp() catch |err| {
            std.log.info("USB device mode is not available: {t}", .{err});
            self.link = .unavailable;
            return;
        };
        self.link = .waiting;
        self.since_check_ms = check_ms;
    }

    pub fn advance(self: *UsbGadget, elapsed_ms: u32) void {
        if (self.link != .waiting and self.link != .connected) return;
        self.since_check_ms +|= elapsed_ms;
        if (self.since_check_ms < check_ms) return;
        self.since_check_ms = 0;
        var buffer: [32]u8 = undefined;
        const is_configured = if (self.controllerState(&buffer)) |state| std.mem.eql(u8, state, "configured") else false;
        if (is_configured and self.link == .waiting) {
            self.openNodes() catch return;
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
        try node.writeStreamingAll(self.io, hid.encode(report, ids, &buffer));
    }

    /// Unbinds the gadget, so that the computer sees the keyboard unplugged.
    pub fn end(self: *UsbGadget) void {
        self.closeNodes();
        if (self.link != .unavailable) self.setting("UDC", "\n") catch {};
        self.link = .idle;
    }
};

/// Bluetooth LE: HID over GATT with the report map in hid.zig. Planned: it only keeps its state
/// and says that it isn't available yet.
pub const BluetoothLe = struct {
    link: State = .idle,

    pub fn start(self: *BluetoothLe) void {
        self.link = .unavailable;
    }

    pub fn end(self: *BluetoothLe) void {
        self.link = .idle;
    }
};

/// The transports of the device, one at a time.
pub const Device = struct {
    kind: Kind = .usb,
    usb: UsbGadget,
    bluetooth: BluetoothLe = .{},
};

pub const Transport = union(enum) {
    simulated: Simulated,
    device: Device,

    pub fn start(self: *Transport, kind: Kind) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.start(kind),
            .device => |*device| {
                device.kind = kind;
                switch (kind) {
                    .usb => device.usb.start(),
                    .bluetooth => device.bluetooth.start(),
                }
            },
        }
    }

    pub fn advance(self: *Transport, elapsed_ms: u32) void {
        switch (self.*) {
            .simulated => |*simulated| simulated.advance(elapsed_ms),
            .device => |*device| if (device.kind == .usb) device.usb.advance(elapsed_ms),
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

    /// How often the transport needs time to pass, or never.
    pub fn pollInterval(self: *const Transport) ?u32 {
        return switch (self.state()) {
            .waiting => 100,
            .connected => if (self.* == .device) UsbGadget.check_ms else null,
            .idle, .lost, .unavailable => null,
        };
    }

    pub fn send(self: *Transport, report: hid.Report, at_ms: u64) !void {
        switch (self.*) {
            .simulated => |*simulated| try simulated.send(report, at_ms),
            .device => |*device| switch (device.kind) {
                .usb => try device.usb.send(report),
                .bluetooth => return error.NotConnected,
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

    /// The name that a newly paired computer gives.
    pub fn peerName(self: *const Transport) []const u8 {
        return switch (self.*) {
            .simulated => |*simulated| simulated.peer,
            .device => "Computer",
        };
    }
};

test "the simulated computer answers after its delay" {
    var simulated: Simulated = .{ .delay_ms = 300 };
    simulated.start(.bluetooth);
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

test "Bluetooth LE is planned and says so" {
    var transport: Transport = .{ .device = .{ .usb = .{ .io = std.testing.io } } };
    transport.start(.bluetooth);
    try std.testing.expectEqual(State.unavailable, transport.state());
    try std.testing.expectError(error.NotConnected, transport.send(.{ .keyboard = .{} }, 0));
    transport.end();
    try std.testing.expectEqual(State.idle, transport.state());
}

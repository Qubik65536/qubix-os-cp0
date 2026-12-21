//! Transports: how reports reach the computer. The simulated one records every report for the
//! emulator and the tests. The USB gadget and Bluetooth LE ones are for the device: the USB
//! gadget is untested, and Bluetooth LE is planned and only reports its state.

const std = @import("std");
const builtin = @import("builtin");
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

/// The USB gadget: a boot keyboard, and the mouse and media keys on a second device, set up
/// through configfs when a session starts and taken away when it ends. Untested: it needs root, the dwc2 controller in device mode and the
/// side switch on Slave, which turns off the internal hub with Ethernet and the other ports.
pub const UsbGadget = struct {
    const check_ms = 250;
    /// The computer asks for reports every few milliseconds. One that takes none for this long
    /// is asleep or gone, and an app that waited for it would stand still.
    const write_timeout_ms = 500;
    const function_names = [_][]const u8{ "keyboard", "pointer" };

    io: std.Io,
    /// The folder of this gadget in configfs, the folder of the controllers, and the start of
    /// the names of the devices that take reports. The tests put a folder of their own here.
    root: []const u8 = "/sys/kernel/config/usb_gadget/qubix-keyboard",
    controllers: []const u8 = "/sys/class/udc",
    nodes: []const u8 = "/dev/hidg",
    /// Why it is unavailable, for the screen.
    reason: []const u8 = "",
    link: State = .idle,
    keyboard_node: ?std.Io.File = null,
    pointer_node: ?std.Io.File = null,
    controller: [64]u8 = undefined,
    controller_len: usize = 0,
    since_check_ms: u32 = 0,

    fn pathOf(self: *const UsbGadget, buffer: []u8, comptime format: []const u8, arguments: anytype) ![]const u8 {
        return std.fmt.bufPrint(buffer, "{s}/" ++ format, .{self.root} ++ arguments) catch error.NameTooLong;
    }

    fn setting(self: *UsbGadget, sub_path: []const u8, value: []const u8) !void {
        var buffer: [512]u8 = undefined;
        try std.Io.Dir.cwd().writeFile(self.io, .{ .sub_path = try self.pathOf(&buffer, "{s}", .{sub_path}), .data = value });
    }

    fn folder(self: *UsbGadget, sub_path: []const u8) !void {
        var buffer: [512]u8 = undefined;
        try std.Io.Dir.cwd().createDirPath(self.io, try self.pathOf(&buffer, "{s}", .{sub_path}));
    }

    fn removeFolder(self: *UsbGadget, sub_path: []const u8) void {
        var buffer: [512]u8 = undefined;
        std.Io.Dir.cwd().deleteDir(self.io, self.pathOf(&buffer, "{s}", .{sub_path}) catch return) catch {};
    }

    /// Takes the gadget apart, in the order that configfs asks for. The functions of a gadget
    /// that is left standing are busy, so the next session couldn't set them up. What isn't
    /// there is skipped: after a crash or a failed set up only some of it is.
    fn takeDown(self: *UsbGadget) void {
        var buffer: [512]u8 = undefined;
        const cwd = std.Io.Dir.cwd();
        cwd.access(self.io, self.root, .{}) catch return;
        self.setting("UDC", "\n") catch {};
        for (function_names) |name| {
            cwd.deleteFile(self.io, self.pathOf(&buffer, "configs/c.1/hid.{s}", .{name}) catch return) catch {};
        }
        for ([_][]const u8{ "configs/c.1/strings/0x409", "configs/c.1", "functions/hid.keyboard", "functions/hid.pointer", "strings/0x409" }) |sub_path| {
            self.removeFolder(sub_path);
        }
        cwd.deleteDir(self.io, self.root) catch {};
    }

    fn function(self: *UsbGadget, comptime name: []const u8, protocol: []const u8, length: []const u8, descriptor: []const u8) !void {
        try self.folder("functions/hid." ++ name);
        try self.setting("functions/hid." ++ name ++ "/protocol", protocol);
        try self.setting("functions/hid." ++ name ++ "/subclass", protocol);
        try self.setting("functions/hid." ++ name ++ "/report_length", length);
        try self.setting("functions/hid." ++ name ++ "/report_desc", descriptor);
        var target: [512]u8 = undefined;
        var link: [512]u8 = undefined;
        try std.Io.Dir.cwd().symLink(
            self.io,
            try self.pathOf(&target, "functions/hid.{s}", .{name}),
            try self.pathOf(&link, "configs/c.1/hid.{s}", .{name}),
            .{},
        );
    }

    /// The first USB device controller, such as the dwc2 one.
    fn findController(self: *UsbGadget) !void {
        var dir = try std.Io.Dir.cwd().openDir(self.io, self.controllers, .{ .iterate = true });
        defer dir.close(self.io);
        var entries = dir.iterate();
        const entry = try entries.next(self.io) orelse return error.NoController;
        if (entry.name.len > self.controller.len) return error.NameTooLong;
        @memcpy(self.controller[0..entry.name.len], entry.name);
        self.controller_len = entry.name.len;
    }

    fn setUp(self: *UsbGadget) !void {
        try self.findController();
        // The kernel makes this folder when its gadget module is loaded.
        const parent = std.fs.path.dirnamePosix(self.root) orelse return error.NoGadgets;
        std.Io.Dir.cwd().access(self.io, parent, .{}) catch return error.NoGadgets;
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
        const state_path = std.fmt.bufPrint(&path, "{s}/{s}/state", .{ self.controllers, self.controller[0..self.controller_len] }) catch return null;
        const text = std.Io.Dir.cwd().readFile(self.io, state_path, buffer) catch return null;
        return std.mem.trim(u8, text, " \n");
    }

    /// The device that takes the reports of a function. The kernel numbers them in turn over all
    /// gadgets, so the function says which one is its own.
    fn openNode(self: *UsbGadget, name: []const u8) !std.Io.File {
        var path_buffer: [512]u8 = undefined;
        var buffer: [32]u8 = undefined;
        const cwd = std.Io.Dir.cwd();
        const text = try cwd.readFile(self.io, try self.pathOf(&path_buffer, "functions/hid.{s}/dev", .{name}), &buffer);
        var numbers = std.mem.splitScalar(u8, std.mem.trim(u8, text, " \n"), ':');
        _ = numbers.first(); // the driver's number, the same for all
        const minor = try std.fmt.parseInt(u32, numbers.rest(), 10);
        const path = std.fmt.bufPrint(&path_buffer, "{s}{d}", .{ self.nodes, minor }) catch return error.NameTooLong;
        return cwd.openFile(self.io, path, .{ .mode = .write_only });
    }

    fn openNodes(self: *UsbGadget) !void {
        if (self.keyboard_node == null) self.keyboard_node = try self.openNode("keyboard");
        if (self.pointer_node == null) self.pointer_node = try self.openNode("pointer");
    }

    fn closeNodes(self: *UsbGadget) void {
        if (self.keyboard_node) |node| node.close(self.io);
        if (self.pointer_node) |node| node.close(self.io);
        self.keyboard_node = null;
        self.pointer_node = null;
    }

    fn reasonFor(err: anyerror) []const u8 {
        return switch (err) {
            error.AccessDenied, error.PermissionDenied => "Needs root",
            error.FileNotFound, error.NoController => "No USB device port",
            error.NoGadgets => "No USB gadget driver",
            error.DeviceBusy => "USB port in use",
            else => "Not available",
        };
    }

    pub fn start(self: *UsbGadget) void {
        // What a session left that never ended, such as after a crash.
        self.takeDown();
        self.setUp() catch |err| {
            std.log.info("USB device mode is not available: {t}", .{err});
            self.takeDown();
            self.reason = reasonFor(err);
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
        // A report goes out whole or not at all.
        const result = try self.io.operateTimeout(.{ .file_write_streaming = .{
            .file = node,
            .data = &.{hid.encode(report, ids, &buffer)},
        } }, .{ .duration = .{ .raw = .fromMilliseconds(write_timeout_ms), .clock = .awake } });
        _ = try result.file_write_streaming;
    }

    /// Takes the gadget away, so that the computer sees the keyboard unplugged.
    pub fn end(self: *UsbGadget) void {
        self.closeNodes();
        if (self.link != .idle and self.link != .unavailable) self.takeDown();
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

    /// Why the transport is unavailable, short enough for the line above the list.
    pub fn reason(self: *const Transport) []const u8 {
        return switch (self.*) {
            .simulated => "Not available",
            .device => |*device| switch (device.kind) {
                .usb => device.usb.reason,
                .bluetooth => "Not built yet",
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

/// Folders that stand in for the kernel's, with one controller that a computer has taken.
const FakeUsb = struct {
    directory: std.testing.TmpDir,
    root: [1024]u8 = undefined,
    controllers: [1024]u8 = undefined,
    nodes: [1024]u8 = undefined,

    fn init(self: *FakeUsb) !UsbGadget {
        const io = std.testing.io;
        self.directory = std.testing.tmpDir(.{});
        const dir = self.directory.dir;
        try dir.createDirPath(io, "gadgets/qubix/functions/hid.keyboard");
        try dir.createDirPath(io, "gadgets/qubix/functions/hid.pointer");
        try dir.createDirPath(io, "udc/port");
        try dir.writeFile(io, .{ .sub_path = "udc/port/state", .data = "configured\n" });
        // Another gadget has the first devices.
        try dir.writeFile(io, .{ .sub_path = "gadgets/qubix/functions/hid.keyboard/dev", .data = "236:3\n" });
        try dir.writeFile(io, .{ .sub_path = "gadgets/qubix/functions/hid.pointer/dev", .data = "236:4\n" });
        try dir.writeFile(io, .{ .sub_path = "hidg3", .data = "" });
        try dir.writeFile(io, .{ .sub_path = "hidg4", .data = "" });
        var here: [900]u8 = undefined;
        const path = here[0..try dir.realPathFile(io, ".", &here)];
        return .{
            .io = io,
            .root = try std.fmt.bufPrint(&self.root, "{s}/gadgets/qubix", .{path}),
            .controllers = try std.fmt.bufPrint(&self.controllers, "{s}/udc", .{path}),
            .nodes = try std.fmt.bufPrint(&self.nodes, "{s}/hidg", .{path}),
        };
    }

    fn linkCount(self: *FakeUsb) usize {
        var count: usize = 0;
        var target: [1024]u8 = undefined;
        for ([_][]const u8{ "gadgets/qubix/configs/c.1/hid.keyboard", "gadgets/qubix/configs/c.1/hid.pointer" }) |link| {
            count += @intFromBool(if (self.directory.dir.readLink(std.testing.io, link, &target)) |_| true else |_| false);
        }
        return count;
    }
};

test "a USB session writes to the devices of its own functions, and leaves nothing linked" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var fake: FakeUsb = undefined;
    var usb = try fake.init();
    defer fake.directory.cleanup();
    // The second session needs what the first took apart.
    for (0..2) |_| {
        usb.start();
        try std.testing.expectEqual(State.waiting, usb.link);
        try std.testing.expectEqual(2, fake.linkCount());
        usb.advance(UsbGadget.check_ms);
        try std.testing.expectEqual(State.connected, usb.link);
        try usb.send(.{ .keyboard = .{ .keys = .{ 4, 0, 0, 0, 0, 0 } } });
        usb.end();
        try std.testing.expectEqual(0, fake.linkCount());
    }
    var buffer: [32]u8 = undefined;
    const sent = try fake.directory.dir.readFile(std.testing.io, "hidg3", &buffer);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 4, 0, 0, 0, 0, 0 }, sent);
}

test "a USB set up that fails is taken apart and says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var fake: FakeUsb = undefined;
    var usb = try fake.init();
    defer fake.directory.cleanup();
    // A folder where the mouse's setting goes, so that only the keyboard is linked.
    try fake.directory.dir.createDirPath(io, "gadgets/qubix/functions/hid.pointer/protocol/busy");
    var transport: Transport = .{ .device = .{ .usb = usb } };
    transport.start(.usb);
    try std.testing.expectEqual(State.unavailable, transport.state());
    try std.testing.expectEqualStrings("Not available", transport.reason());
    try std.testing.expectEqual(0, fake.linkCount());
    usb.controllers = "/nowhere";
    usb.start();
    try std.testing.expectEqualStrings("No USB device port", usb.reason);
    try std.testing.expectEqualStrings("Needs root", UsbGadget.reasonFor(error.AccessDenied));
}

test "a computer that takes no reports doesn't stop the app" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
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

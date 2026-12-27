//! The USB gadget: what makes a computer see the device as a keyboard, a mouse and media keys.
//! It is set up through configfs, a file system of the kernel, by a helper that runs as root
//! (kit/helper.zig) and takes it away when the app has gone.
//!
//! The device has one USB device controller, and only one gadget can be bound to it. ADB has a
//! gadget there already, so our functions join that one: unbind it, link them into its
//! configuration, bind it again. The computer sees it unplugged for a moment, and ADB with it.
//! At the end only our links and functions go, and the gadget is bound as it was. Its other
//! functions, and the program behind them, aren't touched. Without another gadget we make one.
//!
//! A step can fail half way, and another program may bind the gadget between two steps. So each
//! change is tried again as a whole, and the way back works from what is there, not from what
//! was done. A helper that was killed leaves the rest to the next one, which looks first.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const hid = @import("hid.zig");

pub const step_name = "usb";
/// A gadget of our own, when no other has the controller.
const own_gadget = "qubix-keyboard";
const own_config = "c.1";

const Function = struct {
    /// In configfs. Only ours start like this, so what an ended helper left is known by it.
    name: []const u8,
    protocol: []const u8,
    subclass: []const u8,
    report_length: []const u8,
    descriptor: []const u8,
};

const functions = [_]Function{
    // A boot keyboard, which the firmware of a computer knows too.
    .{ .name = "hid.qubix-keyboard", .protocol = "1", .subclass = "1", .report_length = "8", .descriptor = hid.usb_keyboard_descriptor },
    .{ .name = "hid.qubix-pointer", .protocol = "0", .subclass = "0", .report_length = "6", .descriptor = hid.usb_pointer_descriptor },
};

/// How often a change is tried again. ADB's daemon may need a moment after an unbind before
/// its function can be bound again.
const join_attempts = 20;
const return_attempts = 60;
const attempt_ms = 100;
/// How long the driver may take to load. It takes less than a second.
const driver_ms = 10_000;
/// How long the gadget stays unbound between two binds. A computer has to see the unplugging, and
/// ADB's daemon has to finish with the endpoints it had.
const unplugged_ms = 500;
/// How long the gadget may be unbound before we bind it. The device's own service starts ADB's
/// daemon over once a computer has configured the gadget, which unbinds it and binds it again.
const others_bind_ms = 3000;
/// How long a computer that had the gadget may take to configure it again.
const return_ms = 10_000;
/// How long the one more unplugging takes, when it doesn't.
const replug_ms = 1000;
/// How long the gadget has to stay configured to count as back: longer than that service takes.
const settle_ms = 6000;
/// The longest that all of this is watched, whatever happens.
const watch_ms = 45_000;

const Path = [256]u8;

fn join(buffer: *Path, parts: []const []const u8) error{NameTooLong}![]const u8 {
    var length: usize = 0;
    for (parts, 0..) |part, index| {
        const gap = @intFromBool(index > 0);
        if (length + gap + part.len > buffer.len) return error.NameTooLong;
        if (gap == 1) buffer[length] = '/';
        @memcpy(buffer[length + gap ..][0..part.len], part);
        length += gap + part.len;
    }
    return buffer[0..length];
}

/// A name kept in place, such as the controller's.
const Name = struct {
    buffer: [64]u8 = undefined,
    length: usize = 0,

    fn set(self: *Name, name: []const u8) !void {
        if (name.len > self.buffer.len) return error.NameTooLong;
        @memcpy(self.buffer[0..name.len], name);
        self.length = name.len;
    }

    fn slice(self: *const Name) []const u8 {
        return self.buffer[0..self.length];
    }
};

/// The files of the kernel.
pub const KernelFiles = struct {
    io: std.Io,
    /// Says whether the app still runs. Without one no driver is loaded.
    keeper: ?*kit.helper.Keeper = null,
    /// The program that loads a driver. Tests name another one.
    modprobe: []const u8 = "/usr/sbin/modprobe",

    fn exists(self: *KernelFiles, path: []const u8) bool {
        std.Io.Dir.cwd().access(self.io, path, .{}) catch return false;
        return true;
    }

    fn makeFolder(self: *KernelFiles, path: []const u8) !void {
        std.Io.Dir.cwd().createDir(self.io, path, .default_dir) catch |err| if (err != error.PathAlreadyExists) return err;
    }

    fn removeFolder(self: *KernelFiles, path: []const u8) !void {
        try std.Io.Dir.cwd().deleteDir(self.io, path);
    }

    /// Writes a value in one go, as the kernel takes it. It never makes a file.
    fn write(self: *KernelFiles, path: []const u8, value: []const u8) !void {
        const file = try std.Io.Dir.cwd().openFile(self.io, path, .{ .mode = .write_only });
        defer file.close(self.io);
        try file.writeStreamingAll(self.io, value);
    }

    fn read(self: *KernelFiles, path: []const u8, buffer: []u8) ![]const u8 {
        return std.mem.trim(u8, try std.Io.Dir.cwd().readFile(self.io, path, buffer), " \n");
    }

    fn link(self: *KernelFiles, target: []const u8, path: []const u8) !void {
        try std.Io.Dir.cwd().symLink(self.io, target, path, .{});
    }

    fn unlink(self: *KernelFiles, path: []const u8) !void {
        try std.Io.Dir.cwd().deleteFile(self.io, path);
    }

    /// The folder or link at a place in a folder, or null past the last.
    fn entry(self: *KernelFiles, path: []const u8, index: usize, name: *Name) !bool {
        var folder = try std.Io.Dir.cwd().openDir(self.io, path, .{ .iterate = true });
        defer folder.close(self.io);
        var entries = folder.iterate();
        var at: usize = 0;
        while (try entries.next(self.io)) |found| {
            // Files are settings, such as those of a gadget.
            if (found.kind == .file) continue;
            if (at == index) {
                try name.set(found.name);
                return true;
            }
            at += 1;
        }
        return false;
    }

    fn pause(self: *KernelFiles, ms: u32) void {
        self.io.sleep(.fromMilliseconds(ms), .awake) catch {};
    }

    /// Loads the part of the kernel that has gadgets, on a system where nothing did yet.
    /// Nothing else has been changed by then, so it is no harm to give up: when it takes too long, or when the app has gone meanwhile.
    fn loadDriver(self: *KernelFiles) !void {
        const keeper = self.keeper orelse return;
        var said: [256]u8 = undefined;
        var job: kit.Job = .init(self.io, &said);
        defer job.cancel();
        _ = job.start(&.{ self.modprobe, "libcomposite" }, driver_ms);
        while (!job.finished()) if (!keeper.wait(attempt_ms / 2)) return error.AppLeft;
        if (!keeper.wait(0)) return error.AppLeft;
        if (job.outcome != .exited or job.code != 0) std.log.info("usb: modprobe: {t}, {s}", .{ job.outcome, job.reason() });
        if (job.outcome == .timed_out) return error.NoAnswer;
    }

    fn giveTo(self: *KernelFiles, path: []const u8, uid: std.posix.uid_t) !void {
        _ = self;
        try kit.helper.giveTo(path, uid);
    }
};

/// Sets the gadget up and takes it apart, on the kernel's files or on those of the tests.
pub fn Gadget(comptime Files: type) type {
    return struct {
        const Self = @This();

        files: *Files,
        gadgets: []const u8 = "/sys/kernel/config/usb_gadget",
        controllers: []const u8 = "/sys/class/udc",
        nodes: []const u8 = "/dev/hidg",
        controller: Name = .{},
        /// The gadget that has our functions, and its configuration.
        gadget: Name = .{},
        config: Name = .{},
        /// A computer had configured the gadget before we changed it, so it should again after.
        was_configured: bool = false,
        /// How long it has been unbound, not configured, and configured without a break.
        unbound_ms: u32 = 0,
        missing_ms: u32 = 0,
        steady_ms: u32 = 0,
        has_replugged: bool = false,

        /// Whether our functions joined the gadget of another program.
        pub fn isShared(self: *const Self) bool {
            return !std.mem.eql(u8, self.gadget.slice(), own_gadget);
        }

        /// The first USB device controller, such as the dwc2 one.
        fn findController(self: *Self) !void {
            const found = self.files.entry(self.controllers, 0, &self.controller) catch |err| return if (err == error.FileNotFound) error.NoController else err;
            if (!found) return error.NoController;
        }

        /// The controller that a gadget is bound to, or "".
        fn boundTo(self: *Self, gadget: []const u8, buffer: *[64]u8) ![]const u8 {
            var path: Path = undefined;
            return self.files.read(try join(&path, &.{ self.gadgets, gadget, "UDC" }), buffer);
        }

        fn controllerFile(self: *Self, buffer: *Path, name: []const u8) ![]const u8 {
            return join(buffer, &.{ self.controllers, self.controller.slice(), name });
        }

        /// Whether a computer has taken the gadget.
        fn isConfigured(self: *Self) bool {
            var path: Path = undefined;
            var buffer: [64]u8 = undefined;
            const state = self.files.read(self.controllerFile(&path, "state") catch return false, &buffer) catch return false;
            return std.mem.eql(u8, state, "configured");
        }

        fn isBound(self: *Self) bool {
            var buffer: [64]u8 = undefined;
            const name = self.boundTo(self.gadget.slice(), &buffer) catch return false;
            return name.len > 0;
        }

        /// Finds the gadget that has the controller.
        fn findHolder(self: *Self) !bool {
            var index: usize = 0;
            while (try self.files.entry(self.gadgets, index, &self.gadget)) : (index += 1) {
                var buffer: [64]u8 = undefined;
                const name = self.boundTo(self.gadget.slice(), &buffer) catch continue;
                if (std.mem.eql(u8, name, self.controller.slice())) return true;
            }
            return false;
        }

        /// A place in the gadget.
        fn placeOf(self: *Self, buffer: *Path, parts: []const []const u8) ![]const u8 {
            var all: [8][]const u8 = undefined;
            all[0] = self.gadgets;
            all[1] = self.gadget.slice();
            @memcpy(all[2..][0..parts.len], parts);
            return join(buffer, all[0 .. 2 + parts.len]);
        }

        fn folderOf(self: *Self, buffer: *Path, function: Function) ![]const u8 {
            return self.placeOf(buffer, &.{ "functions", function.name });
        }

        fn linkOf(self: *Self, buffer: *Path, function: Function) ![]const u8 {
            return self.placeOf(buffer, &.{ "configs", self.config.slice(), function.name });
        }

        fn setting(self: *Self, parts: []const []const u8, value: []const u8) !void {
            var path: Path = undefined;
            try self.files.write(try self.placeOf(&path, parts), value);
        }

        fn folder(self: *Self, parts: []const []const u8) !void {
            var path: Path = undefined;
            try self.files.makeFolder(try self.placeOf(&path, parts));
        }

        fn unbind(self: *Self) void {
            if (!self.isBound()) return;
            self.setting(&.{"UDC"}, "\n") catch return;
            self.files.pause(unplugged_ms);
        }

        fn bind(self: *Self) !void {
            if (!self.isBound()) try self.setting(&.{"UDC"}, self.controller.slice());
        }

        /// Makes our functions. Until they are linked no computer sees them, so a gadget that
        /// is bound stays so.
        fn makeFunctions(self: *Self) !void {
            for (functions) |function| {
                try self.folder(&.{ "functions", function.name });
                try self.setting(&.{ "functions", function.name, "protocol" }, function.protocol);
                try self.setting(&.{ "functions", function.name, "subclass" }, function.subclass);
                try self.setting(&.{ "functions", function.name, "report_length" }, function.report_length);
                try self.setting(&.{ "functions", function.name, "report_desc" }, function.descriptor);
                // The keyboard's lights then come with the setup requests, not through an
                // endpoint that fills up because nothing here reads it. Old kernels lack this.
                self.setting(&.{ "functions", function.name, "no_out_endpoint" }, "1") catch {};
            }
        }

        fn linkFunctions(self: *Self) !void {
            for (functions) |function| {
                var target: Path = undefined;
                var path: Path = undefined;
                const link = try self.linkOf(&path, function);
                self.files.link(try self.folderOf(&target, function), link) catch |err| if (err != error.PathAlreadyExists) return err;
            }
        }

        /// Links our functions and binds the gadget. Again from the start when a step fails, as
        /// when another program bound the gadget in between, which refuses the links.
        fn plugIn(self: *Self) !void {
            var attempt: usize = 0;
            while (true) : (attempt += 1) {
                self.unbind();
                const failure = failure: {
                    self.linkFunctions() catch |err| break :failure err;
                    self.bind() catch |err| break :failure err;
                    return;
                };
                if (attempt == join_attempts) return failure;
                self.files.pause(attempt_ms);
            }
        }

        fn makeOwn(self: *Self) !void {
            try self.gadget.set(own_gadget);
            try self.config.set(own_config);
            try self.folder(&.{});
            try self.setting(&.{"idVendor"}, "0x1d6b"); // the Linux Foundation, for gadgets
            try self.setting(&.{"idProduct"}, "0x0104"); // a composite gadget
            try self.setting(&.{"bcdDevice"}, "0x0100");
            try self.setting(&.{"bcdUSB"}, "0x0200");
            try self.folder(&.{ "strings", "0x409" });
            try self.setting(&.{ "strings", "0x409", "manufacturer" }, "Qubix");
            try self.setting(&.{ "strings", "0x409", "product" }, "Qubix Keyboard and Mouse");
            try self.setting(&.{ "strings", "0x409", "serialnumber" }, "qubix");
            try self.folder(&.{ "configs", own_config });
            // Self-powered: the device has its own battery.
            try self.setting(&.{ "configs", own_config, "bmAttributes" }, "0xc0");
            try self.setting(&.{ "configs", own_config, "MaxPower" }, "100");
            try self.folder(&.{ "configs", own_config, "strings", "0x409" });
            try self.setting(&.{ "configs", own_config, "strings", "0x409", "configuration" }, "Keyboard and Mouse");
        }

        fn findConfig(self: *Self) !void {
            var path: Path = undefined;
            if (!try self.files.entry(try self.placeOf(&path, &.{"configs"}), 0, &self.config)) return error.NoConfiguration;
        }

        /// Whether the gadget has a function of ours.
        fn hasOurs(self: *Self) bool {
            for (functions) |function| {
                var path: Path = undefined;
                if (self.files.exists(self.folderOf(&path, function) catch return false)) return true;
            }
            return false;
        }

        fn hasLinks(self: *Self) bool {
            for (functions) |function| {
                var path: Path = undefined;
                if (self.files.exists(self.linkOf(&path, function) catch return false)) return true;
            }
            return false;
        }

        /// Takes our functions away and leaves the gadget of another program bound; a gadget of
        /// our own goes. It starts from what is there, so it also ends what failed half way.
        pub fn takeDown(self: *Self) void {
            const shared = self.isShared();
            var attempt: usize = 0;
            while (attempt < return_attempts) : (attempt += 1) {
                if (attempt > 0) self.files.pause(attempt_ms);
                // A link goes only from a gadget that isn't bound.
                if (self.hasLinks()) {
                    self.unbind();
                    for (functions) |function| {
                        var path: Path = undefined;
                        self.files.unlink(self.linkOf(&path, function) catch continue) catch {};
                    }
                    if (self.hasLinks()) continue;
                }
                if (!shared) break;
                self.bind() catch continue;
                self.awaitReturn();
                break;
            } else std.log.info("usb: the gadget {s} could not be bound again", .{self.gadget.slice()});
            for (functions) |function| {
                var path: Path = undefined;
                self.remove(self.folderOf(&path, function) catch continue);
            }
            if (shared) return;
            for ([_][]const []const u8{
                &.{ "configs", own_config, "strings", "0x409" },
                &.{ "configs", own_config },
                &.{ "strings", "0x409" },
                &.{},
            }) |parts| {
                var path: Path = undefined;
                self.remove(self.placeOf(&path, parts) catch continue);
            }
        }

        /// Unplugs the bound gadget and plugs it in again, without the cable. The controller does
        /// it, so the programs behind the functions keep them.
        fn replug(self: *Self) void {
            var path: Path = undefined;
            const switch_path = self.controllerFile(&path, "soft_connect") catch return;
            std.log.info("usb: no computer has configured {s}, plugging it in once more", .{self.gadget.slice()});
            self.files.write(switch_path, "disconnect") catch |err| std.log.info("usb: disconnect: {t}", .{err});
            self.files.pause(replug_ms);
            // Without this it would stay unplugged.
            for (0..10) |_| {
                self.files.write(switch_path, "connect") catch {
                    self.files.pause(attempt_ms);
                    continue;
                };
                return;
            }
            std.log.info("usb: {s} couldn't be connected again", .{self.gadget.slice()});
        }

        /// Looks after the gadget, given the time since the last look. One that stays unbound is
        /// bound again: the kernel unbinds it when the program behind one of its functions, such
        /// as ADB's daemon, starts over. One that a computer had and doesn't take back is
        /// plugged in once more.
        pub fn tend(self: *Self, elapsed_ms: u32) void {
            if (self.isBound()) self.unbound_ms = 0 else {
                self.unbound_ms +|= elapsed_ms;
                if (self.unbound_ms >= others_bind_ms) {
                    self.unbound_ms = 0;
                    self.bind() catch {};
                }
            }
            if (self.isConfigured()) {
                self.missing_ms = 0;
                self.steady_ms +|= elapsed_ms;
                return;
            }
            self.steady_ms = 0;
            self.missing_ms +|= elapsed_ms;
            if (!self.was_configured or self.has_replugged or self.missing_ms < return_ms) return;
            self.has_replugged = true;
            self.missing_ms = 0;
            self.replug();
        }

        /// The gadget has just been bound: its times start over.
        fn startTending(self: *Self) void {
            self.unbound_ms = 0;
            self.missing_ms = 0;
            self.steady_ms = 0;
            self.has_replugged = false;
        }

        /// Sees to it that the computer which had the gadget has it again. If it still doesn't
        /// after one more plugging in, the gadget stays bound and the log says so. ADB's daemon
        /// is never restarted here: the device's own service does that.
        fn awaitReturn(self: *Self) void {
            self.startTending();
            for (0..watch_ms / attempt_ms) |_| {
                if (self.steady_ms >= settle_ms) return;
                // Without a computer there is nobody to wait for, only the daemon.
                if (!self.was_configured and self.missing_ms >= settle_ms) return;
                if (self.has_replugged and self.missing_ms >= return_ms) break;
                self.files.pause(attempt_ms);
                self.tend(attempt_ms);
            }
            std.log.info("usb: {s} is bound, but no computer keeps it: plug the cable in again", .{self.gadget.slice()});
        }

        /// Removes a folder. One that is just let go of can be busy for a moment.
        fn remove(self: *Self, path: []const u8) void {
            for (0..10) |_| {
                if (!self.files.exists(path)) return;
                self.files.removeFolder(path) catch {
                    self.files.pause(attempt_ms / 2);
                    continue;
                };
                return;
            }
            std.log.info("usb: {s} stays", .{path});
        }

        /// Ends what a helper left that was killed: its functions, and a gadget it had unbound.
        fn repair(self: *Self) !void {
            var index: usize = 0;
            while (try self.files.entry(self.gadgets, index, &self.gadget)) : (index += 1) {
                if (!self.hasOurs() and self.isShared()) continue;
                if (self.isShared()) self.findConfig() catch continue else try self.config.set(own_config);
                std.log.info("usb: ends what an earlier session left in {s}", .{self.gadget.slice()});
                // What a crash left may be unbound by now, so nobody knows any more.
                self.was_configured = true;
                self.takeDown();
                // Without our own gadget the others move up.
                if (!self.isShared()) index -|= 1;
            }
        }

        /// Puts everything back after a crash.
        pub fn recover(self: *Self) !void {
            try self.findController();
            try self.repair();
        }

        /// Sets the gadget up. After an error `takeDown` puts everything back.
        pub fn setUp(self: *Self) !void {
            self.gadget.length = 0;
            try self.findController();
            if (!self.files.exists(self.gadgets)) try self.files.loadDriver();
            if (!self.files.exists(self.gadgets)) return error.NoGadgets;
            try self.repair();
            self.was_configured = self.isConfigured();
            if (try self.findHolder()) try self.findConfig() else try self.makeOwn();
            try self.makeFunctions();
            try self.plugIn();
            self.startTending();
        }

        /// The number of the device, such as 3 for /dev/hidg3, that takes the reports of a
        /// function. The kernel counts them over all gadgets.
        pub fn nodeNumber(self: *Self, index: usize) !u32 {
            var path: Path = undefined;
            var buffer: [32]u8 = undefined;
            const text = try self.files.read(try self.placeOf(&path, &.{ "functions", functions[index].name, "dev" }), &buffer);
            const colon = std.mem.indexOfScalar(u8, text, ':') orelse return error.InvalidCharacter;
            return std.fmt.parseInt(u32, text[colon + 1 ..], 10);
        }

        /// Gives the devices to the user of the app, who may then write reports and nobody
        /// else. They are new, and root's, each time a gadget is bound.
        pub fn giveNodes(self: *Self, uid: std.posix.uid_t) void {
            for (0..functions.len) |index| {
                var path: [64]u8 = undefined;
                const number = self.nodeNumber(index) catch continue;
                self.files.giveTo(std.fmt.bufPrint(&path, "{s}{d}", .{ self.nodes, number }) catch continue, uid) catch {};
            }
        }
    };
}

/// Why USB can't be used, for the line above the list of computers.
pub fn reasonFor(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "This needs root.",
        error.NoController => "No USB Device Port",
        error.NoGadgets => "No USB Gadget Driver",
        error.NoAnswer => "The USB driver doesn't answer.",
        error.DeviceBusy, error.InUse => "The USB port is in use.",
        else => "USB setup failed.",
    };
}

const lock_path = "/run/qubix-usb.lock";

/// After a crash of the step: puts ADB's gadget back as it was.
pub fn recover(keeper: *kit.helper.Keeper) void {
    var files: KernelFiles = .{ .io = keeper.io };
    var gadget: Gadget(KernelFiles) = .{ .files = &files };
    // A step of another session does the same before it starts.
    const lock = keeper.lock(lock_path, 0) catch return;
    defer lock.close(keeper.io);
    gadget.recover() catch |err| std.log.info("usb: {t}, the next session tries again", .{err});
}

/// The step of the helper: keeps the gadget while the app runs.
pub fn keep(keeper: *kit.helper.Keeper) void {
    const look_ms = 500;
    var files: KernelFiles = .{ .io = keeper.io };
    var gadget: Gadget(KernelFiles) = .{ .files = &files };
    files.keeper = keeper;
    // The last session may still be on its way back.
    const lock = keeper.lock(lock_path, 60_000) catch |err| return keeper.failed("{s}", .{reasonFor(err)});
    defer lock.close(keeper.io);
    gadget.setUp() catch |err| {
        std.log.info("usb: {t} with {s} on {s}", .{ err, gadget.gadget.slice(), gadget.controller.slice() });
        if (gadget.gadget.length > 0) gadget.takeDown();
        return keeper.failed("{s}", .{reasonFor(err)});
    };
    defer gadget.takeDown();
    std.log.info("usb: {s} on {s}", .{ gadget.gadget.slice(), gadget.controller.slice() });
    const keyboard = gadget.nodeNumber(0) catch return keeper.failed("USB setup failed.", .{});
    const pointer = gadget.nodeNumber(1) catch return keeper.failed("USB setup failed.", .{});
    const user = std.fmt.parseInt(std.posix.uid_t, keeper.environment.get("SUDO_UID") orelse "", 10) catch null;
    if (user) |uid| gadget.giveNodes(uid);
    keeper.ready("{s} {d} {d}", .{ gadget.controller.slice(), keyboard, pointer });
    while (keeper.wait(look_ms)) {
        gadget.tend(look_ms);
        if (user) |uid| gadget.giveNodes(uid);
    }
}

/// The lines of `--check` about USB. It only looks: ADB's gadget stays as it is.
pub fn check(comptime Files: type, files: *Files, out: kit.caps.Check) void {
    var gadget: Gadget(Files) = .{ .files = files };
    gadget.findController() catch |err| return out.line("controller", "{s}", .{reasonFor(err)});
    out.line("controller", "{s}, a computer {s}", .{ gadget.controller.slice(), if (gadget.isConfigured()) "has taken it" else "hasn't taken it" });
    if (gadget.findHolder() catch false) {
        out.line("gadget", "{s} has the controller", .{gadget.gadget.slice()});
    } else out.line("gadget", "none has the controller", .{});
    var index: usize = 0;
    while (files.entry(gadget.gadgets, index, &gadget.gadget) catch false) : (index += 1) {
        if (gadget.hasOurs()) out.line("left over", "keyboard functions in {s}, unless a session runs", .{gadget.gadget.slice()});
    }
}

/// The kernel's configfs in memory, with the rules that matter here: one gadget per controller,
/// no links into a bound gadget, no folder removed while it is linked.
const FakeKernel = struct {
    const root = "/sys/kernel/config/usb_gadget";
    const controller_name = "3f980000.usb";
    const max_nodes = 64;

    const Node = struct { path: Name128 = .{}, is_link: bool = false, value: Name = .{} };
    const Name128 = struct {
        buffer: [128]u8 = undefined,
        length: usize = 0,
        fn slice(self: *const Name128) []const u8 {
            return self.buffer[0..self.length];
        }
    };

    nodes: [max_nodes]?Node = @splat(null),
    has_controller: bool = true,
    /// The operations so far. The one of this number fails, or it and all after it.
    count: usize = 0,
    fail_at: ?usize = null,
    is_killed: bool = false,
    /// Another program binds ADB's gadget again as soon as it is unbound, this many times.
    rebinds: usize = 0,
    /// ADB's daemon starts over this many times, each after a while, which unbinds its gadget.
    restarts: usize = 0,
    /// Refuse every gadget that has a function of ours, as without room for its endpoints.
    refuses_ours: bool = false,
    unbinds: usize = 0,
    /// The computer: it configures a gadget that is bound, but misses this many binds.
    has_computer: bool = true,
    missed_binds: usize = 0,
    is_configured: bool = false,
    /// The device's own service: a while after a gadget that we bound is configured, ADB's
    /// daemon starts over, which unbinds it, and later the service binds it again.
    has_service: bool = false,
    service_waits_ms: ?u32 = null,
    service_binds_ms: ?u32 = null,
    /// How often we bound a gadget.
    binds: usize = 0,
    replugs: usize = 0,

    fn find(self: *FakeKernel, path: []const u8) ?*Node {
        for (&self.nodes) |*slot| if (slot.*) |*node| if (std.mem.eql(u8, node.path.slice(), path)) return node;
        return null;
    }

    fn put(self: *FakeKernel, path: []const u8, is_link: bool) void {
        for (&self.nodes) |*slot| if (slot.* == null) {
            slot.* = .{ .is_link = is_link };
            @memcpy(slot.*.?.path.buffer[0..path.len], path);
            slot.*.?.path.length = path.len;
            return;
        };
        unreachable;
    }

    fn drop(self: *FakeKernel, path: []const u8) void {
        for (&self.nodes) |*slot| if (slot.*) |*node| if (std.mem.eql(u8, node.path.slice(), path)) {
            slot.* = null;
        };
    }

    /// The gadget as ADB leaves it, bound.
    fn addAdb(self: *FakeKernel) void {
        for ([_][]const u8{ root, root ++ "/g1", root ++ "/g1/configs", root ++ "/g1/configs/c.1", root ++ "/g1/functions", root ++ "/g1/functions/ffs.adb" }) |path| {
            if (self.find(path) == null) self.put(path, false);
        }
        self.put(root ++ "/g1/configs/c.1/ffs.adb", true);
        self.find(root ++ "/g1").?.value.set(controller_name) catch unreachable;
        self.is_configured = self.has_computer;
    }

    fn step(self: *FakeKernel) !void {
        self.count += 1;
        const failing = self.fail_at orelse return;
        if (self.count == failing or (self.is_killed and self.count > failing)) return error.InputOutput;
    }

    /// The gadget that a path is in.
    fn gadgetOf(self: *FakeKernel, path: []const u8) *Node {
        const end = std.mem.indexOfScalarPos(u8, path, root.len + 1, '/') orelse path.len;
        return self.find(path[0..end]).?;
    }

    fn hasBelow(self: *FakeKernel, path: []const u8, only_links: bool) bool {
        for (self.nodes) |slot| if (slot) |node| {
            const other = node.path.slice();
            if (other.len > path.len and std.mem.startsWith(u8, other, path) and other[path.len] == '/' and (node.is_link or !only_links)) return true;
        };
        return false;
    }

    fn exists(self: *FakeKernel, path: []const u8) bool {
        return self.find(path) != null;
    }

    fn makeFolder(self: *FakeKernel, path: []const u8) !void {
        try self.step();
        if (self.exists(path)) return;
        self.put(path, false);
        // The kernel makes these with a gadget.
        if (std.mem.count(u8, path[root.len..], "/") == 1) for ([_][]const u8{ "configs", "functions", "strings" }) |name| {
            var buffer: Path = undefined;
            self.put(try join(&buffer, &.{ path, name }), false);
        };
        if (std.mem.indexOf(u8, path, "/configs/") != null and std.mem.count(u8, path[root.len..], "/") == 3) {
            var buffer: Path = undefined;
            self.put(try join(&buffer, &.{ path, "strings" }), false);
        }
    }

    fn removeFolder(self: *FakeKernel, path: []const u8) !void {
        try self.step();
        if (!self.exists(path)) return error.FileNotFound;
        const name = std.fs.path.basenamePosix(path);
        // Linked: busy.
        for (self.nodes) |slot| if (slot) |node| if (node.is_link and std.mem.endsWith(u8, node.path.slice(), name) and self.gadgetOf(node.path.slice()) == self.gadgetOf(path)) return error.DeviceBusy;
        for (self.nodes) |slot| if (slot) |node| {
            const other = node.path.slice();
            if (!std.mem.startsWith(u8, other, path) or other.len == path.len or other[path.len] != '/') continue;
            // The kernel's own folders go with it, and anything made in them keeps it.
            const below = std.fs.path.basenamePosix(other);
            const is_default = std.mem.eql(u8, below, "strings") or std.mem.eql(u8, below, "configs") or std.mem.eql(u8, below, "functions");
            if (!is_default) return error.DirNotEmpty;
        };
        var at: usize = 0;
        while (at < self.nodes.len) : (at += 1) if (self.nodes[at]) |node| {
            const other = node.path.slice();
            if (std.mem.startsWith(u8, other, path) and (other.len == path.len or other[path.len] == '/')) self.nodes[at] = null;
        };
    }

    fn bindTo(self: *FakeKernel, gadget: *Node, name: []const u8) !void {
        if (!std.mem.eql(u8, name, controller_name)) return error.NoDevice;
        for (self.nodes) |slot| if (slot) |node| if (node.value.length > 0) return error.DeviceBusy;
        if (!self.hasBelow(gadget.path.slice(), true)) return error.InputOutput;
        if (self.refuses_ours) for (functions) |function| for (self.nodes) |slot| if (slot) |node| {
            if (node.is_link and std.mem.endsWith(u8, node.path.slice(), function.name)) return error.NoSpaceLeft;
        };
        try gadget.value.set(name);
        self.plug();
    }

    /// The computer sees the gadget come.
    fn plug(self: *FakeKernel) void {
        self.is_configured = self.has_computer and self.missed_binds == 0;
        self.missed_binds -|= 1;
    }

    fn unbound(self: *FakeKernel, gadget: *Node) void {
        gadget.value.length = 0;
        self.is_configured = false;
    }

    fn write(self: *FakeKernel, path: []const u8, value: []const u8) !void {
        try self.step();
        if (std.mem.endsWith(u8, path, "/soft_connect")) {
            if (std.mem.eql(u8, value, "connect")) {
                self.replugs += 1;
                self.plug();
            } else self.is_configured = false;
            return;
        }
        if (!std.mem.endsWith(u8, path, "/UDC")) {
            // A setting: its folder must be there, and an old kernel lacks this one.
            if (std.mem.endsWith(u8, path, "/no_out_endpoint")) return error.FileNotFound;
            if (!self.exists(std.fs.path.dirnamePosix(path).?)) return error.FileNotFound;
            return;
        }
        const gadget = self.gadgetOf(path);
        const name = std.mem.trim(u8, value, "\n");
        if (name.len > 0) {
            try self.bindTo(gadget, name);
            self.binds += 1;
            if (self.has_service and self.is_configured) self.service_waits_ms = 1500;
            return;
        }
        if (gadget.value.length == 0) return error.NoDevice;
        self.unbound(gadget);
        self.unbinds += 1;
        if (self.rebinds > 0) {
            self.rebinds -= 1;
            self.bindTo(gadget, controller_name) catch {};
        }
    }

    fn read(self: *FakeKernel, path: []const u8, buffer: []u8) ![]const u8 {
        if (std.mem.endsWith(u8, path, "/dev")) {
            if (!self.exists(std.fs.path.dirnamePosix(path).?)) return error.FileNotFound;
            return std.fmt.bufPrint(buffer, "236:{d}", .{@as(u8, if (std.mem.indexOf(u8, path, "pointer") != null) 4 else 3)});
        }
        if (std.mem.endsWith(u8, path, "/state")) return if (self.is_configured) "configured" else "not attached";
        const value = self.gadgetOf(path).value.slice();
        @memcpy(buffer[0..value.len], value);
        return buffer[0..value.len];
    }

    fn link(self: *FakeKernel, target: []const u8, path: []const u8) !void {
        try self.step();
        if (self.gadgetOf(path).value.length > 0) return error.Unexpected; // EINVAL
        if (!self.exists(target)) return error.FileNotFound;
        if (self.exists(path)) return error.PathAlreadyExists;
        self.put(path, true);
    }

    fn unlink(self: *FakeKernel, path: []const u8) !void {
        try self.step();
        if (!self.exists(path)) return error.FileNotFound;
        // The kernel unbinds a gadget that loses a link, and warns.
        self.unbound(self.gadgetOf(path));
        self.drop(path);
    }

    fn entry(self: *FakeKernel, path: []const u8, index: usize, name: *Name) !bool {
        if (std.mem.eql(u8, path, "/sys/class/udc")) {
            if (!self.has_controller or index > 0) return false;
            try name.set(controller_name);
            return true;
        }
        if (!self.exists(path)) return error.FileNotFound;
        var at: usize = 0;
        for (self.nodes) |slot| if (slot) |node| {
            const other = node.path.slice();
            if (!std.mem.eql(u8, std.fs.path.dirnamePosix(other) orelse "", path)) continue;
            if (at == index) {
                try name.set(std.fs.path.basenamePosix(other));
                return true;
            }
            at += 1;
        };
        return false;
    }

    fn pause(self: *FakeKernel, ms: u32) void {
        if (self.service_waits_ms) |left| {
            self.service_waits_ms = left -| ms;
            if (left <= ms) {
                self.service_waits_ms = null;
                self.service_binds_ms = 2000;
                self.unbound(self.find(root ++ "/g1").?);
            }
        } else if (self.service_binds_ms) |left| {
            self.service_binds_ms = left -| ms;
            if (left <= ms) {
                self.service_binds_ms = null;
                self.bindTo(self.find(root ++ "/g1").?, controller_name) catch {};
            }
        }
        if (self.restarts == 0) return;
        self.restarts -= 1;
        self.unbound(self.find(root ++ "/g1").?);
    }
    fn loadDriver(_: *FakeKernel) !void {}
    fn giveTo(_: *FakeKernel, _: []const u8, _: std.posix.uid_t) !void {}

    /// ADB's gadget is as it was: bound, with its one function, and nothing else is left.
    fn expectOnlyAdb(self: *FakeKernel) !void {
        var clean: FakeKernel = .{};
        clean.addAdb();
        try std.testing.expectEqualStrings(controller_name, self.find(root ++ "/g1").?.value.slice());
        for (self.nodes) |slot| if (slot) |*node| if (clean.find(node.path.slice()) == null) {
            std.debug.print("left: {s}\n", .{node.path.slice()});
            return error.TestUnexpectedResult;
        };
        for (clean.nodes) |slot| if (slot) |*node| try std.testing.expect(self.exists(node.path.slice()));
    }
};

const adb_link = FakeKernel.root ++ "/g1/configs/c.1/ffs.adb";

test "our functions join the gadget that ADB holds, and leave it as it was" {
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    for (0..2) |_| {
        try gadget.setUp();
        try std.testing.expect(gadget.isShared());
        try std.testing.expectEqualStrings("g1", gadget.gadget.slice());
        try std.testing.expectEqualStrings(FakeKernel.controller_name, kernel.find(FakeKernel.root ++ "/g1").?.value.slice());
        for (functions) |function| {
            var path: Path = undefined;
            try std.testing.expect(kernel.find(try gadget.linkOf(&path, function)).?.is_link);
        }
        try std.testing.expect(kernel.exists(adb_link));
        try std.testing.expectEqual(3, try gadget.nodeNumber(0));
        try std.testing.expectEqual(4, try gadget.nodeNumber(1));
        gadget.takeDown();
        try kernel.expectOnlyAdb();
    }
    // Once in and once out each time: ADB drops no more often than it must.
    try std.testing.expectEqual(4, kernel.unbinds);
}

test "whichever step fails, ADB's gadget is bound as it was" {
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    gadget.takeDown();
    const steps = kernel.count;
    try std.testing.expect(steps > 15);
    for (1..steps + 1) |number| {
        kernel = .{ .fail_at = number };
        kernel.addAdb();
        gadget = .{ .files = &kernel };
        gadget.setUp() catch {};
        if (gadget.gadget.length > 0) gadget.takeDown();
        kernel.expectOnlyAdb() catch |err| {
            std.debug.print("after step {d} failed\n", .{number});
            return err;
        };
    }
}

test "what a killed helper left is put right by the next one" {
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    gadget.takeDown();
    const steps = kernel.count;
    for (1..steps + 1) |number| {
        kernel = .{ .fail_at = number, .is_killed = true };
        kernel.addAdb();
        gadget = .{ .files = &kernel };
        gadget.setUp() catch {};
        if (gadget.gadget.length > 0) gadget.takeDown();
        kernel.fail_at = null;
        gadget = .{ .files = &kernel };
        try gadget.setUp();
        try std.testing.expectEqualStrings("g1", gadget.gadget.slice());
        gadget.takeDown();
        kernel.expectOnlyAdb() catch |err| {
            std.debug.print("after the end at step {d}\n", .{number});
            return err;
        };
    }
}

test "a program that binds ADB's gadget in between is waited out" {
    var kernel: FakeKernel = .{ .rebinds = 3 };
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    try std.testing.expect(gadget.hasLinks() and gadget.isBound());
    gadget.takeDown();
    try kernel.expectOnlyAdb();
}

test "ADB's gadget is bound again when its daemon starts over because of us" {
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    kernel.restarts = 1;
    kernel.pause(0);
    try std.testing.expect(!gadget.isBound());
    // The device's own service gets time to do it first.
    gadget.tend(others_bind_ms - 1);
    try std.testing.expect(!gadget.isBound());
    gadget.tend(1);
    try std.testing.expect(gadget.isBound() and gadget.hasLinks());
    kernel.restarts = 2;
    gadget.takeDown();
    try kernel.expectOnlyAdb();
}

test "a restart of ADB's daemon by the device's own service is left to it" {
    var kernel: FakeKernel = .{ .has_service = true };
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    for (0..10) |_| {
        kernel.pause(500);
        gadget.tend(500);
    }
    try std.testing.expect(kernel.is_configured and gadget.hasLinks());
    try std.testing.expectEqual(1, kernel.binds);
    gadget.takeDown();
    try kernel.expectOnlyAdb();
    try std.testing.expect(kernel.is_configured);
    try std.testing.expectEqual(2, kernel.binds);
    try std.testing.expectEqual(0, kernel.replugs);
    try std.testing.expectEqual(null, kernel.service_binds_ms);
}

test "a step that crashed is put right, also when the computer missed the return" {
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    kernel.missed_binds = 1;
    gadget = .{ .files = &kernel };
    try gadget.recover();
    try kernel.expectOnlyAdb();
    try std.testing.expect(kernel.is_configured);
    // With nothing left behind it changes nothing.
    const count = kernel.count;
    try gadget.recover();
    try std.testing.expectEqual(count, kernel.count);
}

test "a computer that misses ADB's return is given it once more, and no more than that" {
    for ([_]struct { missed: usize, has_computer: bool, replugs: usize, returns: bool }{
        .{ .missed = 0, .has_computer = true, .replugs = 0, .returns = true },
        .{ .missed = 1, .has_computer = true, .replugs = 1, .returns = true },
        .{ .missed = 9, .has_computer = true, .replugs = 1, .returns = false },
        // Without a cable there is nobody to wait for.
        .{ .missed = 0, .has_computer = false, .replugs = 0, .returns = false },
    }) |case| {
        var kernel: FakeKernel = .{ .has_computer = case.has_computer };
        kernel.addAdb();
        var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
        try gadget.setUp();
        kernel.missed_binds = case.missed;
        gadget.takeDown();
        try kernel.expectOnlyAdb();
        try std.testing.expectEqual(2, kernel.unbinds);
        try std.testing.expectEqual(case.replugs, kernel.replugs);
        try std.testing.expectEqual(case.returns, kernel.is_configured);
    }
}

test "the check names the gadget and what is left over, and changes nothing" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const said = try directory.dir.createFile(io, "said", .{});
    defer said.close(io);
    const out: kit.caps.Check = .{ .io = io, .out = said };
    var kernel: FakeKernel = .{};
    kernel.addAdb();
    check(FakeKernel, &kernel, out);
    try std.testing.expectEqual(0, kernel.count);
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    const count = kernel.count;
    check(FakeKernel, &kernel, out);
    try std.testing.expectEqual(count, kernel.count);
    var buffer: [512]u8 = undefined;
    try std.testing.expectEqualStrings(
        \\controller  3f980000.usb, a computer has taken it
        \\gadget      g1 has the controller
        \\controller  3f980000.usb, a computer has taken it
        \\gadget      g1 has the controller
        \\left over   keyboard functions in g1, unless a session runs
        \\
    , try directory.dir.readFile(io, "said", &buffer));
}

test "a controller that can't take our functions gets ADB back" {
    var kernel: FakeKernel = .{ .refuses_ours = true };
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try std.testing.expectError(error.NoSpaceLeft, gadget.setUp());
    gadget.takeDown();
    try kernel.expectOnlyAdb();
}

test "without another gadget there is one of our own, which goes again" {
    var kernel: FakeKernel = .{};
    kernel.put(FakeKernel.root, false);
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try gadget.setUp();
    try std.testing.expect(!gadget.isShared());
    try std.testing.expect(gadget.isBound());
    // Killed here, the next one starts over.
    gadget = .{ .files = &kernel };
    try gadget.setUp();
    try std.testing.expect(!gadget.isShared() and gadget.isBound());
    gadget.takeDown();
    for (kernel.nodes) |slot| if (slot) |*node| try std.testing.expectEqualStrings(FakeKernel.root, node.path.slice());
}

test "an app that goes while the driver loads isn't waited for, and nothing is set up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [3][std.fs.max_path_bytes]u8 = undefined;
    const folder = buffers[0][0..try directory.dir.realPathFile(io, ".", &buffers[0])];
    try directory.dir.createDirPath(io, "udc/sample.usb");
    // A driver that never answers.
    try directory.dir.writeFile(io, .{ .sub_path = "modprobe", .data = "#!/bin/sh\nexec sleep 60\n", .flags = .{ .permissions = .executable_file } });
    var app: kit.Command = try .start(io, &.{ "sleep", "0.3" }, .{});
    defer app.stop();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    // The end of this pipe is that of the app.
    var keeper: kit.helper.Keeper = .{ .io = io, .environment = &environment, .input = app.child.stdout.?, .output = .stdout() };
    var files: KernelFiles = .{ .io = io, .keeper = &keeper, .modprobe = try std.fmt.bufPrint(&buffers[1], "{s}/modprobe", .{folder}) };
    var gadget: Gadget(KernelFiles) = .{ .files = &files, .controllers = try std.fmt.bufPrint(&buffers[2], "{s}/udc", .{folder}), .gadgets = "/no/such/folder" };
    const start = std.Io.Clock.awake.now(io).toMilliseconds();
    try std.testing.expectError(error.AppLeft, gadget.setUp());
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < driver_ms / 2);
    try std.testing.expectEqual(0, gadget.gadget.length);
}

test "a missing controller or driver changes nothing and says so" {
    var kernel: FakeKernel = .{ .has_controller = false };
    kernel.addAdb();
    var gadget: Gadget(FakeKernel) = .{ .files = &kernel };
    try std.testing.expectError(error.NoController, gadget.setUp());
    try std.testing.expectEqualStrings("No USB Device Port", reasonFor(error.NoController));
    try kernel.expectOnlyAdb();
    kernel = .{};
    try std.testing.expectError(error.NoGadgets, gadget.setUp());
    try std.testing.expectEqual(0, kernel.count);
    try std.testing.expectEqualStrings("No USB Gadget Driver", reasonFor(error.NoGadgets));
}

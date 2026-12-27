//! Keyboards that are plugged in over USB or connected over Bluetooth, while the settings allow them.
//!
//! Every app reads the keyboard of the device by itself, and the official apps know no other. So a key
//! of an external keyboard is written into the event file of the built-in one, as the code that the
//! built-in one sends for the same character. Linux passes it on to whoever reads that file now, and
//! holding Esc, the screen timeout and the app switcher work without knowing where a key came from.
//!
//! The work is a task beside the screen that sleeps until Linux has something: a key, a new device or a
//! change of the settings file. An external keyboard is taken for this alone (EVIOCGRAB), or its keys would
//! also reach a console or a desktop on an HDMI screen.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const keys = kit.keyboard;

const linux = std.os.linux;
const supported = builtin.os.tag == .linux;

const max_keyboards = 8;
/// Codes from here on are buttons of mice and other things that no keyboard has.
const max_code = 256;
/// Fn is the highest code of the built-in keyboard.
const max_target = keys.function_code + 1;

const shift_code = 42;
const ctrl_code = 29;
const alt_code = 56;
const caps_code = 58;

/// One `struct input_event` on 64-bit Linux: a time of 16 bytes, type, code and value.
const record_size = 24;
const syn_type = 0;
const key_type = 1;
const led_type = 17;
const dropped_code = 3;

/// The keys that both keyboards have with the same code, apart from letters and digits: Esc, Backspace, Tab,
/// Enter, Space, F1 to F12, PrtSc, the arrows and their neighbours, and the media keys.
fn isShared(code: u16) bool {
    return switch (code) {
        1, 14, 15, 28, 57, 59...68, 87, 88, 99, 102...111, 113...115, 138, 163...165, 224, 225 => true,
        else => false,
    };
}

fn isLetter(code: u16) bool {
    return switch (code) {
        16...25, 30...38, 44...50 => true,
        else => false,
    };
}

/// What the keys of a number pad type. Its digits are always on.
fn keypadCharacter(code: u16) ?u8 {
    return switch (code) {
        71...73 => '7' + @as(u8, @intCast(code - 71)),
        75...77 => '4' + @as(u8, @intCast(code - 75)),
        79...81 => '1' + @as(u8, @intCast(code - 79)),
        82 => '0',
        83 => '.',
        55 => '*',
        74 => '-',
        78 => '+',
        98 => '/',
        else => null,
    };
}

/// What the built-in keyboard sends for a key while Fn is down: Fn+F is Up. Null for a key that keeps its code.
fn functionCode(code: u16) ?u16 {
    return switch (code) {
        16 => 164, // Q: play
        17 => 165, // W: previous
        18 => 163, // E: next
        22 => 224, // U: darker
        23 => 225, // I: brighter
        24 => 87, // O: F11
        25 => 88, // P: F12
        30 => 113, // A: mute
        31 => 114, // S: quieter
        32 => 115, // D: louder
        33 => 103, // F: up
        35 => 138, // H: help
        36 => 99, // J: screenshot
        37 => 102, // K: Home
        38 => 104, // L: page up
        44 => 105, // Z: left
        45 => 108, // X: down
        46 => 106, // C: right
        48 => 110, // B: insert
        49 => 107, // N: End
        50 => 109, // M: page down
        14 => 111, // Backspace: delete
        2...11 => code - 2 + 59, // 1 to 0: F1 to F10
        else => null,
    };
}

/// The keys that go into the built-in keyboard's file. Two keyboards may hold the same key, which goes down once
/// and comes up when the last one lets go.
const Output = struct {
    holders: [max_target]u8 = @splat(0),
    records: [16][record_size]u8 = undefined,
    count: usize = 0,

    fn add(self: *Output, kind: u16, code: u16, value: i32) void {
        // Linux writes the time itself.
        var record: [record_size]u8 = @splat(0);
        std.mem.writeInt(u16, record[16..18], kind, .little);
        std.mem.writeInt(u16, record[18..20], code, .little);
        std.mem.writeInt(i32, record[20..24], value, .little);
        self.records[self.count] = record;
        self.count += 1;
    }

    /// A key and the mark that ends a report, without which readers wait.
    fn send(self: *Output, code: u16, value: i32) void {
        self.add(key_type, code, value);
        self.add(syn_type, 0, 0);
    }

    fn isDown(self: *const Output, code: u16) bool {
        return self.holders[code] > 0;
    }

    fn press(self: *Output, code: u16) void {
        self.holders[code] +|= 1;
        if (self.holders[code] == 1) self.send(code, 1);
    }

    fn release(self: *Output, code: u16) void {
        if (self.holders[code] == 0) return;
        self.holders[code] -= 1;
        if (self.holders[code] == 0) self.send(code, 0);
    }

    fn take(self: *Output) []const [record_size]u8 {
        defer self.count = 0;
        return self.records[0..self.count];
    }
};

/// Turns the keys of one external keyboard, with the US layout, into those of the built-in one.
const Translator = struct {
    /// The code that each key sent when it went down. 0 is none.
    sent: [max_code]u16 = @splat(0),
    caps_lock: bool = false,

    const Target = struct {
        code: u16,
        /// How Shift has to be when the key goes down. Null leaves it as it is.
        shift: ?bool = null,
    };

    fn targetOf(self: *const Translator, code: u16, out: *const Output) ?Target {
        switch (code) {
            42, 54 => return .{ .code = shift_code },
            29, 97 => return .{ .code = ctrl_code },
            56, 100 => return .{ .code = alt_code },
            // The key with the logo.
            125, 126 => return .{ .code = keys.function_code },
            96 => return .{ .code = 28 }, // Enter on the number pad
            else => {},
        }
        if (out.isDown(keys.function_code)) if (functionCode(code)) |target| return .{ .code = target };
        const has_shift = out.isDown(shift_code);
        if (isLetter(code)) return .{ .code = code, .shift = if (self.caps_lock) !has_shift else null };
        if (isShared(code)) return .{ .code = code };
        // The built-in keyboard has a code of its own for each character, without Shift.
        const typed = keypadCharacter(code) orelse keys.character(.us, code, has_shift) orelse return null;
        return .{ .code = keys.deviceCode(typed) orelse return null, .shift = false };
    }

    /// Follows a key as Linux reports it. Repeats are left out: whoever reads the built-in keyboard makes them.
    fn follow(self: *Translator, code: u16, value: i32, out: *Output) void {
        if (code >= max_code) return;
        if (value == 0) {
            if (self.sent[code] != 0) out.release(self.sent[code]);
            self.sent[code] = 0;
            return;
        }
        if (value != 1 or self.sent[code] != 0) return;
        if (code == caps_code) {
            self.caps_lock = !self.caps_lock;
            return;
        }
        const target = self.targetOf(code, out) orelse return;
        self.sent[code] = target.code;
        const had_shift = out.isDown(shift_code);
        const changes_shift = if (target.shift) |wanted| wanted != had_shift else false;
        if (changes_shift) out.send(shift_code, @intFromBool(!had_shift));
        out.press(target.code);
        if (changes_shift) out.send(shift_code, @intFromBool(had_shift));
    }

    /// The next key to let go of when the keyboard is gone. False when none is down.
    fn letGo(self: *Translator, out: *Output) bool {
        for (self.sent, 0..) |target, code| if (target != 0) {
            self.follow(@intCast(code), 0, out);
            return true;
        };
        return false;
    }
};

/// Who made a device and how it is connected, as Linux keeps it.
const Identity = extern struct { bus: u16 = 0, vendor: u16 = 0, product: u16 = 0, version: u16 = 0 };

/// What a device can send, from the bits that Linux has for its keys.
const Abilities = struct {
    identity: Identity,
    bits: [96]u8,

    fn has(self: *const Abilities, code: u16) bool {
        return self.bits[code / 8] >> @intCast(code % 8) & 1 != 0;
    }

    fn isExternal(self: *const Abilities) bool {
        const usb = 3;
        const bluetooth = 5;
        return self.identity.bus == usb or self.identity.bus == bluetooth;
    }

    /// A keyboard has every letter, Enter and Space. A remote control or a headset doesn't.
    fn isKeyboard(self: *const Abilities) bool {
        for (0..max_code) |code| if (isLetter(@intCast(code)) and !self.has(@intCast(code))) return false;
        return self.isExternal() and self.has(28) and self.has(57);
    }

    /// Many keyboards have their volume keys in a device of their own, with the same maker and product. A
    /// receiver for a mouse too has one for that, which is left alone.
    fn belongsTo(self: *const Abilities, keyboard: Identity) bool {
        const left_button = 272;
        return self.isExternal() and !self.has(left_button) and self.identity.vendor == keyboard.vendor and self.identity.product == keyboard.product;
    }
};

/// The part that a computer without Linux doesn't have.
const devices = struct {
    const folder = "/dev/input";
    const grab_request = 0x40044590;
    const identity_request = 0x80084502;
    /// EVIOCGBIT for the keys, with the size of the bits in it.
    const keys_request = 0x80004521 | @as(u32, @sizeOf(@FieldType(Abilities, "bits"))) << 16;

    fn isFine(result: usize) bool {
        return linux.errno(result) == .SUCCESS;
    }

    fn open(path: [*:0]const u8, flags: linux.O) ?linux.fd_t {
        const result = linux.openat(linux.AT.FDCWD, path, flags, 0);
        return if (isFine(result)) @intCast(result) else null;
    }

    fn abilitiesOf(file: linux.fd_t) ?Abilities {
        var abilities: Abilities = .{ .identity = .{}, .bits = @splat(0) };
        if (!isFine(linux.ioctl(file, identity_request, @intFromPtr(&abilities.identity)))) return null;
        if (!isFine(linux.ioctl(file, keys_request, @intFromPtr(&abilities.bits)))) return null;
        return abilities;
    }
};

const Keyboard = struct {
    file: linux.fd_t,
    /// The number in its name, such as 5 for event5.
    number: u32,
    identity: Identity,
    translator: Translator = .{},
};

pub const ExternalKeyboards = struct {
    io: std.Io = undefined,
    /// The event file of the built-in keyboard, and the settings file.
    built_in_path: []const u8 = "",
    settings_path: []const u8 = "",
    future: ?std.Io.Future(void) = null,
    /// Becomes readable when the task has to end.
    end: linux.fd_t = -1,
    built_in: linux.fd_t = -1,
    list: [max_keyboards]Keyboard = undefined,
    count: usize = 0,
    output: Output = .{},

    const Self = @This();

    fn flush(self: *Self) void {
        for (self.output.take()) |*record| _ = linux.write(self.built_in, record, record_size);
    }

    fn drop(self: *Self, index: usize) void {
        const keyboard = &self.list[index];
        while (keyboard.translator.letGo(&self.output)) self.flush();
        // Closing it gives it back.
        _ = linux.close(keyboard.file);
        self.count -= 1;
        self.list[index] = self.list[self.count];
        std.log.info("external keyboards: {d}", .{self.count});
    }

    fn dropAll(self: *Self) void {
        while (self.count > 0) self.drop(self.count - 1);
    }

    /// Whether this device is a keyboard, or the media keys of one that is there.
    fn isWanted(self: *const Self, abilities: *const Abilities) bool {
        if (abilities.isKeyboard()) return true;
        for (self.list[0..self.count]) |*keyboard| if (abilities.belongsTo(keyboard.identity)) return true;
        return false;
    }

    fn isOpen(self: *const Self, number: u32) bool {
        for (self.list[0..self.count]) |*keyboard| if (keyboard.number == number) return true;
        return false;
    }

    fn add(self: *Self, number: u32) void {
        if (self.isOpen(number) or self.count == max_keyboards) return;
        var buffer: [32]u8 = undefined;
        const path = std.fmt.bufPrintSentinel(&buffer, devices.folder ++ "/event{d}", .{number}, 0) catch return;
        // A new one can't be opened until udev has given it to the group. Linux tells when that has happened.
        const file = devices.open(path, .{ .ACCMODE = .RDWR, .NONBLOCK = true, .CLOEXEC = true }) orelse return;
        const abilities = devices.abilitiesOf(file);
        const is_wanted = if (abilities) |*known| self.isWanted(known) else false;
        // Another program may have it already, and then it stays there.
        if (!is_wanted or !devices.isFine(linux.ioctl(file, devices.grab_request, 1))) {
            _ = linux.close(file);
            return;
        }
        self.list[self.count] = .{ .file = file, .number = number, .identity = abilities.?.identity };
        self.count += 1;
        std.log.info("external keyboards: {d}", .{self.count});
    }

    /// Opens what is new. Twice, since the media keys may come before the keyboard they belong to.
    fn look(self: *Self) void {
        for (0..2) |_| {
            var folder = std.Io.Dir.cwd().openDir(self.io, devices.folder, .{ .iterate = true }) catch return;
            defer folder.close(self.io);
            var entries = folder.iterate();
            while (entries.next(self.io) catch null) |entry| {
                const number = std.mem.cutPrefix(u8, entry.name, "event") orelse continue;
                self.add(std.fmt.parseInt(u32, number, 10) catch continue);
            }
        }
    }

    /// Reads the keys that have come. False when the keyboard is gone.
    fn read(self: *Self, keyboard: *Keyboard) bool {
        var records: [32][record_size]u8 = undefined;
        while (true) {
            const result = linux.read(keyboard.file, @ptrCast(&records), @sizeOf(@TypeOf(records)));
            switch (linux.errno(result)) {
                .SUCCESS => {},
                .AGAIN, .INTR => return true,
                else => return false,
            }
            if (result == 0) return false;
            for (records[0 .. result / record_size]) |*record| {
                const kind = std.mem.readInt(u16, record[16..18], .little);
                const code = std.mem.readInt(u16, record[18..20], .little);
                const value = std.mem.readInt(i32, record[20..24], .little);
                // Linux had no room for some keys: a release may be among them.
                if (kind == syn_type and code == dropped_code) while (keyboard.translator.letGo(&self.output)) self.flush();
                if (kind != key_type) continue;
                keyboard.translator.follow(code, value, &self.output);
                self.flush();
                if (code == caps_code and value == 1) self.showCapsLock(keyboard);
            }
        }
    }

    /// Turns the light of Caps Lock on or off.
    fn showCapsLock(self: *Self, keyboard: *const Keyboard) void {
        const caps_light = 1;
        self.output.add(led_type, caps_light, @intFromBool(keyboard.translator.caps_lock));
        self.output.add(syn_type, 0, 0);
        for (self.output.take()) |*record| _ = linux.write(keyboard.file, record, record_size);
    }

    /// Takes the keyboards that are there while the settings allow it, and lets go of them otherwise.
    fn followSettings(self: *Self) void {
        if (kit.settings.load(self.io, self.settings_path).external_keyboards) self.look() else self.dropAll();
    }

    /// The task: sleeps until a key, a device, the settings or the end.
    fn work(self: *Self, changes: linux.fd_t) void {
        defer self.dropAll();
        self.followSettings();
        while (true) {
            var polled: [max_keyboards + 2]linux.pollfd = undefined;
            polled[0] = .{ .fd = self.end, .events = linux.POLL.IN, .revents = 0 };
            polled[1] = .{ .fd = changes, .events = linux.POLL.IN, .revents = 0 };
            for (self.list[0..self.count], polled[2..][0..self.count]) |*keyboard, *entry| entry.* = .{ .fd = keyboard.file, .events = linux.POLL.IN, .revents = 0 };
            const result = linux.poll(&polled, @intCast(self.count + 2), -1);
            if (linux.errno(result) == .INTR) continue;
            if (!devices.isFine(result) or polled[0].revents != 0) return;
            // From the last, as one that goes is replaced by the last.
            var index = self.count;
            while (index > 0) {
                index -= 1;
                if (polled[2 + index].revents != 0 and !self.read(&self.list[index])) self.drop(index);
            }
            if (polled[1].revents == 0) continue;
            var ignored: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
            while (devices.isFine(linux.read(changes, &ignored, ignored.len))) {}
            self.followSettings();
        }
    }

    fn run(self: *Self) void {
        if (!supported) return;
        self.built_in = blk: {
            var buffer: [256]u8 = undefined;
            const path = std.fmt.bufPrintSentinel(&buffer, "{s}", .{self.built_in_path}, 0) catch return;
            break :blk devices.open(path, .{ .ACCMODE = .WRONLY, .CLOEXEC = true }) orelse return std.log.info("external keyboards: can't write to {s}", .{path});
        };
        defer _ = linux.close(self.built_in);
        const made = linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC);
        if (!devices.isFine(made)) return;
        const changes: linux.fd_t = @intCast(made);
        defer _ = linux.close(changes);
        _ = linux.inotify_add_watch(changes, devices.folder, linux.IN.CREATE | linux.IN.ATTRIB);
        // Its folder, since a new settings file takes the place of the old one.
        if (std.fs.path.dirname(self.settings_path)) |folder| {
            var buffer: [600]u8 = undefined;
            std.Io.Dir.cwd().createDirPath(self.io, folder) catch {};
            if (std.fmt.bufPrintSentinel(&buffer, "{s}", .{folder}, 0)) |path| _ = linux.inotify_add_watch(changes, path, linux.IN.MOVED_TO | linux.IN.CLOSE_WRITE) else |_| {}
        }
        self.work(changes);
    }

    /// Starts the task, unless it has started. Returns false when there is no room for one now. Then call it again later.
    pub fn begin(self: *Self) bool {
        if (self.future != null) return true;
        if (supported and self.end < 0) {
            const made = linux.eventfd(0, linux.EFD.CLOEXEC);
            if (!devices.isFine(made)) return false;
            self.end = @intCast(made);
        }
        self.future = self.io.concurrent(run, .{self}) catch return false;
        return true;
    }

    /// Starts the task, as `begin` does. The paths must last. Call it once, where it stays.
    pub fn start(self: *Self, io: std.Io, built_in_path: []const u8, settings_path: []const u8) bool {
        if (!supported) return true;
        self.* = .{ .io = io, .built_in_path = built_in_path, .settings_path = settings_path };
        if (self.begin()) return true;
        std.log.warn("external keyboards: there is no room for their task, so it starts later", .{});
        return false;
    }

    /// Lets go of every key and keyboard.
    pub fn stop(self: *Self) void {
        const one: u64 = 1;
        if (supported and self.end >= 0) _ = linux.write(self.end, @ptrCast(&one), @sizeOf(u64));
        if (self.future) |*future| future.await(self.io);
        self.future = null;
        if (supported and self.end >= 0) _ = linux.close(self.end);
        self.end = -1;
    }
};

test "without room for its task it starts later" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    var external: ExternalKeyboards = .{ .io = threaded.io(), .built_in_path = "/no/such/keyboard" };
    for (0..2) |_| try std.testing.expect(!external.begin());
    external.io = std.testing.io;
    for (0..2) |_| try std.testing.expect(external.begin());
    external.stop();
    try std.testing.expect(external.future == null and external.end < 0);
}

/// Presses and releases of a test, as code and value.
const Step = struct { u16, i32 };

const Trying = struct {
    translator: Translator = .{},
    output: Output = .{},
    /// What an app that reads the built-in keyboard makes of it.
    reader: keys.Decoder = .{ .layout = .device },

    /// The keys that come out, without the marks between them.
    fn expect(self: *Trying, step: Step, expected: []const Step) !void {
        self.translator.follow(step[0], step[1], &self.output);
        var found: [8]Step = undefined;
        var count: usize = 0;
        for (self.output.take()) |*record| {
            if (std.mem.readInt(u16, record[16..18], .little) != key_type) continue;
            found[count] = .{ std.mem.readInt(u16, record[18..20], .little), std.mem.readInt(i32, record[20..24], .little) };
            count += 1;
        }
        try std.testing.expectEqualSlices(Step, expected, found[0..count]);
    }

    /// The last key that the app gets from one step.
    fn typed(self: *Trying, step: Step) ?kit.KeyEvent {
        self.translator.follow(step[0], step[1], &self.output);
        var last: ?kit.KeyEvent = null;
        for (self.output.take()) |*record| {
            if (std.mem.readInt(u16, record[16..18], .little) != key_type) continue;
            if (self.reader.decode(std.mem.readInt(u16, record[18..20], .little), std.mem.readInt(i32, record[20..24], .little))) |event| last = event;
        }
        return last;
    }
};

test "every character of a US keyboard is the same one for the apps" {
    for ([_]bool{ false, true }) |shift| {
        var trying: Trying = .{};
        if (shift) _ = trying.typed(.{ 42, 1 });
        for (0..max_code) |number| {
            const code: u16 = @intCast(number);
            const wanted = keys.character(.us, code, shift) orelse continue;
            const press = trying.typed(.{ code, 1 }).?;
            try std.testing.expectEqual(wanted, press.key.character);
            // As on the built-in keyboard, a symbol comes without Shift.
            try std.testing.expectEqual(shift and isLetter(code), press.shift);
            try std.testing.expect(!trying.typed(.{ code, 0 }).?.down);
        }
        for (trying.output.holders, 0..) |holders, code| try std.testing.expectEqual(@intFromBool(shift and code == shift_code), holders);
    }
}

test "Shift is lifted for a symbol only while it goes down" {
    var trying: Trying = .{};
    try trying.expect(.{ 54, 1 }, &.{.{ 42, 1 }});
    try trying.expect(.{ 2, 1 }, &.{ .{ 42, 0 }, .{ 26, 1 }, .{ 42, 1 } });
    // The release is that of !, also when Shift was let go before.
    try trying.expect(.{ 54, 0 }, &.{.{ 42, 0 }});
    try trying.expect(.{ 2, 0 }, &.{.{ 26, 0 }});
    try trying.expect(.{ 2, 1 }, &.{.{ 2, 1 }});
}

test "the logo key is Fn: with F it is Up, and with Tab the app switcher" {
    var trying: Trying = .{};
    _ = trying.typed(.{ 125, 1 });
    try std.testing.expect(trying.typed(.{ 33, 1 }).?.is(.up));
    // Let go of Fn first: it is still Up that comes up.
    _ = trying.typed(.{ 125, 0 });
    try std.testing.expect(trying.typed(.{ 33, 0 }).?.is(.up));
    _ = trying.typed(.{ 125, 1 });
    const switcher = trying.typed(.{ 15, 1 }).?;
    try std.testing.expect(switcher.is(.tab) and switcher.function);
    try std.testing.expect(trying.typed(.{ 36, 1 }).?.is(.screenshot));
}

test "Caps Lock turns letters over and leaves the rest" {
    var trying: Trying = .{};
    try trying.expect(.{ caps_code, 1 }, &.{});
    try trying.expect(.{ caps_code, 0 }, &.{});
    try trying.expect(.{ 30, 1 }, &.{ .{ 42, 1 }, .{ 30, 1 }, .{ 42, 0 } });
    try trying.expect(.{ 30, 0 }, &.{.{ 30, 0 }});
    try trying.expect(.{ 3, 1 }, &.{.{ 3, 1 }});
    _ = trying.typed(.{ 42, 1 });
    try std.testing.expectEqual('b', trying.typed(.{ 48, 1 }).?.key.character);
    _ = trying.typed(.{ caps_code, 1 });
    try std.testing.expectEqual('N', trying.typed(.{ 49, 1 }).?.key.character);
}

test "the number pad types digits, and keys that the device doesn't have do nothing" {
    var trying: Trying = .{};
    for ([_]struct { u16, u8 }{ .{ 82, '0' }, .{ 79, '1' }, .{ 76, '5' }, .{ 73, '9' }, .{ 83, '.' }, .{ 98, '/' }, .{ 55, '*' } }) |key|
        try std.testing.expectEqual(key[1], trying.typed(.{ key[0], 1 }).?.key.character);
    try std.testing.expect(trying.typed(.{ 96, 1 }).?.is(.enter));
    // Num Lock, Scroll Lock, the menu key and a button.
    for ([_]u16{ 69, 70, 127, 272 }) |code| try trying.expect(.{ code, 1 }, &.{});
}

test "repeats are left out, and a keyboard that goes lets go of its keys" {
    var trying: Trying = .{};
    try trying.expect(.{ 30, 1 }, &.{.{ 30, 1 }});
    try trying.expect(.{ 30, 2 }, &.{});
    _ = trying.typed(.{ 29, 1 });
    // A second keyboard holds the same key.
    var other: Translator = .{};
    other.follow(30, 1, &trying.output);
    try std.testing.expectEqual(0, trying.output.take().len);
    while (trying.translator.letGo(&trying.output)) {}
    try std.testing.expect(trying.output.isDown(30) and !trying.output.isDown(ctrl_code));
    _ = trying.output.take();
    other.follow(30, 0, &trying.output);
    try std.testing.expect(!trying.output.isDown(30));
}

/// The bits of a device with these keys.
fn abilitiesWith(bus: u16, codes: []const u16) Abilities {
    var abilities: Abilities = .{ .identity = .{ .bus = bus, .vendor = 7, .product = 9 }, .bits = @splat(0) };
    for (codes) |code| abilities.bits[code / 8] |= @as(u8, 1) << @intCast(code % 8);
    return abilities;
}

test "only keyboards over USB and Bluetooth are taken, with their media keys" {
    var codes: [max_code]u16 = undefined;
    for (&codes, 0..) |*code, index| code.* = @intCast(index);
    const usb = abilitiesWith(3, &codes);
    try std.testing.expect(usb.isKeyboard());
    try std.testing.expect(abilitiesWith(5, &codes).isKeyboard());
    // The built-in one, and the receiver for infrared.
    for ([_]u16{ 0x18, 0x19, 0x1e }) |bus| try std.testing.expect(!abilitiesWith(bus, &codes).isKeyboard());
    const media = abilitiesWith(3, &.{ 113, 114, 115, 164 });
    try std.testing.expect(!media.isKeyboard() and media.belongsTo(usb.identity));
    try std.testing.expect(!abilitiesWith(3, &.{ 272, 273 }).belongsTo(usb.identity));
    var other = usb.identity;
    other.product = 10;
    try std.testing.expect(!media.belongsTo(other));
}

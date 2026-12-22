//! The cover of the song that a phone plays. BlueZ tells the name of the picture with the title, but
//! only once something has connected to the phone's service for covers, and it fetches the picture
//! only with another daemon. So this asks the phone itself, over sockets that any user may open:
//!
//! 1. SDP, the phone's list of services, says at which port it gives covers. Many devices give none.
//! 2. A connection to that port speaks OBEX, a small protocol for files. It stays open while the
//!    phone plays here, as the names of the pictures come only then.
//! 3. For each new name this gets the small picture, a JPEG of 200 by 200 pixels.
//!
//! Nothing here waits: work does what is possible now. The phone sends all that is read here, so every
//! length is checked. Only Linux has these sockets. Client takes any link, so the tests have their own.

const builtin = @import("builtin");
const std = @import("std");

/// The port of SDP.
const sdp_port = 1;
/// The largest packet that this asks for, and the room for one.
const max_packet = 2048;
/// Small covers have 10 to 60 KB.
pub const max_picture = 256 * 1024;
/// How long the phone may take for an answer.
const answer_ms = 10_000;
/// How long to wait before the next try, and how often to try.
const retry_ms = 5000;
const max_tries = 4;
/// How often to look for an answer.
const busy_ms = 20;
/// Packets for each call of work, so that a frame isn't late.
const packets_at_once = 8;

/// Asks for the additional ports (0x000D) of the remote control's target (0x110C).
const sdp_question = [_]u8{ 0x06, 0, 1, 0, 13, 0x35, 0x03, 0x19, 0x11, 0x0C, 0x02, 0x00, 0x35, 0x03, 0x09, 0x00, 0x0D, 0 };
/// The service for covers, as OBEX names it.
const cover_service = [_]u8{ 0x71, 0x63, 0xDD, 0x54, 0x4A, 0x7E, 0x11, 0xE2, 0xB4, 0x7C, 0x00, 0x50, 0xC2, 0x49, 0x00, 0x48 };
const small_picture = "x-bt/img-thm\x00";

const obex = struct {
    const connect = 0x80;
    const get = 0x83;
    const go_on = 0x90;
    const success = 0xA0;
    const target = 0x46;
    const connection = 0xCB;
    const kind = 0x42;
    const name = 0x30;
    const body = 0x48;
    const end_of_body = 0x49;
};

pub const Address = [6]u8;

// Large, and an app has one phone.
var the_picture: [max_picture]u8 = undefined;

/// The address in BlueZ's name of a device, such as /org/bluez/hci0/dev_00_00_5E_00_53_01.
pub fn addressOf(path: []const u8) ?Address {
    const at = std.mem.lastIndexOf(u8, path, "/dev_") orelse return null;
    var parts = std.mem.splitScalar(u8, path[at + 5 ..], '_');
    var address: Address = undefined;
    for (&address) |*byte| {
        const part = parts.next() orelse return null;
        if (part.len != 2) return null;
        byte.* = std.fmt.parseInt(u8, part, 16) catch return null;
    }
    return if (parts.next() == null) address else null;
}

/// The port for OBEX in the answer of SDP: an L2CAP port (0x0100), and then OBEX (0x0008) over it.
fn portIn(answer: []const u8) ?u16 {
    const before = [_]u8{ 0x19, 0x01, 0x00, 0x09 };
    const after = [_]u8{ 0x35, 0x03, 0x19, 0x00, 0x08 };
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, answer, from, &before)) |at| : (from = at + 1) {
        const port = at + before.len;
        if (answer.len < port + 2 + after.len) return null;
        if (std.mem.eql(u8, answer[port + 2 ..][0..after.len], &after)) return std.mem.readInt(u16, answer[port..][0..2], .big);
    }
    return null;
}

/// Builds a packet of OBEX. Its own packets are short and always fit.
const Packet = struct {
    bytes: [128]u8 = undefined,
    length: usize = 3,

    fn add(self: *Packet, bytes: []const u8) void {
        @memcpy(self.bytes[self.length..][0..bytes.len], bytes);
        self.length += bytes.len;
    }

    /// A header with its length before the value.
    fn header(self: *Packet, id: u8, value: []const u8) void {
        var start: [3]u8 = .{ id, 0, 0 };
        std.mem.writeInt(u16, start[1..3], @intCast(value.len + 3), .big);
        self.add(&start);
        self.add(value);
    }

    fn finish(self: *Packet, operation: u8) []const u8 {
        self.bytes[0] = operation;
        std.mem.writeInt(u16, self.bytes[1..3], @intCast(self.length), .big);
        return self.bytes[0..self.length];
    }
};

const Header = struct { id: u8, value: []const u8 };

/// Takes the next header off a packet. The two high bits of its name say how long it is.
fn nextHeader(rest: *[]const u8) ?Header {
    const bytes = rest.*;
    if (bytes.len < 2) return null;
    const start: usize = if (bytes[0] < 0x80) 3 else 1;
    const length: usize = switch (bytes[0] >> 6) {
        0, 1 => if (bytes.len < 3) return null else std.mem.readInt(u16, bytes[1..3], .big),
        2 => 2,
        else => 5,
    };
    if (length < start or length > bytes.len) return null;
    rest.* = bytes[length..];
    return .{ .id = bytes[0], .value = bytes[start..length] };
}

/// What work has found out about the picture that was asked for last.
pub const Outcome = enum { nothing, cover, no_cover };

pub fn Client(comptime Link: type) type {
    return struct {
        const Self = @This();

        link: Link = .{},
        /// The phone that this is about.
        address: ?Address = null,
        step: enum { resting, finding, asking, reaching, greeting, ready, getting } = .resting,
        tries: u8 = 0,
        /// How long the present step has taken, or how long is left before the next try.
        step_ms: u32 = 0,
        rest_ms: u32 = 0,
        /// The number of this connection, which each request has to carry.
        connection: [4]u8 = undefined,
        /// The name of the picture that is asked for, or that came last.
        name_buffer: [16]u8 = undefined,
        name_length: usize = 0,
        packet: [2 * max_packet]u8 = undefined,
        filled: usize = 0,
        picture_buffer: *[max_picture]u8 = &the_picture,
        picture_length: usize = 0,

        fn enter(self: *Self, step: @FieldType(Self, "step")) void {
            self.step = step;
            self.step_ms = 0;
            self.filled = 0;
        }

        /// Gives up for now. After a few tries the phone is left alone until it connects again.
        fn fail(self: *Self) void {
            self.link.close();
            self.name_length = 0;
            self.tries +|= 1;
            self.rest_ms = retry_ms;
            self.enter(.resting);
        }

        fn open(self: *Self, port: u16, step: @FieldType(Self, "step")) void {
            self.link.close();
            self.enter(step);
            if (!self.link.open(self.address.?, port)) self.fail();
        }

        fn send(self: *Self, bytes: []const u8, step: @FieldType(Self, "step")) void {
            self.enter(step);
            if (!self.link.send(bytes)) self.fail();
        }

        fn greet(self: *Self) void {
            var packet: Packet = .{};
            packet.add(&.{ 0x10, 0 });
            packet.add(&std.mem.toBytes(std.mem.nativeToBig(u16, max_packet)));
            packet.header(obex.target, &cover_service);
            self.send(packet.finish(obex.connect), .greeting);
        }

        fn ask(self: *Self, cover: []const u8) void {
            self.name_length = cover.len;
            @memcpy(self.name_buffer[0..cover.len], cover);
            self.picture_length = 0;
            // The name goes out as UTF-16, with a zero at its end.
            var wide: [2 * (self.name_buffer.len + 1)]u8 = @splat(0);
            for (self.name(), 0..) |letter, index| wide[2 * index + 1] = letter;
            var packet: Packet = .{};
            packet.add(&.{obex.connection});
            packet.add(&self.connection);
            packet.header(obex.kind, small_picture);
            packet.header(obex.name, wide[0 .. 2 * (self.name_length + 1)]);
            self.send(packet.finish(obex.get), .getting);
        }

        /// Reads more of the packet that is on its way. The whole packet, or null when it isn't all here.
        fn receive(self: *Self) ?[]const u8 {
            const room = self.packet[self.filled..];
            const count = self.link.receive(room) catch {
                self.fail();
                return null;
            } orelse return null;
            self.filled += count;
            if (self.filled < 3) return null;
            const length = std.mem.readInt(u16, self.packet[1..3], .big);
            if (length < 3 or length > self.packet.len) {
                self.fail();
                return null;
            }
            if (self.filled < length) return null;
            self.filled = 0;
            return self.packet[0..length];
        }

        fn takeGreeting(self: *Self, packet: []const u8) void {
            // After the version, the flags and the longest packet of the phone.
            if (packet[0] != obex.success or packet.len < 7) return self.fail();
            var rest = packet[7..];
            while (nextHeader(&rest)) |header| if (header.id == obex.connection) {
                self.connection = header.value[0..4].*;
                self.tries = 0;
                return self.enter(.ready);
            };
            self.fail();
        }

        fn takePart(self: *Self, packet: []const u8) Outcome {
            var rest = packet[3..];
            while (nextHeader(&rest)) |header| {
                if (header.id != obex.body and header.id != obex.end_of_body) continue;
                if (header.value.len > self.picture_buffer.len - self.picture_length) {
                    self.fail();
                    return .no_cover;
                }
                @memcpy(self.picture_buffer[self.picture_length..][0..header.value.len], header.value);
                self.picture_length += header.value.len;
            }
            if (packet[0] == obex.go_on) {
                self.send(&.{ obex.get, 0, 3 }, .getting);
                return .nothing;
            }
            self.enter(.ready);
            return if (packet[0] == obex.success and self.picture_length > 0) .cover else .no_cover;
        }

        /// The name of the picture that was asked for last.
        pub fn name(self: *const Self) []const u8 {
            return self.name_buffer[0..self.name_length];
        }

        /// The picture, once work has said that there is a cover, and until the next one is asked for.
        pub fn picture(self: *const Self) []const u8 {
            return self.picture_buffer[0..self.picture_length];
        }

        /// How soon work wants to be called again, or null when there is no hurry.
        pub fn interval(self: *const Self) ?u32 {
            return if (self.step == .resting or self.step == .ready) null else busy_ms;
        }

        /// Goes on for the phone that plays here, or for none, and the picture that its song has.
        pub fn work(self: *Self, address: ?Address, cover: []const u8, elapsed_ms: u32) Outcome {
            // Names have seven digits.
            const wanted = cover[0..@min(cover.len, self.name_buffer.len)];
            if (!std.meta.eql(address, self.address)) {
                self.close();
                self.address = address;
            }
            if (address == null) return .nothing;
            self.step_ms +|= elapsed_ms;
            self.rest_ms -|= elapsed_ms;
            if (self.step != .resting and self.step != .ready and self.step_ms > answer_ms) self.fail();
            for (0..packets_at_once) |_| switch (self.step) {
                .resting => {
                    if (self.tries >= max_tries or self.rest_ms > 0) return .nothing;
                    self.open(sdp_port, .finding);
                },
                .finding, .reaching => switch (self.link.state()) {
                    .opening => return .nothing,
                    .failed => self.fail(),
                    .open => if (self.step == .finding) self.send(&sdp_question, .asking) else self.greet(),
                },
                .asking => {
                    const count = self.link.receive(&self.packet) catch {
                        self.fail();
                        continue;
                    } orelse return .nothing;
                    if (portIn(self.packet[0..count])) |port| {
                        self.open(port, .reaching);
                    } else {
                        // It has no covers, and won't have any later.
                        self.fail();
                        self.tries = max_tries;
                    }
                },
                .greeting => self.takeGreeting(self.receive() orelse return .nothing),
                .ready => {
                    if (wanted.len > 0 and !std.mem.eql(u8, wanted, self.name())) {
                        self.ask(wanted);
                        continue;
                    }
                    // Nothing should come now, but this is how the end of the connection shows.
                    _ = self.receive() orelse return .nothing;
                },
                .getting => {
                    const outcome = self.takePart(self.receive() orelse return .nothing);
                    if (outcome != .nothing) return outcome;
                },
            };
            return .nothing;
        }

        pub fn close(self: *Self) void {
            self.link.close();
            self.enter(.resting);
            self.address = null;
            self.tries = 0;
            self.rest_ms = 0;
            self.name_length = 0;
            self.picture_length = 0;
        }
    };
}

/// Where there is no Bluetooth that a program could use.
const NoLink = struct {
    pub fn open(_: *NoLink, _: Address, _: u16) bool {
        return false;
    }
    pub fn state(_: *NoLink) enum { opening, open, failed } {
        return .failed;
    }
    pub fn send(_: *NoLink, _: []const u8) bool {
        return false;
    }
    pub fn receive(_: *NoLink, _: []u8) !?usize {
        return error.Closed;
    }
    pub fn close(_: *NoLink) void {}
};

/// An L2CAP connection, which keeps packets apart. OBEX needs the mode that sends lost ones again.
const LinuxLink = struct {
    const linux = std.os.linux;
    const l2cap = 0;
    const options_level = 6;
    const options_name = 1;
    const retransmission = 3;

    /// struct sockaddr_l2 and struct l2cap_options of BlueZ's bluetooth/l2cap.h.
    const SocketAddress = extern struct { family: u16, port: u16, address: Address, channel: u16 = 0, kind: u8 = 0 };
    const Options = extern struct { out: u16, in: u16, flush: u16, mode: u8, check: u8, max_sent: u8, window: u16 };

    file: ?linux.fd_t = null,

    fn hasFailed(result: usize) bool {
        return linux.errno(result) != .SUCCESS;
    }

    fn setMode(file: linux.fd_t) bool {
        var options: Options = undefined;
        var length: linux.socklen_t = @sizeOf(Options);
        if (hasFailed(linux.getsockopt(file, options_level, options_name, std.mem.asBytes(&options), &length))) return false;
        options.out = max_packet;
        options.in = max_packet;
        options.mode = retransmission;
        return !hasFailed(linux.setsockopt(file, options_level, options_name, std.mem.asBytes(&options), length));
    }

    pub fn open(self: *LinuxLink, address: Address, port: u16) bool {
        const result = linux.socket(linux.AF.BLUETOOTH, linux.SOCK.SEQPACKET | linux.SOCK.NONBLOCK | linux.SOCK.CLOEXEC, l2cap);
        if (hasFailed(result)) return false;
        const file: linux.fd_t = @intCast(result);
        self.file = file;
        if (port != sdp_port and !setMode(file)) return false;
        var to: SocketAddress = .{ .family = linux.AF.BLUETOOTH, .port = std.mem.nativeToLittle(u16, port), .address = address };
        // Bluetooth sends an address from its last byte.
        std.mem.reverse(u8, &to.address);
        return switch (linux.errno(linux.connect(file, &to, @sizeOf(SocketAddress)))) {
            .SUCCESS, .INPROGRESS, .AGAIN => true,
            else => false,
        };
    }

    pub fn state(self: *LinuxLink) enum { opening, open, failed } {
        const file = self.file orelse return .failed;
        var waiting = [_]linux.pollfd{.{ .fd = file, .events = linux.POLL.OUT, .revents = 0 }};
        const ready = linux.poll(&waiting, 1, 0);
        if (hasFailed(ready)) return .failed;
        if (ready == 0) return .opening;
        var problem: i32 = 0;
        var length: linux.socklen_t = @sizeOf(i32);
        if (hasFailed(linux.getsockopt(file, linux.SOL.SOCKET, linux.SO.ERROR, std.mem.asBytes(&problem), &length)) or problem != 0) return .failed;
        return if (waiting[0].revents & linux.POLL.OUT != 0) .open else .failed;
    }

    pub fn send(self: *LinuxLink, bytes: []const u8) bool {
        const result = linux.sendto(self.file orelse return false, bytes.ptr, bytes.len, linux.MSG.NOSIGNAL, null, 0);
        return !hasFailed(result) and result == bytes.len;
    }

    /// The length of what has come, or null when nothing has.
    pub fn receive(self: *LinuxLink, buffer: []u8) !?usize {
        const result = linux.recvfrom(self.file orelse return error.Closed, buffer.ptr, buffer.len, 0, null, null);
        return switch (linux.errno(result)) {
            .SUCCESS => if (result == 0) error.Closed else result,
            .AGAIN, .INTR => null,
            else => error.Closed,
        };
    }

    pub fn close(self: *LinuxLink) void {
        if (self.file) |file| _ = linux.close(file);
        self.file = null;
    }
};

pub const PhoneCover = Client(if (builtin.os.tag == .linux) LinuxLink else NoLink);

/// A phone for the tests: it gives one picture in parts, and none for other names.
const FakePhone = struct {
    const picture = "\xFF\xD8" ++ @as([3000]u8, @splat('p')) ++ "\xFF\xD9";
    const part = 1200;

    has_covers: bool = true,
    is_there: bool = true,
    port: u16 = 0,
    opened: usize = 0,
    sent: usize = 0,
    answer: [max_packet]u8 = undefined,
    answer_length: usize = 0,

    fn reply(self: *FakePhone, code: u8, parts: []const []const u8) void {
        var length: usize = 3;
        for (parts) |each| {
            @memcpy(self.answer[length..][0..each.len], each);
            length += each.len;
        }
        self.answer[0] = code;
        std.mem.writeInt(u16, self.answer[1..3], @intCast(length), .big);
        self.answer_length = length;
    }

    pub fn open(self: *FakePhone, _: Address, port: u16) bool {
        self.port = port;
        self.opened += 1;
        return self.is_there;
    }

    pub fn state(_: *FakePhone) enum { opening, open, failed } {
        return .open;
    }

    pub fn send(self: *FakePhone, bytes: []const u8) bool {
        if (self.port == sdp_port) {
            const answer = if (self.has_covers)
                "\x07\x00\x01\x00\x2d\x00\x2a\x35\x28\x35\x26\x09\x00\x0d\x35\x21\x35\x10\x35\x06\x19\x01\x00\x09\x00\x1b\x35\x06\x19\x00\x17\x09\x01\x04\x35\x0d\x35\x06\x19\x01\x00\x09\x10\x09\x35\x03\x19\x00\x08\x00"
            else
                "\x07\x00\x01\x00\x05\x00\x02\x35\x00\x00";
            @memcpy(self.answer[0..answer.len], answer);
            self.answer_length = answer.len;
        } else if (bytes[0] == obex.connect) {
            self.reply(obex.success, &.{ "\x10\x00\x04\x00", "\xCB\x00\x00\x00\x07" });
        } else {
            if (bytes.len > 3) {
                self.sent = 0;
                std.debug.assert(std.mem.startsWith(u8, bytes[3..], "\xCB\x00\x00\x00\x07"));
                if (std.mem.indexOf(u8, bytes, "\x001\x000\x006\x00\x00") == null) {
                    self.reply(0xC4, &.{});
                    return true;
                }
            }
            const rest = picture[self.sent..];
            const length = @min(part, rest.len);
            var header: [3]u8 = .{ if (length == rest.len) obex.end_of_body else obex.body, 0, 0 };
            std.mem.writeInt(u16, header[1..3], @intCast(length + 3), .big);
            self.reply(if (length == rest.len) obex.success else obex.go_on, &.{ &header, rest[0..length] });
            self.sent += length;
        }
        return true;
    }

    /// In two halves, as a stream might bring them.
    pub fn receive(self: *FakePhone, buffer: []u8) !?usize {
        if (!self.is_there) return error.Closed;
        if (self.answer_length == 0) return null;
        const length = if (self.port == sdp_port or self.answer_length < 100) self.answer_length else self.answer_length / 2;
        @memcpy(buffer[0..length], self.answer[0..length]);
        std.mem.copyForwards(u8, &self.answer, self.answer[length..self.answer_length]);
        self.answer_length -= length;
        return length;
    }

    pub fn close(self: *FakePhone) void {
        self.answer_length = 0;
    }
};

const test_address: Address = .{ 0, 0, 0x5E, 0, 0x53, 1 };

// Too large for the stack.
var test_client: Client(FakePhone) = .{};

fn workUntilDone(wanted: []const u8) Outcome {
    for (0..100) |_| {
        const outcome = test_client.work(test_address, wanted, 10);
        if (outcome != .nothing) return outcome;
    }
    return .nothing;
}

test "the address is in the name of the device" {
    try std.testing.expectEqual(test_address, addressOf("/org/bluez/hci0/dev_00_00_5E_00_53_01").?);
    for ([_][]const u8{ "", "/sample/laptop", "/org/bluez/hci0/dev_00_00_5E", "/org/bluez/hci0/dev_00_00_5E_00_53_01/player0", "/org/bluez/hci0/dev_zz_00_5E_00_53_01" }) |path| {
        try std.testing.expectEqual(null, addressOf(path));
    }
}

test "a cover comes in parts, once for each name" {
    test_client = .{};
    try std.testing.expectEqual(.nothing, workUntilDone(""));
    // It is connected now, and gets the name only then.
    try std.testing.expectEqual(.ready, test_client.step);
    try std.testing.expectEqual(null, test_client.interval());
    try std.testing.expectEqual(.cover, workUntilDone("106"));
    try std.testing.expectEqualStrings(FakePhone.picture, test_client.picture());
    try std.testing.expectEqual(.nothing, workUntilDone("106"));
    try std.testing.expectEqual(.no_cover, workUntilDone("107"));
    try std.testing.expectEqual(.nothing, workUntilDone("107"));
    try std.testing.expectEqual(.cover, workUntilDone("106"));
    // One connection for the port and one for all pictures.
    try std.testing.expectEqual(2, test_client.link.opened);
    test_client.close();
}

test "a phone without covers is asked once, and one that is gone a few times" {
    test_client = .{ .link = .{ .has_covers = false } };
    for (0..20) |_| try std.testing.expectEqual(.nothing, workUntilDone("106"));
    try std.testing.expectEqual(1, test_client.link.opened);
    test_client.close();
    test_client.link = .{ .is_there = false };
    for (0..100) |_| try std.testing.expectEqual(.nothing, workUntilDone("106"));
    try std.testing.expectEqual(max_tries, test_client.link.opened);
    // The next connection of the phone starts anew.
    _ = test_client.work(null, "", 10);
    test_client.link = .{};
    try std.testing.expectEqual(.cover, workUntilDone("106"));
    test_client.close();
}

test "packets that make no sense end the connection, and nothing is read past them" {
    var random: std.Random.DefaultPrng = .init(7);
    test_client = .{};
    for (0..2000) |_| {
        test_client.rest_ms = 0;
        test_client.tries = 0;
        _ = test_client.work(test_address, "106", 10);
        const length = random.random().uintLessThan(usize, test_client.link.answer_length + 1);
        for (0..3) |_| if (length > 0) {
            test_client.link.answer[random.random().uintLessThan(usize, length)] = random.random().int(u8);
        };
        test_client.link.answer_length = length;
        try std.testing.expect(test_client.picture_length <= max_picture);
    }
    test_client.close();
}

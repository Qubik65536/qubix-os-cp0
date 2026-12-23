//! A small client for D-Bus, through which programs on Linux call each other. BlueZ, which runs
//! Bluetooth, is reached over it. It speaks the protocol itself, over the bus's Unix socket, so
//! the kit needs no library for it.
//!
//! Nothing here waits. The app opens the bus, sends calls and asks for messages on its ticks:
//!
//!     bus.open(io, environment);
//!     const asked = bus.call(.{ .destination = "org.bluez", .path = "/", .interface =
//!         "org.freedesktop.DBus.ObjectManager", .member = "GetManagedObjects" }, null, 5000);
//!     while (bus.next()) |message| if (message.answers(asked)) ...
//!
//! An answer that doesn't come in time is a message too: a failure with the name timed_out. A
//! message of the type call is another program that calls an object of this app: give it a reply
//! or a failure. Signals come once the app has asked for them with match.
//!
//! An app that has objects with properties, as BlueZ wants them for a service over Bluetooth, keeps
//! them in a table and lets answerFrom answer what others ask about them. With passes_files the
//! app can also hand an open file to the caller, such as one end of a pair of sockets.
//!
//! What other programs send is untrusted: every length is checked, and a message that breaks the
//! rules ends the connection. One that is larger than the buffer is skipped, and the call it
//! answers fails with too_large.

const builtin = @import("builtin");
const std = @import("std");

const Endian = std.lang.Endian;
const Map = std.process.Environ.Map;

/// Whether this system has Unix sockets that the kit can wait for.
pub const supported = switch (builtin.os.tag) {
    .linux, .macos => true,
    else => false,
};

const default_address = "/run/dbus/system_bus_socket";

/// The largest message that is read, and the most that waits to be sent. BlueZ describes every
/// device it knows in one message, at one or two kilobytes each.
pub const max_message = 256 << 10;
const max_waiting = 16 << 10;
/// The largest message that the protocol allows. A longer one is an error of the other side.
const protocol_limit = 128 << 20;
/// How deep arrays, structs and variants may nest.
const max_depth = 32;
/// Calls that wait for their answer at once.
const max_calls = 32;
/// How long the bus may take to let the app in.
const greeting_ms = 5000;
/// A write of this size fits when the socket says that there is room.
const piece_size = 1024;
/// Open files that wait to be sent at once.
const max_files = 8;

/// The names of failures that this side makes.
pub const timed_out = "qubix.TimedOut";
pub const too_large = "qubix.TooLarge";

pub const Error = error{Malformed};

fn isReady(handle: std.posix.fd_t, events: i16) bool {
    if (!supported) return false;
    var polled = [_]std.posix.pollfd{.{ .fd = handle, .events = events, .revents = 0 }};
    return (std.posix.poll(&polled, 0) catch return true) > 0;
}

fn isReadable(handle: std.posix.fd_t) bool {
    return supported and isReady(handle, std.posix.POLL.IN);
}

fn isWritable(handle: std.posix.fd_t) bool {
    return supported and isReady(handle, std.posix.POLL.OUT);
}

/// The room for one open file beside the bytes of a write.
const control_size = if (supported) std.Io.net.cmsg.space(@sizeOf(std.posix.fd_t)) else 0;
const Control = struct { bytes: [control_size]u8 align(std.Io.net.cmsg_align) = undefined };

/// Writes the note for the kernel that a file goes along.
fn attach(control: *Control, handle: std.posix.fd_t) []const u8 {
    if (!supported) return "";
    const net = std.Io.net;
    const header: *align(net.cmsg_align) std.posix.cmsghdr = @ptrCast(&control.bytes);
    header.* = .{ .len = net.cmsg.len(@sizeOf(std.posix.fd_t)), .level = std.posix.SOL.SOCKET, .type = std.posix.SCM.RIGHTS };
    @memcpy(net.cmsg.data(header), std.mem.asBytes(&handle));
    return &control.bytes;
}

fn closeFile(io: std.Io, handle: std.posix.fd_t) void {
    if (!supported) return;
    const file: std.Io.File = .{ .handle = handle, .flags = .{ .nonblocking = false } };
    file.close(io);
}

fn alignmentOf(code: u8) Error!usize {
    return switch (code) {
        'y', 'g', 'v' => 1,
        'n', 'q' => 2,
        'b', 'i', 'u', 's', 'o', 'a', 'h' => 4,
        'x', 't', 'd', '(', '{' => 8,
        else => error.Malformed,
    };
}

/// The length of the first whole type of a signature, such as 5 for "a{sv}u".
fn typeLength(signature: []const u8, depth: usize) Error!usize {
    if (signature.len == 0 or depth > max_depth) return error.Malformed;
    switch (signature[0]) {
        'a' => return 1 + try typeLength(signature[1..], depth + 1),
        '(', '{' => |open| {
            const close: u8 = if (open == '(') ')' else '}';
            var at: usize = 1;
            while (at < signature.len and signature[at] != close) at += try typeLength(signature[at..], depth + 1);
            if (at >= signature.len or at == 1) return error.Malformed;
            return at + 1;
        },
        else => |code| {
            _ = try alignmentOf(code);
            return 1;
        },
    }
}

/// Reads the values of a body, in order. Every read checks that there is so much left.
pub const Reader = struct {
    bytes: []const u8,
    at: usize = 0,
    end: usize,
    endian: Endian = .little,

    pub fn init(bytes: []const u8, endian: Endian) Reader {
        return .{ .bytes = bytes, .end = bytes.len, .endian = endian };
    }

    /// Whether an array has more elements.
    pub fn more(self: *const Reader) bool {
        return self.at < self.end;
    }

    fn take(self: *Reader, count: usize) Error![]const u8 {
        if (count > self.end - self.at) return error.Malformed;
        defer self.at += count;
        return self.bytes[self.at..][0..count];
    }

    /// Goes to the next multiple of the alignment, as before a struct.
    pub fn alignTo(self: *Reader, alignment: usize) Error!void {
        const aligned = std.mem.alignForward(usize, self.at, alignment);
        if (aligned > self.end) return error.Malformed;
        self.at = aligned;
    }

    pub fn int(self: *Reader, comptime T: type) Error!T {
        const size = @divExact(@typeInfo(T).int.bits, 8);
        try self.alignTo(size);
        return std.mem.readInt(T, (try self.take(size))[0..size], self.endian);
    }

    pub fn boolean(self: *Reader) Error!bool {
        return switch (try self.int(u32)) {
            0 => false,
            1 => true,
            else => error.Malformed,
        };
    }

    /// A string or an object path.
    pub fn string(self: *Reader) Error![]const u8 {
        const length = try self.int(u32);
        const text = try self.take(length);
        if ((try self.take(1))[0] != 0) return error.Malformed;
        return text;
    }

    pub fn signature(self: *Reader) Error![]const u8 {
        const length = (try self.take(1))[0];
        const text = try self.take(length);
        if ((try self.take(1))[0] != 0) return error.Malformed;
        return text;
    }

    /// The elements of an array, to read while more(). The alignment is that of an element: 8
    /// for a struct or an entry of a dictionary, 4 for strings.
    pub fn array(self: *Reader, alignment: usize) Error!Reader {
        const length = try self.int(u32);
        try self.alignTo(alignment);
        if (length > self.end - self.at) return error.Malformed;
        var elements = self.*;
        self.at += length;
        elements.end = self.at;
        return elements;
    }

    fn skipOne(self: *Reader, of: []const u8, depth: usize) Error!void {
        if (depth > max_depth) return error.Malformed;
        switch (of[0]) {
            's', 'o' => _ = try self.string(),
            'g' => _ = try self.signature(),
            'v' => {
                const inner = try self.signature();
                if (try typeLength(inner, depth) != inner.len) return error.Malformed;
                try self.skipOne(inner, depth + 1);
            },
            'a' => _ = try self.array(try alignmentOf(of[1])),
            '(', '{' => {
                try self.alignTo(8);
                try self.skipAll(of[1 .. of.len - 1], depth + 1);
            },
            else => |code| {
                const size = try alignmentOf(code);
                try self.alignTo(size);
                _ = try self.take(size);
            },
        }
    }

    fn skipAll(self: *Reader, of: []const u8, depth: usize) Error!void {
        var at: usize = 0;
        while (at < of.len) {
            const length = try typeLength(of[at..], depth);
            try self.skipOne(of[at..][0..length], depth);
            at += length;
        }
    }

    /// Passes over values of these types.
    pub fn skip(self: *Reader, of: []const u8) Error!void {
        return self.skipAll(of, 0);
    }

    pub fn variant(self: *Reader) Error!Variant {
        const kind = try self.signature();
        if (try typeLength(kind, 0) != kind.len) return error.Malformed;
        var value = self.*;
        try self.skipOne(kind, 0);
        value.end = self.at;
        return .{ .kind = kind, .value = value };
    }
};

/// A value that says its own type. Asked for as another type than it has, it gives null.
pub const Variant = struct {
    kind: []const u8,
    value: Reader,

    fn is(self: *const Variant, kind: []const u8) bool {
        return std.mem.eql(u8, self.kind, kind);
    }

    pub fn string(self: Variant) ?[]const u8 {
        var value = self.value;
        return if (self.is("s") or self.is("o")) value.string() catch null else null;
    }

    pub fn boolean(self: Variant) ?bool {
        var value = self.value;
        return if (self.is("b")) value.boolean() catch null else null;
    }

    /// A whole number of any type, but not a negative one.
    pub fn number(self: Variant) ?u64 {
        var value = self.value;
        const signed: i64 = switch (if (self.kind.len == 1) self.kind[0] else return null) {
            'y' => return (value.take(1) catch return null)[0],
            'q' => return value.int(u16) catch null,
            'u' => return value.int(u32) catch null,
            't' => return value.int(u64) catch null,
            'n' => value.int(i16) catch return null,
            'i' => value.int(i32) catch return null,
            'x' => value.int(i64) catch return null,
            else => return null,
        };
        return if (signed < 0) null else @intCast(signed);
    }

    /// The entries of a dictionary from names to variants, to read with nextEntry.
    pub fn dictionary(self: Variant) ?Reader {
        var value = self.value;
        return if (self.is("a{sv}")) value.array(8) catch null else null;
    }
};

pub const Entry = struct { name: []const u8, value: Variant };

/// The next entry of a dictionary from names to variants, as properties are sent: a{sv}.
pub fn nextEntry(entries: *Reader) Error!?Entry {
    if (!entries.more()) return null;
    try entries.alignTo(8);
    const name = try entries.string();
    return .{ .name = name, .value = try entries.variant() };
}

/// A value of a property of this app.
pub const Value = union(enum) {
    boolean: bool,
    small: u16,
    number: u32,
    text: []const u8,
    /// The name of an object.
    path: []const u8,
    texts: []const []const u8,
    bytes: []const u8,
};

pub const Property = struct { name: []const u8, value: Value };
pub const Interface = struct { name: []const u8, properties: []const Property = &.{} };

/// An object of this app, for Bus.answerFrom.
pub const Object = struct {
    path: []const u8,
    interfaces: []const Interface,

    fn find(self: *const Object, name: []const u8) ?*const Interface {
        for (self.interfaces) |*interface| if (std.mem.eql(u8, interface.name, name)) return interface;
        return null;
    }

    fn isBelow(self: *const Object, path: []const u8) bool {
        if (std.mem.eql(u8, path, "/")) return self.path.len > 1;
        return self.path.len > path.len and std.mem.startsWith(u8, self.path, path) and self.path[path.len] == '/';
    }
};

/// Writes the values of a body, in order. What doesn't fit sets overflowed, and then the
/// message isn't sent.
pub const Writer = struct {
    buffer: []u8,
    length: usize = 0,
    overflowed: bool = false,

    fn append(self: *Writer, bytes: []const u8) void {
        if (bytes.len > self.buffer.len - self.length) {
            self.overflowed = true;
            return;
        }
        @memcpy(self.buffer[self.length..][0..bytes.len], bytes);
        self.length += bytes.len;
    }

    pub fn alignTo(self: *Writer, alignment: usize) void {
        const zeros: [8]u8 = @splat(0);
        self.append(zeros[0 .. std.mem.alignForward(usize, self.length, alignment) - self.length]);
    }

    pub fn int(self: *Writer, comptime T: type, value: T) void {
        const size = @divExact(@typeInfo(T).int.bits, 8);
        self.alignTo(size);
        var bytes: [size]u8 = undefined;
        std.mem.writeInt(T, &bytes, value, .little);
        self.append(&bytes);
    }

    pub fn boolean(self: *Writer, value: bool) void {
        self.int(u32, @intFromBool(value));
    }

    pub fn string(self: *Writer, text: []const u8) void {
        self.int(u32, @intCast(text.len));
        self.append(text);
        self.append("\x00");
    }

    pub fn signature(self: *Writer, text: []const u8) void {
        self.append(&.{@intCast(text.len)});
        self.append(text);
        self.append("\x00");
    }

    /// Starts an array whose elements have this alignment. Give what it returns to endArray.
    pub fn array(self: *Writer, alignment: usize) [2]usize {
        self.int(u32, 0);
        const length_at = self.length -| 4;
        self.alignTo(alignment);
        return .{ length_at, self.length };
    }

    pub fn endArray(self: *Writer, started: [2]usize) void {
        if (self.overflowed) return;
        std.mem.writeInt(u32, self.buffer[started[0]..][0..4], @intCast(self.length - started[1]), .little);
    }

    pub fn variantBoolean(self: *Writer, value: bool) void {
        self.signature("b");
        self.boolean(value);
    }

    pub fn variantNumber(self: *Writer, value: u32) void {
        self.signature("u");
        self.int(u32, value);
    }

    pub fn variantString(self: *Writer, value: []const u8) void {
        self.signature("s");
        self.string(value);
    }

    /// An array of bytes.
    pub fn byteArray(self: *Writer, value: []const u8) void {
        self.int(u32, @intCast(value.len));
        self.append(value);
    }

    pub fn variant(self: *Writer, value: Value) void {
        switch (value) {
            .boolean => |on| self.variantBoolean(on),
            .number => |number| self.variantNumber(number),
            .text => |text| self.variantString(text),
            .small => |number| {
                self.signature("q");
                self.int(u16, number);
            },
            .path => |path| {
                self.signature("o");
                self.string(path);
            },
            .bytes => |all| {
                self.signature("ay");
                self.byteArray(all);
            },
            .texts => |texts| {
                self.signature("as");
                const started = self.array(4);
                for (texts) |text| self.string(text);
                self.endArray(started);
            },
        }
    }

    /// Properties with their values, as they are sent: a{sv}.
    pub fn dictionary(self: *Writer, properties: []const Property) void {
        const started = self.array(8);
        for (properties) |property| {
            self.alignTo(8);
            self.string(property.name);
            self.variant(property.value);
        }
        self.endArray(started);
    }
};

pub const Type = enum(u8) { invalid, call, reply, failure, signal, _ };

const no_reply_expected = 1;

/// The longest name on the bus.
const max_name = 255;

/// Someone who called an object of this app and waits for the answer.
pub const Caller = struct {
    serial: u32,
    wants_reply: bool,
    name: [max_name]u8 = undefined,
    length: u8,
};

/// A message as it arrived. Its texts live until the next call of Bus.next.
pub const Message = struct {
    type: Type,
    serial: u32,
    /// The call that a reply or a failure answers.
    reply_to: u32 = 0,
    sender: []const u8 = "",
    path: []const u8 = "",
    interface: []const u8 = "",
    member: []const u8 = "",
    /// The name of a failure, such as org.freedesktop.DBus.Error.ServiceUnknown.
    problem: []const u8 = "",
    signature: []const u8 = "",
    bytes: []const u8 = "",
    endian: Endian = .little,
    wants_reply: bool = false,

    pub fn answers(self: *const Message, serial: u32) bool {
        return serial != 0 and self.reply_to == serial and (self.type == .reply or self.type == .failure);
    }

    pub fn isFailure(self: *const Message, name: []const u8) bool {
        return self.type == .failure and std.mem.eql(u8, self.problem, name);
    }

    /// Whether this is a call or a signal of this interface and name.
    pub fn is(self: *const Message, interface: []const u8, member: []const u8) bool {
        return std.mem.eql(u8, self.interface, interface) and std.mem.eql(u8, self.member, member);
    }

    /// The body, when it has these types. Otherwise the other side isn't what the app expects.
    pub fn body(self: *const Message, signature: []const u8) Error!Reader {
        if (!std.mem.eql(u8, self.signature, signature)) return error.Malformed;
        return .init(self.bytes, self.endian);
    }

    /// Who to answer, to keep when the answer comes later, as after a question to the user.
    pub fn caller(self: *const Message) Caller {
        var kept: Caller = .{ .serial = self.serial, .wants_reply = self.wants_reply, .length = @intCast(@min(self.sender.len, max_name)) };
        @memcpy(kept.name[0..kept.length], self.sender[0..kept.length]);
        return kept;
    }
};

/// What a message is for. A call has a destination, a path and a member.
pub const Target = struct {
    destination: []const u8 = "",
    path: []const u8 = "",
    interface: []const u8 = "",
    member: []const u8 = "",
    /// The types of the body, such as "ssv".
    signature: []const u8 = "",
};

const fixed_header = 16;

const Header = struct {
    endian: Endian,
    fields: usize,
    body: usize,

    fn parse(bytes: *const [fixed_header]u8) Error!Header {
        const endian: Endian = switch (bytes[0]) {
            'l' => .little,
            'B' => .big,
            else => return error.Malformed,
        };
        if (bytes[3] != 1) return error.Malformed;
        const header: Header = .{ .endian = endian, .fields = std.mem.readInt(u32, bytes[12..16], endian), .body = std.mem.readInt(u32, bytes[4..8], endian) };
        if (header.fields > protocol_limit or header.body > protocol_limit) return error.Malformed;
        return header;
    }

    /// Where the body starts: the fields are filled up to a multiple of 8.
    fn start(self: Header) usize {
        return fixed_header + std.mem.alignForward(usize, self.fields, 8);
    }
};

/// Reads a message. The bytes have the whole header, and the body unless has_body is false.
fn parse(bytes: []const u8, header: Header, has_body: bool) Error!Message {
    var message: Message = .{
        .type = @fromBackingInt(bytes[1]),
        .serial = std.mem.readInt(u32, bytes[8..12], header.endian),
        .endian = header.endian,
        .wants_reply = bytes[1] == @backingInt(Type.call) and bytes[2] & no_reply_expected == 0,
    };
    if (message.serial == 0) return error.Malformed;
    var fields: Reader = .{ .bytes = bytes, .at = fixed_header, .end = fixed_header + header.fields, .endian = header.endian };
    while (fields.more()) {
        try fields.alignTo(8);
        const code = (try fields.take(1))[0];
        const value = try fields.variant();
        const text: ?*[]const u8 = switch (code) {
            1 => &message.path,
            2 => &message.interface,
            3 => &message.member,
            4 => &message.problem,
            7 => &message.sender,
            else => null,
        };
        if (text) |found| found.* = value.string() orelse return error.Malformed;
        if (code == 5) message.reply_to = std.math.cast(u32, value.number() orelse return error.Malformed) orelse return error.Malformed;
        if (code == 8) {
            var of = value.value;
            if (!value.is("g")) return error.Malformed;
            message.signature = try of.signature();
        }
    }
    if (has_body) message.bytes = bytes[header.start()..][0..header.body];
    return message;
}

fn writeField(writer: *Writer, code: u8, kind: []const u8, text: []const u8) void {
    if (text.len == 0) return;
    writer.alignTo(8);
    writer.append(&.{code});
    writer.signature(kind);
    if (kind[0] == 'g') writer.signature(text) else writer.string(text);
}

const Kind = struct { type: Type, serial: u32, reply_to: u32 = 0, files: u32 = 0, problem: []const u8 = "", sender: []const u8 = "" };

/// Writes a whole message into the buffer. Null when it doesn't fit.
fn compose(buffer: []u8, kind: Kind, target: Target, body: []const u8) ?[]const u8 {
    var writer: Writer = .{ .buffer = buffer };
    writer.append(&.{ 'l', @backingInt(kind.type), 0, 1 });
    writer.int(u32, @intCast(body.len));
    writer.int(u32, kind.serial);
    const fields = writer.array(8);
    writeField(&writer, 1, "o", target.path);
    writeField(&writer, 2, "s", target.interface);
    writeField(&writer, 3, "s", target.member);
    writeField(&writer, 4, "s", kind.problem);
    if (kind.reply_to != 0) {
        writer.alignTo(8);
        writer.append(&.{5});
        writer.variantNumber(kind.reply_to);
    }
    writeField(&writer, 6, "s", target.destination);
    writeField(&writer, 7, "s", kind.sender);
    writeField(&writer, 8, "g", target.signature);
    if (kind.files != 0) {
        writer.alignTo(8);
        writer.append(&.{9});
        writer.variantNumber(kind.files);
    }
    writer.endArray(fields);
    writer.alignTo(8);
    writer.append(body);
    return if (writer.overflowed) null else buffer[0..writer.length];
}

/// Why there is no connection.
pub const Problem = enum {
    /// Nothing listens at the address, as on a computer without D-Bus.
    no_bus,
    /// The bus doesn't let this user in.
    refused,
    /// The connection ended, or the other side broke the rules.
    lost,
};

/// The longest name that a socket can have.
const max_socket_name = if (supported) @typeInfo(@FieldType(std.posix.sockaddr.un, "path")).array.len - 1 else 0;

/// The address of the bus: the first Unix socket in DBUS_SYSTEM_BUS_ADDRESS, when it is set.
fn socketPath(environment: *const Map) ?[]const u8 {
    const given = environment.get("DBUS_SYSTEM_BUS_ADDRESS") orelse return default_address;
    var addresses = std.mem.tokenizeScalar(u8, given, ';');
    while (addresses.next()) |address| {
        if (!std.mem.startsWith(u8, address, "unix:")) continue;
        var parts = std.mem.splitScalar(u8, address["unix:".len..], ',');
        while (parts.next()) |part| if (std.mem.startsWith(u8, part, "path=")) return part["path=".len..];
    }
    return null;
}

/// The address of a socket. A name needs a place in the system's field of 108 bytes, or 104 on macOS, with a zero at its end.
/// Zig 0.17 lets longer ones through, and then stops the program where the field is shorter.
fn addressOf(path: []const u8) error{ EmptyName, NameTooLong }!std.Io.net.UnixAddress {
    if (path.len == 0) return error.EmptyName;
    if (path.len > max_socket_name) return error.NameTooLong;
    return .init(path);
}

fn userId() u32 {
    return switch (builtin.os.tag) {
        .linux => std.os.linux.geteuid(),
        .macos => std.c.geteuid(),
        else => 0,
    };
}

const bus_name = "org.freedesktop.DBus";
const objects_interface = "org.freedesktop.DBus.ObjectManager";
const properties_interface = "org.freedesktop.DBus.Properties";
const bus_path = "/org/freedesktop/DBus";

/// A connection to the bus. Large, so keep it in a static variable.
pub const Bus = struct {
    io: ?std.Io = null,
    state: enum { closed, authenticating, greeting, ready } = .closed,
    problem: ?Problem = null,
    connection: ?std.Io.net.Stream = null,
    opened_ms: i64 = 0,
    /// Ask the bus to pass open files too, for replyWithFile. Set it before open.
    passes_files: bool = false,
    /// The bus has been asked about files, and has agreed.
    has_asked_files: bool = false,
    can_pass_files: bool = false,

    waiting: [max_waiting]u8 = undefined,
    waiting_length: usize = 0,
    /// Bytes at the start of the line that may go out. The rest waits until the bus has let the
    /// app in.
    allowed: usize = 0,
    /// Open files that go out with the byte at their place in the line, in order.
    files: [max_files]File = undefined,
    file_count: usize = 0,

    received: [max_message]u8 align(8) = undefined,
    received_length: usize = 0,
    /// The size of the message that next returned last, which goes with the next call.
    used: usize = 0,
    /// Bytes of a message larger than the buffer that are still to come.
    skipping: usize = 0,

    last_serial: u32 = 0,
    hello: u32 = 0,
    calls: [max_calls]Call = undefined,
    call_count: usize = 0,

    const Call = struct { serial: u32, deadline_ms: i64 };
    const File = struct { handle: std.posix.fd_t, at: usize };

    fn now(self: *const Bus) i64 {
        return std.Io.Clock.awake.now(self.io.?).toMilliseconds();
    }

    fn end(self: *Bus, problem: ?Problem) void {
        if (self.connection) |connection| connection.close(self.io.?);
        self.connection = null;
        self.state = .closed;
        self.problem = problem;
        for (self.files[0..self.file_count]) |file| closeFile(self.io.?, file.handle);
        self.file_count = 0;
        self.has_asked_files = false;
        self.can_pass_files = false;
        self.waiting_length = 0;
        self.allowed = 0;
        self.received_length = 0;
        self.used = 0;
        self.skipping = 0;
        self.call_count = 0;
        self.hello = 0;
    }

    pub fn close(self: *Bus) void {
        self.end(null);
    }

    /// Sends what the socket has room for.
    fn flush(self: *Bus) void {
        const connection = self.connection orelse return;
        const limit = if (self.state == .authenticating) self.allowed else self.waiting_length;
        var sent: usize = 0;
        while (sent < limit and isWritable(connection.socket.handle)) {
            var stop = @min(limit, sent + piece_size);
            var writer = connection.writer(self.io.?, &.{});
            var control: Control = .{};
            const has_file = self.file_count > 0 and self.files[0].at == sent;
            if (has_file) writer.control = attach(&control, self.files[0].handle);
            // A file goes out with the first byte of its message.
            for (self.files[0..self.file_count]) |file| if (file.at > sent) {
                stop = @min(stop, file.at);
            };
            // A connection that is gone shows when it is read.
            writer.interface.writeAll(self.waiting[sent..stop]) catch break;
            sent = stop;
            if (has_file) {
                closeFile(self.io.?, self.files[0].handle);
                self.file_count -= 1;
                std.mem.copyForwards(File, self.files[0..self.file_count], self.files[1..][0..self.file_count]);
            }
        }
        for (self.files[0..self.file_count]) |*file| file.at -= sent;
        std.mem.copyForwards(u8, &self.waiting, self.waiting[sent..self.waiting_length]);
        self.waiting_length -= sent;
        self.allowed -|= sent;
    }

    /// Puts bytes in front of all that waits.
    fn putFirst(self: *Bus, bytes: []const u8) void {
        if (bytes.len > self.waiting.len - self.waiting_length) return self.end(.lost);
        std.mem.copyBackwards(u8, self.waiting[bytes.len..], self.waiting[0..self.waiting_length]);
        @memcpy(self.waiting[0..bytes.len], bytes);
        for (self.files[0..self.file_count]) |*file| file.at += bytes.len;
        self.waiting_length += bytes.len;
        self.allowed = bytes.len;
    }

    fn nextSerial(self: *Bus) u32 {
        self.last_serial = @max(1, self.last_serial +% 1);
        return self.last_serial;
    }

    /// Puts a message in the line. False when there is no room: then the bus has stopped reading.
    fn send(self: *Bus, kind: Kind, target: Target, body: ?*const Writer) bool {
        if (self.connection == null) return false;
        if (body) |values| if (values.overflowed) return false;
        const written = compose(self.waiting[self.waiting_length..], kind, target, if (body) |values| values.buffer[0..values.length] else "") orelse return false;
        self.waiting_length += written.len;
        self.flush();
        return true;
    }

    /// Connects. Calls may follow at once: they go out when the bus has let the app in.
    pub fn open(self: *Bus, io: std.Io, environment: *const Map) void {
        self.io = io;
        self.end(.no_bus);
        if (!supported) return;
        const path = socketPath(environment) orelse return;
        const address = addressOf(path) catch |err| {
            std.log.info("dbus: {s}: {t}, a socket's name has 1 to {d} bytes", .{ path, err, max_socket_name });
            return;
        };
        self.connection = address.connect(io) catch |err| {
            std.log.info("dbus: {s}: {t}", .{ path, err });
            return;
        };
        self.problem = null;
        self.state = .authenticating;
        self.opened_ms = self.now();
        // The number of the user, as text, in hexadecimal digits.
        var number: [16]u8 = undefined;
        var line: [64]u8 = undefined;
        const user = std.fmt.bufPrint(&number, "{d}", .{userId()}) catch unreachable;
        self.putFirst(std.fmt.bufPrint(&line, "\x00AUTH EXTERNAL {x}\r\n", .{user}) catch unreachable);
        self.flush();
    }

    /// Calls a method. Returns the number that its answer will carry, for Message.answers, or 0
    /// when it can't be sent.
    pub fn call(self: *Bus, target: Target, body: ?*const Writer, timeout_ms: u32) u32 {
        if (self.state == .closed or self.call_count == max_calls) return 0;
        const serial = self.nextSerial();
        if (!self.send(.{ .type = .call, .serial = serial }, target, body)) return 0;
        self.calls[self.call_count] = .{ .serial = serial, .deadline_ms = self.now() + timeout_ms };
        self.call_count += 1;
        return serial;
    }

    /// Answers a call to an object of this app.
    pub fn reply(self: *Bus, to: *const Caller, signature: []const u8, body: ?*const Writer) void {
        if (!to.wants_reply) return;
        _ = self.send(.{ .type = .reply, .serial = self.nextSerial(), .reply_to = to.serial }, .{ .destination = to.name[0..to.length], .signature = signature }, body);
    }

    /// Answers a call with an open file, which the signature names "h" and the body numbers 0.
    /// The file is the bus's from here on: it closes it once it is sent. False when files can't be
    /// passed: then the call still needs a failure.
    pub fn replyWithFile(self: *Bus, to: *const Caller, signature: []const u8, body: *const Writer, handle: std.posix.fd_t) bool {
        const is_possible = self.can_pass_files and self.file_count < max_files and to.wants_reply;
        if (is_possible) {
            // In the line before the message, as sending it may already take it along.
            self.files[self.file_count] = .{ .handle = handle, .at = self.waiting_length };
            self.file_count += 1;
            if (self.send(.{ .type = .reply, .serial = self.nextSerial(), .reply_to = to.serial, .files = 1 }, .{ .destination = to.name[0..to.length], .signature = signature }, body)) return true;
            self.file_count -= 1;
        }
        closeFile(self.io.?, handle);
        return false;
    }

    /// Answers a call with a failure, such as org.bluez.Error.Rejected.
    pub fn fail(self: *Bus, to: *const Caller, name: []const u8, words: []const u8) void {
        if (!to.wants_reply) return;
        var buffer: [256]u8 = undefined;
        var body: Writer = .{ .buffer = &buffer };
        body.string(words);
        _ = self.send(.{ .type = .failure, .serial = self.nextSerial(), .reply_to = to.serial, .problem = name }, .{ .destination = to.name[0..to.length], .signature = "s" }, &body);
    }

    /// Answers a call about the app's objects: which there are below the path of the call, and
    /// what their properties are. False when it asks for something else.
    pub fn answerFrom(self: *Bus, message: *const Message, all: []const Object) bool {
        const to = message.caller();
        var buffer: [max_waiting / 2]u8 = undefined;
        var written: Writer = .{ .buffer = &buffer };
        if (message.is(objects_interface, "GetManagedObjects")) {
            const paths = written.array(8);
            for (all) |*object| if (object.isBelow(message.path)) {
                written.alignTo(8);
                written.string(object.path);
                const interfaces = written.array(8);
                for (object.interfaces) |interface| {
                    written.alignTo(8);
                    written.string(interface.name);
                    written.dictionary(interface.properties);
                }
                written.endArray(interfaces);
            };
            written.endArray(paths);
            self.reply(&to, "a{oa{sa{sv}}}", &written);
            return true;
        }
        if (!std.mem.eql(u8, message.interface, properties_interface)) return false;
        const object = for (all) |*each| {
            if (std.mem.eql(u8, each.path, message.path)) break each;
        } else return false;
        if (std.mem.eql(u8, message.member, "Set")) {
            self.fail(&to, "org.freedesktop.DBus.Error.PropertyReadOnly", "read only");
            return true;
        }
        const is_one = std.mem.eql(u8, message.member, "Get");
        if (!is_one and !std.mem.eql(u8, message.member, "GetAll")) return false;
        var asked = message.body(if (is_one) "ss" else "s") catch return false;
        const interface = object.find(asked.string() catch return false) orelse {
            self.fail(&to, "org.freedesktop.DBus.Error.UnknownInterface", "no such interface");
            return true;
        };
        if (!is_one) {
            written.dictionary(interface.properties);
            self.reply(&to, "a{sv}", &written);
            return true;
        }
        const name = asked.string() catch return false;
        for (interface.properties) |property| if (std.mem.eql(u8, property.name, name)) {
            written.variant(property.value);
            self.reply(&to, "v", &written);
            return true;
        };
        self.fail(&to, "org.freedesktop.DBus.Error.UnknownProperty", "no such property");
        return true;
    }

    /// Asks for the signals that a rule describes, such as "type='signal',sender='org.bluez'".
    pub fn match(self: *Bus, rule: []const u8) void {
        var buffer: [512]u8 = undefined;
        var body: Writer = .{ .buffer = &buffer };
        body.string(rule);
        _ = self.call(.{ .destination = bus_name, .path = bus_path, .interface = bus_name, .member = "AddMatch", .signature = "s" }, &body, greeting_ms);
    }

    fn drop(self: *Bus, count: usize) void {
        std.mem.copyForwards(u8, &self.received, self.received[count..self.received_length]);
        self.received_length -= count;
    }

    /// Takes the bus's answer to the authentication, and says hello, which gives the app its
    /// name. What was called meanwhile goes out after it. False when the answer hasn't come.
    fn greet(self: *Bus) bool {
        const line_end = std.mem.indexOf(u8, self.received[0..self.received_length], "\r\n") orelse {
            if (self.received_length > 512) self.end(.lost);
            return false;
        };
        const line = self.received[0..line_end];
        const is_accepted = std.mem.startsWith(u8, line, "OK ");
        // A bus that can't pass files says so with an error, and the app goes on without.
        if (self.has_asked_files) self.can_pass_files = std.mem.eql(u8, line, "AGREE_UNIX_FD");
        self.drop(line_end + 2);
        if (!is_accepted and !self.has_asked_files) {
            self.end(.refused);
            return true;
        }
        if (self.passes_files and !self.has_asked_files) {
            self.has_asked_files = true;
            self.putFirst("NEGOTIATE_UNIX_FD\r\n");
            self.flush();
            return true;
        }
        self.hello = self.nextSerial();
        const begin = "BEGIN\r\n";
        var buffer: [256]u8 = undefined;
        buffer[0..begin.len].* = begin.*;
        const hello = compose(buffer[begin.len..], .{ .type = .call, .serial = self.hello }, .{ .destination = bus_name, .path = bus_path, .interface = bus_name, .member = "Hello" }, "").?;
        self.state = .greeting;
        self.putFirst(buffer[0 .. begin.len + hello.len]);
        self.flush();
        return true;
    }

    /// Reads what has come. False when nothing has.
    fn receive(self: *Bus) bool {
        const connection = self.connection orelse return false;
        if (self.received_length == self.received.len or !isReadable(connection.socket.handle)) return false;
        var free = [_][]u8{self.received[self.received_length..]};
        const read = connection.readWithControl(self.io.?, &free, &.{}) catch null;
        const count = if (read) |result| result.data_len else 0;
        if (count == 0) {
            self.end(if (self.state == .ready) .lost else .refused);
            return false;
        }
        self.received_length += count;
        return true;
    }

    /// Whether a call with this number waited for its answer. It no longer does.
    fn forget(self: *Bus, serial: u32) bool {
        for (self.calls[0..self.call_count], 0..) |each, index| if (each.serial == serial) {
            self.call_count -= 1;
            self.calls[index] = self.calls[self.call_count];
            return true;
        };
        return false;
    }

    /// The first message in the buffer, if it is whole.
    fn take(self: *Bus) Error!?Message {
        if (self.skipping > 0) {
            const count = @min(self.skipping, self.received_length);
            self.drop(count);
            self.skipping -= count;
        }
        if (self.received_length < fixed_header) return null;
        const header = try Header.parse(self.received[0..fixed_header]);
        const size = header.start() + header.body;
        if (size <= self.received.len) {
            if (self.received_length < size) return null;
            self.used = size;
            return try parse(self.received[0..size], header, true);
        }
        // Too large: only its header is read, to know which call it answers.
        if (header.start() > self.received.len) return error.Malformed;
        if (self.received_length < header.start()) return null;
        var message = try parse(self.received[0..header.start()], header, false);
        std.log.info("dbus: skipped a message of {d} bytes", .{size});
        self.used = @min(self.received_length, size);
        self.skipping = size - self.used;
        message.type = if (message.type == .reply) .failure else .invalid;
        message.problem = too_large;
        message.signature = "";
        return message;
    }

    /// A call whose answer is late, as the failure that it is.
    fn overdue(self: *Bus) ?Message {
        if (self.connection == null) return null;
        const time = self.now();
        for (self.calls[0..self.call_count]) |each| if (time >= each.deadline_ms) {
            _ = self.forget(each.serial);
            return .{ .type = .failure, .serial = 0, .reply_to = each.serial, .problem = timed_out };
        };
        return null;
    }

    /// Whether a message is for the app. The hello, late answers and pings are settled here.
    fn isWanted(self: *Bus, message: *const Message) bool {
        switch (message.type) {
            .reply, .failure => {
                if (message.answers(self.hello)) {
                    if (message.type == .failure) self.end(.refused) else self.state = .ready;
                    self.hello = 0;
                    return false;
                }
                return self.forget(message.reply_to);
            },
            .call => {
                if (!message.is("org.freedesktop.DBus.Peer", "Ping")) return true;
                self.reply(&message.caller(), "", null);
                return false;
            },
            .signal => return true,
            else => return false,
        }
    }

    /// The next message, or null when there is none now. The one before it is gone then.
    pub fn next(self: *Bus) ?Message {
        if (!supported) return null;
        while (self.connection != null) {
            self.drop(self.used);
            self.used = 0;
            self.flush();
            if (self.state == .authenticating) {
                if (self.greet()) continue;
            } else if (self.take() catch {
                std.log.info("dbus: a message that breaks the rules", .{});
                self.end(.lost);
                return null;
            }) |message| {
                if (self.isWanted(&message)) return message;
                continue;
            }
            if (self.receive()) continue;
            if (self.connection != null and self.state != .ready and self.now() - self.opened_ms > greeting_ms) self.end(.refused);
            return self.overdue();
        }
        return null;
    }

    /// Waits until every call has its answer, but at most this long, and drops what comes. For
    /// the end of an app, which has to put something back before it goes.
    pub fn settle(self: *Bus, limit_ms: u32) void {
        if (self.connection == null) return;
        const until = self.now() + limit_ms;
        while (self.call_count > 0 and self.connection != null and self.now() < until) {
            if (self.next() == null) self.io.?.sleep(.fromMilliseconds(2), .awake) catch return;
        }
    }
};

var stand_in_buffer: if (builtin.is_test) [64 << 10]u8 else void = undefined;

/// The other side, for tests: it lets one app in, reads what it sends and answers by hand. It
/// stands for the bus and for every program on it.
pub const StandIn = if (!builtin.is_test) void else struct {
    const Self = @This();

    directory: std.testing.TmpDir,
    environment: Map,
    server: std.Io.net.Server,
    stream: ?std.Io.net.Stream = null,
    is_let_in: bool = false,
    received: [64 << 10]u8 align(8) = undefined,
    received_length: usize = 0,
    used: usize = 0,
    serial: u32 = 1000,
    /// Whether this bus passes open files, and those that came.
    passes_files: bool = true,
    files: [max_files]std.posix.fd_t = undefined,
    file_count: usize = 0,

    /// Listens. The environment then has the address of this bus.
    pub fn init(self: *Self) !void {
        if (!supported) return error.SkipZigTest;
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}), .environment = .init(std.testing.allocator), .server = undefined };
        // Named from the working folder, as the whole name can be too long for a socket.
        var buffer: [128]u8 = undefined;
        const variable = try std.fmt.bufPrint(&buffer, "unix:path=.zig-cache/tmp/{s}/bus,guid=0", .{self.directory.sub_path});
        try self.environment.put("DBUS_SYSTEM_BUS_ADDRESS", variable);
        const address = try addressOf(socketPath(&self.environment).?);
        self.server = try address.listen(io, .{});
    }

    pub fn deinit(self: *Self) void {
        self.hangUp();
        self.server.deinit(std.testing.io);
        self.environment.deinit();
        self.directory.cleanup();
    }

    /// The first open file that came and wasn't taken yet. It is the caller's.
    pub fn takeFile(self: *Self) ?std.posix.fd_t {
        if (self.file_count == 0) return null;
        const handle = self.files[0];
        self.file_count -= 1;
        std.mem.copyForwards(std.posix.fd_t, self.files[0..self.file_count], self.files[1..][0..self.file_count]);
        return handle;
    }

    pub fn hangUp(self: *Self) void {
        if (self.stream) |stream| stream.close(std.testing.io);
        while (self.takeFile()) |handle| closeFile(std.testing.io, handle);
        self.stream = null;
        self.is_let_in = false;
        self.received_length = 0;
        self.used = 0;
    }

    pub fn write(self: *Self, bytes: []const u8) !void {
        var writer = self.stream.?.writer(std.testing.io, &.{});
        try writer.interface.writeAll(bytes);
    }

    fn drop(self: *Self, count: usize) void {
        std.mem.copyForwards(u8, &self.received, self.received[count..self.received_length]);
        self.received_length -= count;
    }

    /// Reads what has come. False when nothing has.
    fn receive(self: *Self) !bool {
        const io = std.testing.io;
        if (self.stream == null) {
            if (!isReadable(self.server.socket.handle)) return false;
            self.stream = try self.server.accept(io);
        }
        if (!isReadable(self.stream.?.socket.handle)) return false;
        var free = [_][]u8{self.received[self.received_length..]};
        var control: Control = .{};
        const result = try self.stream.?.readWithControl(io, &free, &control.bytes);
        var notes: std.Io.net.cmsg.Iterator = .{ .control = control.bytes[0..result.control_len] };
        // Windows passes no files between programs, and has no such notes.
        if (builtin.os.tag != .windows) while (notes.next()) |note| {
            if (note.header.type != std.posix.SCM.RIGHTS) continue;
            self.files[self.file_count] = std.mem.bytesToValue(std.posix.fd_t, note.data[0..@sizeOf(std.posix.fd_t)]);
            self.file_count += 1;
        };
        self.received_length += result.data_len;
        return result.data_len > 0;
    }

    fn send(self: *Self, kind: Kind, target: Target, body: ?*const Writer) !void {
        try self.write(compose(&stand_in_buffer, kind, target, if (body) |values| values.buffer[0..values.length] else "") orelse return error.TooLarge);
    }

    /// Answers a message of the app, as the program it is for.
    pub fn answer(self: *Self, serial: u32, signature: []const u8, body: ?*const Writer) !void {
        self.serial += 1;
        try self.send(.{ .type = .reply, .serial = self.serial, .reply_to = serial, .sender = bus_name }, .{ .signature = signature }, body);
    }

    pub fn refuse(self: *Self, serial: u32, name: []const u8) !void {
        self.serial += 1;
        try self.send(.{ .type = .failure, .serial = self.serial, .reply_to = serial, .problem = name, .sender = bus_name }, .{}, null);
    }

    /// Sends a signal of a program on the bus.
    pub fn signal(self: *Self, target: Target, body: ?*const Writer) !void {
        self.serial += 1;
        try self.send(.{ .type = .signal, .serial = self.serial, .sender = ":1.2" }, target, body);
    }

    /// Calls an object of the app. Returns the number that its answer will carry.
    pub fn call(self: *Self, target: Target, body: ?*const Writer) !u32 {
        self.serial += 1;
        try self.send(.{ .type = .call, .serial = self.serial, .sender = ":1.2" }, target, body);
        return self.serial;
    }

    /// The next message of the app, after letting it in and answering Hello and AddMatch.
    pub fn next(self: *Self) !?Message {
        while (true) {
            self.drop(self.used);
            self.used = 0;
            while (try self.receive()) {}
            const bytes = self.received[0..self.received_length];
            if (!self.is_let_in) {
                if (std.mem.indexOf(u8, bytes, "BEGIN\r\n")) |begin| {
                    self.is_let_in = true;
                    self.used = begin + "BEGIN\r\n".len;
                    continue;
                }
                if (std.mem.startsWith(u8, bytes, "\x00AUTH EXTERNAL ") and std.mem.endsWith(u8, bytes, "\r\n")) {
                    self.drop(bytes.len);
                    try self.write("OK 0123456789abcdef0123456789abcdef\r\n");
                } else if (std.mem.eql(u8, bytes, "NEGOTIATE_UNIX_FD\r\n")) {
                    self.drop(bytes.len);
                    try self.write(if (self.passes_files) "AGREE_UNIX_FD\r\n" else "ERROR not here\r\n");
                }
                return null;
            }
            if (bytes.len < fixed_header) return null;
            const header = try Header.parse(bytes[0..fixed_header]);
            const size = header.start() + header.body;
            if (bytes.len < size) return null;
            self.used = size;
            const message = try parse(bytes[0..size], header, true);
            if (message.is(bus_name, "Hello")) {
                var buffer: [64]u8 = undefined;
                var body: Writer = .{ .buffer = &buffer };
                body.string(":1.7");
                try self.answer(message.serial, "s", &body);
                continue;
            }
            if (message.is(bus_name, "AddMatch")) {
                try self.answer(message.serial, "", null);
                continue;
            }
            return message;
        }
    }
};

test "values are read as they were written, with their alignment" {
    var buffer: [256]u8 = undefined;
    var writer: Writer = .{ .buffer = &buffer };
    writer.append(&.{7});
    writer.int(u16, 300);
    writer.string("name");
    writer.boolean(true);
    const entries = writer.array(8);
    for ([_][]const u8{ "Powered", "Pairable" }, 0..) |name, index| {
        writer.alignTo(8);
        writer.string(name);
        writer.variantBoolean(index == 0);
    }
    writer.endArray(entries);
    writer.variantNumber(180);
    try std.testing.expect(!writer.overflowed);
    var reader: Reader = .init(buffer[0..writer.length], .little);
    try reader.skip("y");
    try std.testing.expectEqual(300, try reader.int(u16));
    try std.testing.expectEqualStrings("name", try reader.string());
    try std.testing.expect(try reader.boolean());
    var again = reader;
    try again.skip("a{sv}");
    var read = try reader.array(8);
    try std.testing.expectEqual(again.at, reader.at);
    const first = (try nextEntry(&read)).?;
    try std.testing.expectEqualStrings("Powered", first.name);
    try std.testing.expect(first.value.boolean().?);
    try std.testing.expectEqual(null, first.value.string());
    try std.testing.expect(!(try nextEntry(&read)).?.value.boolean().?);
    try std.testing.expectEqual(null, try nextEntry(&read));
    try std.testing.expectEqual(180, (try reader.variant()).number());
    try std.testing.expect(!reader.more());
}

test "a message of the other byte order is read" {
    // A signal with the path "/" and one number, 42.
    const bytes = "B\x04\x01\x01" ++ "\x00\x00\x00\x04" ++ "\x00\x00\x00\x09" ++ "\x00\x00\x00\x17" ++
        "\x01\x01o\x00\x00\x00\x00\x01/\x00" ++ "\x00\x00\x00\x00\x00\x00" ++ "\x08\x01g\x00\x01u\x00" ++ "\x00" ++ "\x00\x00\x00\x2a";
    const header = try Header.parse(bytes[0..fixed_header]);
    try std.testing.expectEqual(bytes.len, header.start() + header.body);
    const message = try parse(bytes, header, true);
    try std.testing.expectEqual(Type.signal, message.type);
    try std.testing.expectEqualStrings("/", message.path);
    try std.testing.expectEqual(9, message.serial);
    var body = try message.body("u");
    try std.testing.expectEqual(42, try body.int(u32));
}

test "broken values are errors, and never read past the end" {
    var prng: std.Random.DefaultPrng = .init(5);
    const random = prng.random();
    var bytes: [96]u8 align(8) = undefined;
    for (0..20_000) |_| {
        random.bytes(&bytes);
        // Small lengths, so that some of them fit.
        for (0..bytes.len / 4) |index| if (random.boolean()) std.mem.writeInt(u32, bytes[index * 4 ..][0..4], random.uintLessThan(u32, 40), .little);
        var reader: Reader = .init(&bytes, .little);
        reader.skip("a{sv}a{oa{sa{sv}}}v") catch {};
        var entries: Reader = .init(&bytes, .big);
        while (nextEntry(&entries) catch null) |entry| {
            _ = entry.value.string();
            _ = entry.value.number();
        }
        bytes[0] = 'l';
        bytes[3] = 1;
        const header = Header.parse(bytes[0..fixed_header]) catch continue;
        if (header.start() <= bytes.len) _ = parse(&bytes, header, false) catch {};
    }
    // Nested too deep, and types that don't exist.
    try std.testing.expectError(error.Malformed, typeLength(&@as([200]u8, @splat('a')), 0));
    var reader: Reader = .init(&bytes, .little);
    for ([_][]const u8{ "a", "(", "()", "z", "a{sv" }) |kind| try std.testing.expectError(error.Malformed, reader.skip(kind));
    var nested: [180]u8 = undefined;
    for (0..60) |index| nested[index * 3 ..][0..3].* = "\x01v\x00".*;
    reader = .init(&nested, .little);
    try std.testing.expectError(error.Malformed, reader.skip("v"));
}

test "a body that is too long isn't sent" {
    var buffer: [8]u8 = undefined;
    var writer: Writer = .{ .buffer = &buffer };
    const started = writer.array(8);
    writer.string("longer than that");
    writer.endArray(started);
    try std.testing.expect(writer.overflowed);
}

test "the address of the bus" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqualStrings(default_address, socketPath(&environment).?);
    try environment.put("DBUS_SYSTEM_BUS_ADDRESS", "tcp:host=example,port=1;unix:abstract=x;unix:guid=1,path=/tmp/bus");
    try std.testing.expectEqualStrings("/tmp/bus", socketPath(&environment).?);
    try environment.put("DBUS_SYSTEM_BUS_ADDRESS", "tcp:host=example");
    try std.testing.expectEqual(null, socketPath(&environment));
}

test "a path that is too long for a socket is no bus, and never another path" {
    if (!supported) return error.SkipZigTest;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    defer test_bus.close();
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [160]u8 = undefined;
    const given = try std.fmt.bufPrint(&buffer, "unix:path=.zig-cache/tmp/{s}/", .{directory.sub_path});
    const start = "unix:path=".len;
    const folder_length = given.len;
    // Nothing is at any of these places. On macOS a name has 104 bytes with its end, and on Linux 108.
    for ([_]usize{ folder_length - start + 1, 102, 103, 104, 105, 106, 107, 108, 109, 140 }) |length| {
        @memset(buffer[folder_length..][0 .. start + length - folder_length], 'x');
        try environment.put("DBUS_SYSTEM_BUS_ADDRESS", buffer[0 .. start + length]);
        test_bus.open(std.testing.io, &environment);
        try std.testing.expectEqual(Problem.no_bus, test_bus.problem.?);
        try std.testing.expectEqual(null, test_bus.connection);
        // Refused by its length, or looked for and not found.
        if (length > max_socket_name) try std.testing.expectError(error.NameTooLong, addressOf(buffer[start..][0..length])) else _ = try addressOf(buffer[start..][0..length]);
    }
    try std.testing.expectEqual(if (builtin.os.tag == .macos) 103 else 107, max_socket_name);
    try std.testing.expectError(error.EmptyName, addressOf(""));
}

// Large, so not on the stack.
var test_bus: Bus = .{};
var stand_in: if (builtin.is_test) StandIn else void = undefined;

fn pause() void {
    std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
}

/// Lets both sides work until the app gets a message.
fn heard() !Message {
    for (0..2000) |_| {
        if (test_bus.next()) |message| return message;
        if (try stand_in.next() != null) return error.TestUnexpectedResult;
        pause();
    }
    return error.TestUnexpectedResult;
}

/// Lets both sides work until the bus gets a message.
fn told() !Message {
    for (0..2000) |_| {
        if (try stand_in.next()) |message| return message;
        if (test_bus.next() != null) return error.TestUnexpectedResult;
        pause();
    }
    return error.TestUnexpectedResult;
}

fn waitForProblem() !Problem {
    for (0..2000) |_| {
        _ = test_bus.next();
        if (test_bus.problem) |problem| return problem;
        pause();
    }
    return error.TestUnexpectedResult;
}

const get: Target = .{ .destination = "org.bluez", .path = "/org/bluez/hci0", .interface = "org.freedesktop.DBus.Properties", .member = "Get", .signature = "ss" };
const changed: Target = .{ .path = "/", .interface = "org.example", .member = "Changed" };

fn askPowered() u32 {
    var buffer: [128]u8 = undefined;
    var body: Writer = .{ .buffer = &buffer };
    body.string("org.bluez.Adapter1");
    body.string("Powered");
    return test_bus.call(get, &body, 5000);
}

test "a call gets its answer, and one without an answer runs out of time" {
    try stand_in.init();
    defer stand_in.deinit();
    test_bus.open(std.testing.io, &stand_in.environment);
    defer test_bus.close();
    // Before the bus has let the app in: it goes out later.
    const asked = askPowered();
    const question = try told();
    try std.testing.expect(question.is("org.freedesktop.DBus.Properties", "Get") and question.wants_reply);
    var values = try question.body("ss");
    try std.testing.expectEqualStrings("org.bluez.Adapter1", try values.string());
    var buffer: [128]u8 = undefined;
    var body: Writer = .{ .buffer = &buffer };
    body.variantBoolean(true);
    try stand_in.answer(question.serial, "v", &body);
    var message = try heard();
    try std.testing.expect(message.answers(asked));
    try std.testing.expectError(error.Malformed, message.body("s"));
    values = try message.body("v");
    try std.testing.expect((try values.variant()).boolean().?);

    // A failure of the other side, and no answer at all.
    const second = askPowered();
    try stand_in.refuse((try told()).serial, "org.bluez.Error.NotReady");
    message = try heard();
    try std.testing.expect(message.answers(second) and message.isFailure("org.bluez.Error.NotReady"));
    const third = test_bus.call(.{ .destination = "org.bluez", .path = "/", .interface = "org.example", .member = "Wait" }, null, 20);
    const late = (try told()).serial;
    message = try heard();
    try std.testing.expect(message.answers(third) and message.isFailure(timed_out));
    // The answer after that is dropped: only the signal comes.
    try stand_in.answer(late, "", null);
    try stand_in.signal(changed, null);
    message = try heard();
    try std.testing.expect(message.type == .signal and message.is("org.example", "Changed"));
}

test "others can call this app, and get an answer or a failure" {
    try stand_in.init();
    defer stand_in.deinit();
    test_bus.open(std.testing.io, &stand_in.environment);
    defer test_bus.close();
    _ = askPowered();
    try stand_in.answer((try told()).serial, "", null);
    _ = try heard();

    var serial = try stand_in.call(.{ .path = "/qubix/agent", .interface = "org.bluez.Agent1", .member = "RequestConfirmation" }, null);
    const caller = (try heard()).caller();
    test_bus.reply(&caller, "", null);
    var message = try told();
    try std.testing.expect(message.type == .reply and message.reply_to == serial);
    test_bus.fail(&caller, "org.bluez.Error.Rejected", "refused");
    message = try told();
    try std.testing.expect(message.isFailure("org.bluez.Error.Rejected"));
    var words = try message.body("s");
    try std.testing.expectEqualStrings("refused", try words.string());
    // The kit answers this one itself.
    serial = try stand_in.call(.{ .path = "/", .interface = "org.freedesktop.DBus.Peer", .member = "Ping" }, null);
    message = try told();
    try std.testing.expect(message.type == .reply and message.reply_to == serial);
}

const sample_objects = [_]Object{
    .{ .path = "/qubix/sample/service", .interfaces = &.{.{ .name = "org.example.Service", .properties = &.{
        .{ .name = "UUID", .value = .{ .text = "1812" } },
        .{ .name = "Primary", .value = .{ .boolean = true } },
        .{ .name = "Handle", .value = .{ .small = 7 } },
    } }} },
    .{ .path = "/qubix/sample/service/value", .interfaces = &.{.{ .name = "org.example.Value", .properties = &.{
        .{ .name = "Service", .value = .{ .path = "/qubix/sample/service" } },
        .{ .name = "Flags", .value = .{ .texts = &.{ "read", "notify" } } },
        .{ .name = "Value", .value = .{ .bytes = &.{ 1, 2, 3 } } },
    } }} },
    .{ .path = "/qubix/samples", .interfaces = &.{.{ .name = "org.example.Other" }} },
};

/// Calls an object of the app about its properties, and lets the table answer.
fn askAbout(path: []const u8, interface: []const u8, member: []const u8, words: []const []const u8) !Message {
    var buffer: [256]u8 = undefined;
    var body: Writer = .{ .buffer = &buffer };
    for (words) |word| body.string(word);
    const serial = try stand_in.call(.{ .path = path, .interface = interface, .member = member, .signature = "ss"[0..words.len] }, &body);
    const question = try heard();
    if (!test_bus.answerFrom(&question, &sample_objects)) return error.NotAnswered;
    const message = try told();
    try std.testing.expectEqual(serial, message.reply_to);
    return message;
}

test "a table of objects answers which there are and what their properties are" {
    try stand_in.init();
    defer stand_in.deinit();
    test_bus.open(std.testing.io, &stand_in.environment);
    defer test_bus.close();
    _ = askPowered();
    try stand_in.answer((try told()).serial, "", null);
    _ = try heard();

    var message = try askAbout("/qubix/sample", objects_interface, "GetManagedObjects", &.{});
    var body = try message.body("a{oa{sa{sv}}}");
    var paths = try body.array(8);
    for (sample_objects[0..2]) |object| {
        try paths.alignTo(8);
        try std.testing.expectEqualStrings(object.path, try paths.string());
        var interfaces = try paths.array(8);
        try interfaces.alignTo(8);
        try std.testing.expectEqualStrings(object.interfaces[0].name, try interfaces.string());
        var entries = try interfaces.array(8);
        for (object.interfaces[0].properties) |property| {
            const entry = (try nextEntry(&entries)).?;
            try std.testing.expectEqualStrings(property.name, entry.name);
            switch (property.value) {
                .boolean => |on| try std.testing.expectEqual(on, entry.value.boolean().?),
                .small => |number| try std.testing.expectEqual(number, entry.value.number().?),
                .text, .path => |text| try std.testing.expectEqualStrings(text, entry.value.string().?),
                .bytes => |bytes| {
                    try std.testing.expectEqualStrings("ay", entry.value.kind);
                    var value = entry.value.value;
                    try std.testing.expectEqual(bytes.len, try value.int(u32));
                    try std.testing.expectEqualSlices(u8, bytes, try value.take(bytes.len));
                },
                .texts => |texts| {
                    var value = entry.value.value;
                    var each = try value.array(4);
                    for (texts) |text| try std.testing.expectEqualStrings(text, try each.string());
                    try std.testing.expect(!each.more());
                },
                .number => unreachable,
            }
        }
        try std.testing.expectEqual(null, try nextEntry(&entries));
    }
    // "samples" isn't below "sample".
    try std.testing.expect(!paths.more());

    message = try askAbout("/qubix/sample/service", properties_interface, "GetAll", &.{"org.example.Service"});
    body = try message.body("a{sv}");
    var entries = try body.array(8);
    try std.testing.expectEqualStrings("UUID", (try nextEntry(&entries)).?.name);
    message = try askAbout("/qubix/sample/service", properties_interface, "Get", &.{ "org.example.Service", "Handle" });
    body = try message.body("v");
    try std.testing.expectEqual(7, (try body.variant()).number().?);
    message = try askAbout("/qubix/sample/service", properties_interface, "Get", &.{ "org.example.Service", "Other" });
    try std.testing.expect(message.isFailure("org.freedesktop.DBus.Error.UnknownProperty"));
    message = try askAbout("/qubix/sample/service", properties_interface, "GetAll", &.{"org.example.Other"});
    try std.testing.expect(message.isFailure("org.freedesktop.DBus.Error.UnknownInterface"));
    // An object that isn't there, and a method of the app's own, are left to the app.
    try std.testing.expectError(error.NotAnswered, askAbout("/qubix/none", properties_interface, "GetAll", &.{"x"}));
    try std.testing.expectError(error.NotAnswered, askAbout("/qubix/sample/service", "org.example.Service", "Read", &.{}));
}

test "an open file goes to the caller, where the bus passes files" {
    if (!supported) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]bool{ true, false }) |is_passed| {
        try stand_in.init();
        defer stand_in.deinit();
        stand_in.passes_files = is_passed;
        test_bus.passes_files = true;
        defer test_bus.passes_files = false;
        test_bus.open(io, &stand_in.environment);
        defer test_bus.close();
        _ = askPowered();
        try stand_in.answer((try told()).serial, "", null);
        _ = try heard();
        // Two at once: each comes with its own message.
        for (0..2) |_| _ = try stand_in.call(.{ .path = "/qubix/sample", .interface = "org.example", .member = "Open" }, null);
        for ("ab") |letter| {
            const caller = (try heard()).caller();
            const ends = try std.Io.Threaded.pipe2(.{});
            const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
            defer writer.close(io);
            try writer.writeStreamingAll(io, &.{letter});
            var buffer: [16]u8 = undefined;
            var body: Writer = .{ .buffer = &buffer };
            body.int(u32, 0);
            body.int(u16, 23);
            try std.testing.expectEqual(is_passed, test_bus.replyWithFile(&caller, "hq", &body, ends[0]));
        }
        if (!is_passed) continue;
        for ("ab") |letter| {
            var body = try (try told()).body("hq");
            try std.testing.expectEqual(0, try body.int(u32));
            try std.testing.expectEqual(23, try body.int(u16));
            const file: std.Io.File = .{ .handle = stand_in.takeFile().?, .flags = .{ .nonblocking = false } };
            defer file.close(io);
            var read: [4]u8 = undefined;
            try std.testing.expectEqual(1, try file.readStreaming(io, &.{&read}));
            try std.testing.expectEqual(letter, read[0]);
        }
    }
}

test "a message larger than the buffer is skipped, and the next one is read" {
    try stand_in.init();
    defer stand_in.deinit();
    test_bus.open(std.testing.io, &stand_in.environment);
    defer test_bus.close();
    const asked = askPowered();
    const question = (try told()).serial;
    // The header says how long the body is. Only the header is made here.
    var buffer: [256]u8 = undefined;
    const start = compose(&buffer, .{ .type = .reply, .serial = 5, .reply_to = question }, .{ .signature = "ay" }, "").?;
    const size = max_message + 100;
    std.mem.writeInt(u32, buffer[4..8], size, .little);
    try stand_in.write(start);
    const zeros: [1024]u8 = @splat(0);
    var sent: usize = 0;
    var is_answered = false;
    while (sent < size) {
        const piece = @min(zeros.len, size - sent);
        try stand_in.write(zeros[0..piece]);
        sent += piece;
        if (test_bus.next()) |message| {
            try std.testing.expect(message.answers(asked) and message.isFailure(too_large));
            is_answered = true;
        }
    }
    try std.testing.expect(is_answered);
    try stand_in.signal(changed, null);
    try std.testing.expect((try heard()).is("org.example", "Changed"));
}

test "a bus that isn't there, refuses, hangs up or talks nonsense is a problem, not a crash" {
    const io = std.testing.io;
    try stand_in.init();
    defer stand_in.deinit();
    defer test_bus.close();
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=.zig-cache/tmp/no-such-bus");
    test_bus.open(io, &environment);
    try std.testing.expectEqual(Problem.no_bus, test_bus.problem.?);
    try std.testing.expectEqual(0, askPowered());
    try std.testing.expectEqual(null, test_bus.next());

    test_bus.open(io, &stand_in.environment);
    for (0..1000) |_| if (try stand_in.receive()) break else pause();
    try stand_in.write("REJECTED EXTERNAL\r\n");
    try std.testing.expectEqual(Problem.refused, try waitForProblem());
    stand_in.hangUp();

    test_bus.open(io, &stand_in.environment);
    _ = askPowered();
    try stand_in.answer((try told()).serial, "", null);
    _ = try heard();
    stand_in.hangUp();
    try std.testing.expectEqual(Problem.lost, try waitForProblem());

    test_bus.open(io, &stand_in.environment);
    _ = askPowered();
    _ = try told();
    try stand_in.write("this is no message of the protocol");
    try std.testing.expectEqual(Problem.lost, try waitForProblem());
}

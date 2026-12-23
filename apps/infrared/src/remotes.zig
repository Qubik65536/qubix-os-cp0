//! The remotes: their names, their buttons and the commands learned for them, and the text
//! file that keeps them, ~/.config/qubix/infrared.conf.
//!
//! The file has one line per remote or button; a # starts a comment. A remote's buttons
//! follow its line, six to a page:
//!
//!     remote TV                         a remote, with a name of up to 12 bytes
//!     button Mute                       a button with nothing learned yet
//!     button Power nec 10 01            NEC: address and command, in hexadecimal
//!     button Ch+ necx 2D10 05           extended NEC, with a 16-bit address
//!     button Fan nec32 A1B2C3D4         32 bits; the first byte sent is the lowest
//!     button Play raw 38000 +2400 -600 +1200      carrier in Hz, then pulses (+) and
//!                                       spaces (-) in microseconds, starting and ending
//!                                       with a pulse
//!
//! A label is one word of up to 11 bytes. "-" stands for an empty label, on the buttons
//! that fill up a page.

const std = @import("std");
const nec = @import("nec.zig");
const timings = @import("timings.zig");
const Command = @import("command.zig").Command;
const Raw = @import("command.zig").Raw;

pub const max_remotes = 6;
pub const per_page = 6;
pub const max_pages = 4;
pub const max_buttons = per_page * max_pages;
pub const max_label = 11;
pub const max_name = 12;

/// Neutral examples with made-up codes, for a first start and for the pictures.
pub const sample =
    \\remote TV
    \\button Power nec 10 01
    \\button Vol+ nec 10 02
    \\button Vol- nec 10 03
    \\button Mute
    \\button Input nec 10 05
    \\button OK nec 10 06
    \\button Ch+ nec 10 07
    \\button Ch- nec 10 08
    \\button Menu nec 10 09
    \\button Back nec 10 0A
    \\button Left nec 10 0B
    \\button Right nec 10 0C
    \\remote Sound
    \\button Power necx 2D10 01
    \\button Vol+ necx 2D10 02
    \\button Vol- necx 2D10 03
    \\button Mute necx 2D10 04
    \\button Input raw 40000 +2400 -600 +1200 -600 +600 -600 +1200 -600 +600 -600 +600 -600 +1200 -600 +600 -600 +1200 -600 +600 -600 +600 -600 +600 -600 +1200
    \\button Play
    \\
;

const header =
    \\# Infrared remotes of Qubix OS. Each remote line starts a remote; its buttons
    \\# follow, six to a page. A button is a label and, once learned, its command:
    \\#   button Power nec 10 01        NEC address and command, in hexadecimal
    \\#   button Ch+ necx 2D10 05       extended NEC, with a 16-bit address
    \\#   button Fan nec32 A1B2C3D4     32 bits; the first byte sent is the lowest
    \\#   button Play raw 38000 +2400 -600 +1200   carrier in Hz, then pulses (+) and
    \\#                                 spaces (-) in microseconds
    \\#   button Mute                   nothing learned yet; - is an empty label
    \\
;

/// A short text kept in place, such as a label.
fn ShortText(comptime size: usize) type {
    return struct {
        bytes: [size]u8 = undefined,
        len: u8 = 0,

        const Self = @This();

        pub fn init(text: []const u8) error{TooLong}!Self {
            if (text.len > size) return error.TooLong;
            var short: Self = .{ .len = @intCast(text.len) };
            @memcpy(short.bytes[0..text.len], text);
            return short;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }
    };
}

pub const Label = ShortText(max_label);
pub const Name = ShortText(max_name);

pub const Button = struct {
    label: Label = .{},
    command: ?Command = null,
};

pub const Remote = struct {
    name: Name = .{},
    buttons: [max_buttons]Button = @splat(.{}),
    /// Always whole pages.
    count: usize = per_page,

    pub fn pages(self: *const Remote) usize {
        return self.count / per_page;
    }

    /// Fills the last page with empty buttons.
    fn fillPage(self: *Remote) void {
        const filled = @max(per_page, (self.count + per_page - 1) / per_page * per_page);
        for (self.buttons[self.count..filled]) |*button| button.* = .{};
        self.count = filled;
    }

    /// A page of empty buttons after the last.
    pub fn addPage(self: *Remote) error{TooManyPages}!void {
        if (self.count == max_buttons) return error.TooManyPages;
        for (self.buttons[self.count..][0..per_page]) |*button| button.* = .{};
        self.count += per_page;
    }

    /// Takes out a page and its buttons; the pages after it move up. A remote keeps one.
    pub fn deletePage(self: *Remote, page: usize) error{LastPage}!void {
        if (self.count == per_page) return error.LastPage;
        const first = page * per_page;
        std.mem.copyForwards(Button, self.buttons[first .. self.count - per_page], self.buttons[first + per_page .. self.count]);
        self.count -= per_page;
    }
};

pub const ParseError = error{
    TooManyRemotes,
    TooManyButtons,
    NoRemotes,
    ButtonBeforeRemote,
    LabelTooLong,
    NameTooLong,
    InvalidCommand,
    InvalidTimings,
    UnknownLine,
};

fn hex(comptime T: type, word: ?[]const u8) ParseError!T {
    return std.fmt.parseInt(T, word orelse return error.InvalidCommand, 16) catch error.InvalidCommand;
}

fn parseRaw(words: *std.mem.TokenIterator(u8, .any)) ParseError!Raw {
    const carrier = std.fmt.parseInt(u32, words.next() orelse return error.InvalidCommand, 10) catch return error.InvalidCommand;
    if (carrier < 10_000 or carrier > 100_000) return error.InvalidCommand;
    var samples: [timings.max_timings + 1]u32 = undefined;
    const parsed = timings.parse(words.rest(), &samples) catch return error.InvalidTimings;
    if (parsed.len % 2 == 0 or parsed.len > timings.max_timings) return error.InvalidTimings;
    var total: u64 = 0;
    var values: [timings.max_timings]u32 = undefined;
    for (parsed, 0..) |value, index| {
        const expected: timings.Kind = if (index % 2 == 0) .pulse else .space;
        const microseconds = value & timings.value_mask;
        if (timings.kindOf(value) != expected or microseconds == 0 or microseconds > std.math.maxInt(u16)) return error.InvalidTimings;
        values[index] = microseconds;
        total += microseconds;
    }
    // Linux wouldn't send it.
    if (total > timings.max_frame_us) return error.InvalidTimings;
    return .fromTimings(values[0..parsed.len], carrier);
}

fn parseCommand(words: *std.mem.TokenIterator(u8, .any)) ParseError!?Command {
    const kind = words.next() orelse return null;
    const command: Command = if (std.mem.eql(u8, kind, "nec"))
        .{ .nec = .standard(try hex(u8, words.next()), try hex(u8, words.next())) }
    else if (std.mem.eql(u8, kind, "necx"))
        .{ .nec = .extended(try hex(u16, words.next()), try hex(u8, words.next())) }
    else if (std.mem.eql(u8, kind, "nec32"))
        .{ .nec = .fromWord(try hex(u32, words.next())) }
    else if (std.mem.eql(u8, kind, "raw"))
        return .{ .raw = try parseRaw(words) }
    else
        return error.InvalidCommand;
    if (words.next() != null) return error.InvalidCommand;
    return command;
}

fn writeCommand(writer: *std.Io.Writer, command: *const Command) std.Io.Writer.Error!void {
    switch (command.*) {
        .nec => |code| switch (code.kind()) {
            .nec => try writer.print(" nec {X:0>2} {X:0>2}", .{ code.address(), code.command() }),
            .necx => try writer.print(" necx {X:0>4} {X:0>2}", .{ code.address(), code.command() }),
            .nec32 => try writer.print(" nec32 {X:0>8}", .{code.word()}),
        },
        .raw => |*raw| {
            try writer.print(" raw {d} ", .{raw.carrier_hz});
            var wide: [timings.max_timings]u32 = undefined;
            for (wide[0..raw.len], raw.slice()) |*value, kept| value.* = kept;
            try timings.write(writer, wide[0..raw.len]);
        },
    }
}

pub const Remotes = struct {
    list: [max_remotes]Remote = undefined,
    count: usize = 0,

    pub fn remote(self: *Remotes, index: usize) *Remote {
        return &self.list[index];
    }

    /// A remote with one page of empty buttons after the last, named "Remote 3" by its place.
    pub fn addRemote(self: *Remotes) error{TooManyRemotes}!usize {
        if (self.count == max_remotes) return error.TooManyRemotes;
        var name: [max_name]u8 = undefined;
        self.list[self.count] = .{ .name = Name.init(std.fmt.bufPrint(&name, "Remote {d}", .{self.count + 1}) catch unreachable) catch unreachable };
        self.count += 1;
        return self.count - 1;
    }

    /// Takes out a remote; those after it move up. One remote always stays.
    pub fn deleteRemote(self: *Remotes, index: usize) error{LastRemote}!void {
        if (self.count == 1) return error.LastRemote;
        std.mem.copyForwards(Remote, self.list[index .. self.count - 1], self.list[index + 1 .. self.count]);
        self.count -= 1;
    }

    fn addButton(self: *Remotes, words: *std.mem.TokenIterator(u8, .any)) ParseError!void {
        if (self.count == 0) return error.ButtonBeforeRemote;
        const current = &self.list[self.count - 1];
        if (current.count == max_buttons) return error.TooManyButtons;
        const written = words.next() orelse return error.UnknownLine;
        const label = Label.init(if (std.mem.eql(u8, written, "-")) "" else written) catch return error.LabelTooLong;
        current.buttons[current.count] = .{ .label = label, .command = try parseCommand(words) };
        current.count += 1;
    }

    fn parseLine(self: *Remotes, line: []const u8) ParseError!void {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        const first = words.next() orelse return;
        if (first[0] == '#') return;
        if (std.mem.eql(u8, first, "button")) return self.addButton(&words);
        if (!std.mem.eql(u8, first, "remote")) return error.UnknownLine;
        if (self.count == max_remotes) return error.TooManyRemotes;
        if (self.count > 0) self.list[self.count - 1].fillPage();
        const name = Name.init(std.mem.trim(u8, words.rest(), " \t\r")) catch return error.NameTooLong;
        self.list[self.count] = .{ .name = name, .count = 0 };
        self.count += 1;
    }

    /// Reads the file. On an error, line names the line that has it.
    pub fn parse(self: *Remotes, text: []const u8, line: *usize) ParseError!void {
        self.count = 0;
        line.* = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |content| {
            line.* += 1;
            try self.parseLine(content);
        }
        if (self.count == 0) return error.NoRemotes;
        self.list[self.count - 1].fillPage();
    }

    /// The made-up remotes of the examples.
    pub fn loadSample(self: *Remotes) void {
        var line: usize = undefined;
        self.parse(sample, &line) catch unreachable;
    }

    pub fn write(self: *const Remotes, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeAll(header);
        for (self.list[0..self.count]) |*shown| {
            try writer.print("remote {s}\n", .{shown.name.slice()});
            // The empty buttons that fill the last page are left out, all but one, so that a
            // page added in the app is still there when the file is read.
            var last = shown.count;
            while (last > 0 and shown.buttons[last - 1].label.len == 0 and shown.buttons[last - 1].command == null) last -= 1;
            last = @max(last, shown.count - per_page + 1);
            for (shown.buttons[0..last]) |*button| {
                try writer.print("button {s}", .{if (button.label.len == 0) "-" else button.label.slice()});
                if (button.command) |*command| try writeCommand(writer, command);
                try writer.writeByte('\n');
            }
        }
    }
};

var examples: Remotes = .{};

/// Whether a command is one of the made-up ones of the examples. The code itself tells it, also in a
/// file that was saved with the examples in it.
pub fn isExample(command: *const Command) bool {
    if (examples.count == 0) examples.loadSample();
    for (examples.list[0..examples.count]) |*remote| for (remote.buttons[0..remote.count]) |*button| {
        if (button.command) |*example| if (example.eql(command)) return true;
    };
    return false;
}

var test_remotes: Remotes = .{};
var test_again: Remotes = .{};
var test_text: [1 << 16]u8 = undefined;

test "the sample has a TV of two pages and a Sound remote of one" {
    test_remotes.loadSample();
    try std.testing.expectEqual(2, test_remotes.count);
    const tv = test_remotes.remote(0);
    try std.testing.expectEqualStrings("TV", tv.name.slice());
    try std.testing.expectEqual(2, tv.pages());
    try std.testing.expectEqual(null, tv.buttons[3].command);
    try std.testing.expectEqualStrings("Back", tv.buttons[9].label.slice());
    try std.testing.expectEqual(nec.Code.standard(0x10, 0x0A), tv.buttons[9].command.?.nec);
    const sound = test_remotes.remote(1);
    try std.testing.expectEqual(1, sound.pages());
    try std.testing.expectEqual(40_000, sound.buttons[4].command.?.raw.carrier_hz);
    try std.testing.expectEqual(nec.Kind.necx, sound.buttons[0].command.?.nec.kind());
}

test "an example is known by its code, also after a rename and in a file" {
    test_remotes.loadSample();
    test_remotes.remote(0).buttons[0].label = try .init("Lamp");
    var writer: std.Io.Writer = .fixed(&test_text);
    try test_remotes.write(&writer);
    var line: usize = 0;
    try test_again.parse(writer.buffered(), &line);
    try std.testing.expect(isExample(&test_again.remote(0).buttons[0].command.?));
    try std.testing.expect(isExample(&test_again.remote(1).buttons[4].command.?));
    try test_again.parse("remote TV\nbutton Power nec 20 01\nbutton Input raw 38000 +2400 -600 +1200\n", &line);
    for (test_again.remote(0).buttons[0..2]) |*button| try std.testing.expect(!isExample(&button.command.?));
}

test "the file is written and read back unchanged" {
    test_remotes.loadSample();
    // A button on a page that was filled up, and a name with a space.
    test_remotes.remote(1).buttons[5] = .{ .command = .{ .nec = .fromWord(0xA1B2C3D4) } };
    test_remotes.remote(0).name = try .init("Living room");
    var writer: std.Io.Writer = .fixed(&test_text);
    try test_remotes.write(&writer);
    var line: usize = 0;
    try test_again.parse(writer.buffered(), &line);
    var second: [1 << 16]u8 = undefined;
    var again: std.Io.Writer = .fixed(&second);
    try test_again.write(&again);
    try std.testing.expectEqualStrings(writer.buffered(), again.buffered());
    try std.testing.expectEqualStrings("Living room", test_again.remote(0).name.slice());
    try std.testing.expectEqual(0xA1B2C3D4, test_again.remote(1).buttons[5].command.?.nec.word());
    try std.testing.expect(std.mem.indexOf(u8, writer.buffered(), "button - nec32 A1B2C3D4\n") != null);
}

test "mistakes in the file name their line" {
    var line: usize = 0;
    try std.testing.expectError(error.ButtonBeforeRemote, test_again.parse("button Power", &line));
    try std.testing.expectError(error.UnknownLine, test_again.parse("remote TV\n\nswitch on", &line));
    try std.testing.expectEqual(3, line);
    try std.testing.expectError(error.InvalidCommand, test_again.parse("remote TV\nbutton A nec 1FF 01", &line));
    try std.testing.expectError(error.InvalidCommand, test_again.parse("remote TV\nbutton A nec 10 01 02", &line));
    try std.testing.expectError(error.InvalidTimings, test_again.parse("remote TV\nbutton A raw 38000 +100 -100", &line));
    try std.testing.expectError(error.InvalidTimings, test_again.parse("remote TV\nbutton A raw 38000 -100 +100 -100", &line));
    try std.testing.expectError(error.InvalidCommand, test_again.parse("remote TV\nbutton A raw 5 +100", &line));
    // More than half a second.
    try std.testing.expectError(error.InvalidTimings, test_again.parse("remote TV\nbutton A raw 38000 +60000 -10000 +60000 -10000 +60000 -10000 +60000 -10000 +60000 -10000 +60000 -10000 +60000 -10000 +60000", &line));
    try std.testing.expectError(error.LabelTooLong, test_again.parse("remote TV\nbutton Abcdefghijkl", &line));
    try std.testing.expectError(error.NameTooLong, test_again.parse("remote The big television", &line));
    try std.testing.expectError(error.NoRemotes, test_again.parse("# nothing yet\n", &line));
    try test_again.parse("remote Empty\n", &line);
    try std.testing.expectEqual(per_page, test_again.remote(0).count);
}

test "remotes and pages are added up to their limits and deleted down to one" {
    test_remotes.loadSample();
    // A third page of the TV, after Ch+ to Right.
    const tv = test_remotes.remote(0);
    try tv.addPage();
    try std.testing.expectEqual(3, tv.pages());
    try std.testing.expectEqual(Button{}, tv.buttons[12]);
    try tv.addPage();
    try std.testing.expectError(error.TooManyPages, tv.addPage());
    // Empty pages last through the file.
    var writer: std.Io.Writer = .fixed(&test_text);
    try test_remotes.write(&writer);
    var line: usize = 0;
    try test_again.parse(writer.buffered(), &line);
    try std.testing.expectEqual(4, test_again.remote(0).pages());
    // Deleting the first page moves Ch+ to Right up to it.
    try tv.deletePage(0);
    try std.testing.expectEqualStrings("Ch+", tv.buttons[0].label.slice());
    try std.testing.expectEqual(3, tv.pages());
    try tv.deletePage(2);
    try tv.deletePage(1);
    try std.testing.expectError(error.LastPage, tv.deletePage(0));
    try std.testing.expectEqualStrings("Right", tv.buttons[5].label.slice());
    // New remotes are named by their place, up to six.
    try std.testing.expectEqual(2, try test_remotes.addRemote());
    try std.testing.expectEqualStrings("Remote 3", test_remotes.remote(2).name.slice());
    try std.testing.expectEqual(1, test_remotes.remote(2).pages());
    try std.testing.expectEqual(null, test_remotes.remote(2).buttons[0].command);
    for (3..max_remotes) |_| _ = try test_remotes.addRemote();
    try std.testing.expectError(error.TooManyRemotes, test_remotes.addRemote());
    // Deleting TV moves Sound up; the last one stays.
    try test_remotes.deleteRemote(0);
    try std.testing.expectEqualStrings("Sound", test_remotes.remote(0).name.slice());
    while (test_remotes.count > 1) try test_remotes.deleteRemote(test_remotes.count - 1);
    try std.testing.expectError(error.LastRemote, test_remotes.deleteRemote(0));
}

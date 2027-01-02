//! Which output and which microphone to use: the choices, what `pactl` says is there, and the rules that bring the two together.
//! Nothing here starts a program. audio_devices.zig asks PipeWire, audio.zig records and plays, and settings.zig keeps the choices.
//!
//! An app's own choice goes before that of the system. What is away is passed over, and the choice stays for when it comes back.
//! The output and the input never decide about each other: a plug in the jack is an output, and says nothing about a microphone.

const std = @import("std");
const Text = @import("text.zig").Text;

pub const Side = enum { output, input };

/// The names in PipeWire of the device's own sound chip, which has the speaker, the jack and the built-in microphone.
pub const own_output = "alsa_output.platform-sound.stereo-fallback";
pub const own_input = "alsa_input.platform-sound.stereo-fallback";
const own_prefixes = [_][]const u8{ "alsa_output.platform-sound.", "alsa_input.platform-sound." };

/// A longer name isn't listed. Those of USB devices have about 70 bytes.
const max_name = 128;
const max_label = 40;

/// What a name of PipeWire says about its device.
pub const Kind = enum {
    own,
    bluetooth,
    usb,
    hdmi,
    other,

    pub fn of(name: []const u8) Kind {
        for (own_prefixes) |prefix| if (std.mem.startsWith(u8, name, prefix)) return .own;
        if (std.mem.startsWith(u8, name, "bluez_")) return .bluetooth;
        if (std.mem.indexOf(u8, name, ".usb-") != null) return .usb;
        return if (std.mem.indexOf(u8, name, "hdmi") != null) .hdmi else .other;
    }

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .own, .other => "",
            .bluetooth => "Bluetooth",
            .usb => "USB",
            .hdmi => "HDMI",
        };
    }
};

/// A device that comes and goes. Unused bytes are zero, so that two can be compared whole.
pub const Device = struct {
    name_bytes: [max_name]u8 = @splat(0),
    label_bytes: [max_label]u8 = @splat(0),

    /// Null for a name that can't be an argument of a program or a word of the settings file.
    pub fn init(device_name: []const u8, device_label: []const u8) ?Device {
        if (device_name.len == 0 or device_name.len > max_name or device_name[0] == '-') return null;
        for (device_name) |byte| if (byte <= ' ' or byte >= 0x7F) return null;
        var clean: Text(max_label) = .{};
        clean.setForeign(std.mem.trim(u8, device_label, " \t\r\n"));
        const words = std.mem.trim(u8, clean.get(), " ");
        var device: Device = .{};
        @memcpy(device.name_bytes[0..device_name.len], device_name);
        @memcpy(device.label_bytes[0..words.len], words);
        return device;
    }

    pub fn name(self: *const Device) []const u8 {
        return std.mem.sliceTo(&self.name_bytes, 0);
    }

    /// As people read it, or the name for a device without one.
    pub fn label(self: *const Device) []const u8 {
        const words = std.mem.sliceTo(&self.label_bytes, 0);
        return if (words.len > 0) words else self.name();
    }

    pub fn kind(self: *const Device) Kind {
        return .of(self.name());
    }
};

pub const Choice = union(enum) {
    /// What Settings has. Only for an app.
    system,
    /// The best one of what is there. Only for the system.
    automatic,
    speaker,
    headphones,
    built_in,
    headset,
    device: Device,

    /// Whether this can be chosen for a side, by an app or by the system.
    fn fits(self: Choice, side: Side, is_app: bool) bool {
        return switch (self) {
            .system => is_app,
            .automatic => !is_app,
            .speaker, .headphones => side == .output,
            .built_in, .headset => side == .input,
            .device => true,
        };
    }

    /// The value in the settings file, or null for one that isn't known. "device" has a name of PipeWire, and a label after it.
    pub fn parse(text: []const u8, side: Side, is_app: bool) ?Choice {
        const words = std.mem.trim(u8, text, " \t");
        const choice: Choice = if (std.mem.cutPrefix(u8, words, "device ")) |rest| chosen: {
            const device = std.mem.trimStart(u8, rest, " \t");
            const end = std.mem.indexOfAny(u8, device, " \t") orelse device.len;
            break :chosen .{ .device = Device.init(device[0..end], device[end..]) orelse return null };
        } else inline for (.{ .system, .automatic, .speaker, .headphones, .built_in, .headset }) |each| {
            if (std.mem.eql(u8, words, word(each))) break each;
        } else return null;
        return if (choice.fits(side, is_app)) choice else null;
    }

    fn word(self: Choice) []const u8 {
        return switch (self) {
            .system => "system",
            .automatic => "automatic",
            .speaker => "speaker",
            .headphones => "headphones",
            .built_in => "built-in",
            .headset => "headset",
            .device => "device",
        };
    }

    /// Writes the value as `parse` reads it.
    pub fn write(self: *const Choice, buffer: []u8) error{NoSpaceLeft}![]const u8 {
        return switch (self.*) {
            .device => |*device| std.fmt.bufPrint(buffer, "device {s} {s}", .{ device.name(), device.label() }),
            else => std.fmt.bufPrint(buffer, "{s}", .{self.word()}),
        };
    }

    pub fn label(self: *const Choice) []const u8 {
        return switch (self.*) {
            .system => "System Default",
            .automatic => "Automatic",
            .speaker => "Speaker",
            .headphones => "Headphones",
            .built_in => "Built-in Microphone",
            .headset => "Headset Microphone",
            .device => |*device| device.label(),
        };
    }

    /// The same where it is clear that it is a microphone.
    pub fn shortLabel(self: *const Choice) []const u8 {
        return switch (self.*) {
            .built_in => "Built-in",
            .headset => "Headset",
            else => self.label(),
        };
    }
};

/// The devices of one side that PipeWire has now.
pub const List = struct {
    const room = 8;

    devices: [room]Device = undefined,
    count: usize = 0,
    /// The sound chip under the name that it has here, when it is there.
    own: ?Device = null,
    /// The one that PipeWire uses now for whoever names none, when it has said so.
    default: ?Device = null,

    pub fn all(self: *const List) []const Device {
        return self.devices[0..self.count];
    }

    pub fn has(self: *const List, device: *const Device) bool {
        return self.find(device.name()) != null;
    }

    fn find(self: *const List, name: []const u8) ?*const Device {
        for (self.all()) |*device| if (std.mem.eql(u8, device.name(), name)) return device;
        return null;
    }

    fn first(self: *const List, kind: Kind) ?Device {
        for (self.all()) |*device| if (device.kind() == kind) return device.*;
        return null;
    }

    pub fn add(self: *List, name: []const u8, label: []const u8) void {
        // What an output plays can be recorded too, and isn't a microphone.
        if (std.mem.endsWith(u8, name, ".monitor")) return;
        const device = Device.init(name, label) orelse return;
        if (device.kind() == .own) {
            self.own = device;
        } else if (self.count < room and self.find(name) == null) {
            self.devices[self.count] = device;
            self.count += 1;
        }
    }
};

/// What is there to choose from.
pub const Present = struct {
    outputs: List = .{},
    inputs: List = .{},
    /// Whether a plug is in the jack. Null when nobody knows. It doesn't say whether the plug has a microphone.
    plug: ?bool = null,

    /// Reads what audio_devices.zig asks for: the lines "Default Sink" and "Default Source", the lines Name and Description of each output, a line "-", those of the inputs, and "-"
    /// again. Null when an end is missing, as what was cut short would make devices look away.
    pub fn parse(text: []const u8) ?Present {
        var present: Present = .{};
        var lists = [_]*List{ &present.outputs, &present.inputs };
        var side: usize = 0;
        var name: []const u8 = "";
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            const words = std.mem.trim(u8, line, " \t");
            if (std.mem.cutPrefix(u8, words, "Default Sink:")) |default| present.outputs.default = .init(std.mem.trim(u8, default, " "), "");
            if (std.mem.cutPrefix(u8, words, "Default Source:")) |default| present.inputs.default = .init(std.mem.trim(u8, default, " "), "");
            const is_end = std.mem.eql(u8, words, "-");
            const label = std.mem.cutPrefix(u8, words, "Description:");
            if (!is_end and label == null) {
                const next = std.mem.cutPrefix(u8, words, "Name:") orelse continue;
                // One without a description counts under its name.
                if (name.len > 0 and side < lists.len) lists[side].add(name, "");
                name = std.mem.trim(u8, next, " \t");
                continue;
            }
            if (side < lists.len and name.len > 0) lists[side].add(name, label orelse "");
            name = "";
            if (is_end) side += 1;
        }
        return if (side == lists.len) present else null;
    }

    pub fn list(self: *const Present, side: Side) *const List {
        return if (side == .output) &self.outputs else &self.inputs;
    }

    fn hasPlug(self: *const Present) bool {
        return self.plug orelse false;
    }
};

pub const Why = enum {
    /// It is what was chosen.
    chosen,
    /// Automatic found it.
    automatic,
    /// What was chosen isn't there.
    away,
    /// The speaker was chosen, and the plug turns it off.
    plugged,
};

/// What sound really uses. It is never `system` or `automatic`.
pub const Resolved = struct { used: Choice, why: Why };

/// What is used without a choice. PipeWire decides between the devices, and its answer counts. Until it comes: Bluetooth goes before
/// USB, and that before the sound chip, as in its rules. The headset microphone isn't among them: nobody can tell whether the plug
/// has one, and earphones without one would record silence.
fn automatic(side: Side, present: *const Present) Choice {
    const list = present.list(side);
    const own: Choice = switch (side) {
        .output => if (present.hasPlug()) .headphones else .speaker,
        .input => .built_in,
    };
    if (list.default) |*default| {
        if (default.kind() == .own) return own;
        if (list.find(default.name())) |found| return .{ .device = found.* };
    }
    for ([_]Kind{ .bluetooth, .usb }) |kind| if (list.first(kind)) |found| return .{ .device = found };
    return own;
}

/// Where the sound goes, or comes from: the app's choice, else the system's, else what Automatic finds.
pub fn resolve(side: Side, picked: *const Picked, present: *const Present) Resolved {
    var is_away = false;
    for ([_]*const Choice{ &picked.app, &picked.system }) |choice| {
        const is_there = switch (choice.*) {
            .system => continue,
            .automatic => break,
            .speaker => if (present.hasPlug()) return .{ .used = .headphones, .why = if (is_away) .away else .plugged } else true,
            .built_in => true,
            // Both are in the jack.
            .headphones, .headset => present.hasPlug(),
            .device => |*device| present.list(side).has(device),
        };
        if (is_there) return .{ .used = choice.*, .why = if (is_away) .away else .chosen };
        is_away = true;
    }
    return .{ .used = automatic(side, present), .why = if (is_away) .away else .automatic };
}

/// A microphone of the sound chip. Both are one device for PipeWire, and a switch in the chip chooses.
pub const Line = enum { built_in, headset };

/// The choices that count for a sound of an app. The one of the system alone is for an app without its own.
pub const Picked = struct {
    app: Choice = .system,
    system: Choice = .automatic,

    /// The name for `--device` of pacat and parec, or null for PipeWire's default, which Settings sets. With the name of a device that
    /// is away PipeWire takes its default.
    pub fn target(self: *const Picked, side: Side) ?[]const u8 {
        return switch (self.app) {
            .system, .automatic => null,
            .device => |*device| device.name(),
            else => if (side == .output) own_output else own_input,
        };
    }

    /// Which microphone of the sound chip has to be on. When the sound comes from another device it makes no difference.
    pub fn line(self: *const Picked, plug: ?bool) Line {
        const wanted = switch (self.app) {
            // PipeWire falls back to the default when it is away.
            .system, .device => self.system,
            else => self.app,
        };
        return if (wanted == .headset and plug orelse false) .headset else .built_in;
    }
};

const test_output =
    "\tName: alsa_output.platform-sound.stereo-fallback\n\tDescription: Built-in Audio Stereo\n" ++
    "\tName: bluez_output.02_00_00_00_00_01.1\n\tDescription: Studio Headphones\n-\n" ++
    "\tName: alsa_output.platform-sound.stereo-fallback.monitor\n\tDescription: Monitor of Built-in Audio Stereo\n" ++
    "\tName: alsa_input.platform-sound.stereo-fallback\n\tDescription: Built-in Audio Stereo\n" ++
    "\tName: alsa_input.usb-Generic_USB_Audio-00.analog-stereo\n\tDescription: USB Headset\n-\n";

fn testDevice(name: []const u8, label: []const u8) Choice {
    return .{ .device = Device.init(name, label).? };
}

test "what PipeWire has is read, without the monitors" {
    const present = Present.parse(test_output).?;
    try std.testing.expectEqualStrings(own_output, present.outputs.own.?.name());
    try std.testing.expectEqual(1, present.outputs.count);
    try std.testing.expectEqualStrings("Studio Headphones", present.outputs.devices[0].label());
    try std.testing.expectEqual(Kind.bluetooth, present.outputs.devices[0].kind());
    try std.testing.expectEqual(1, present.inputs.count);
    try std.testing.expectEqual(Kind.usb, present.inputs.devices[0].kind());
    // A device without a description has its name, also before another one and at the end.
    const bare = Present.parse("Name: a.b\nName: c.d\n-\nName: e.f\n-\n").?;
    try std.testing.expectEqual(2, bare.outputs.count);
    try std.testing.expectEqualStrings("c.d", bare.outputs.devices[1].label());
    try std.testing.expectEqualStrings("e.f", bare.inputs.devices[0].label());
    // Nothing connected is an answer.
    try std.testing.expectEqual(0, Present.parse("-\n-\n").?.outputs.count);
}

test "an answer that is cut short or is no list does no harm" {
    for (0..test_output.len - 1) |length| try std.testing.expectEqual(null, Present.parse(test_output[0..length]));
    for ([_][]const u8{ "", "-", "Connection failure: Connection refused\n", "Name:\nDescription:\n-\n" }) |text| try std.testing.expectEqual(null, Present.parse(text));
    const long: [200]u8 = @splat('n');
    const present = Present.parse("Description: Lost\nName: -rf\nDescription: x\nName: two words\nDescription: x\nName: " ++ long ++
        "\nDescription: x\nName: good\nDescription: A\x1b[2J\xffB\nName: good\nDescription: Twice\n-\n-\n").?;
    try std.testing.expectEqual(1, present.outputs.count);
    try std.testing.expectEqualStrings("A [2J?B", present.outputs.devices[0].label());
    // More devices than there is room for.
    var text: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer text.deinit();
    for (0..50) |number| try text.writer.print("Name: sink.{d}\nDescription: Sink {d}\n", .{ number, number });
    try text.writer.writeAll("-\n-\n");
    try std.testing.expectEqual(List.room, Present.parse(text.written()).?.outputs.count);
}

test "a choice is written as it is read, and only where it fits" {
    const long = testDevice(&@as([max_name]u8, @splat('x')), &@as([60]u8, @splat('y')));
    for ([_]struct { Choice, Side, bool }{
        .{ .system, .output, true },               .{ .automatic, .input, false }, .{ .speaker, .output, true }, .{ .headphones, .output, false },
        .{ .built_in, .input, true },              .{ .headset, .input, false },   .{ long, .output, true },     .{ testDevice("bluez_output.02_00_00_00_00_01.1", "Studio Headphones"), .output, false },
        .{ testDevice("sink", ""), .input, true },
    }) |case| {
        var buffer: [256]u8 = undefined;
        const choice, const side, const is_app = case;
        const text = try choice.write(&buffer);
        const read = Choice.parse(text, side, is_app).?;
        try std.testing.expectEqualStrings(choice.label(), read.label());
        try std.testing.expectEqual(std.meta.activeTag(choice), std.meta.activeTag(read));
        if (choice == .device) try std.testing.expectEqualStrings(choice.device.name(), read.device.name());
    }
    // An app can't be automatic, the system can't follow itself, and no side takes what belongs to the other.
    try std.testing.expectEqual(null, Choice.parse("automatic", .output, true));
    try std.testing.expectEqual(null, Choice.parse("system", .output, false));
    try std.testing.expectEqual(null, Choice.parse("speaker", .input, true));
    try std.testing.expectEqual(null, Choice.parse("headset", .output, true));
    for ([_][]const u8{ "", "device", "device ", "device -x", "device " ++ @as([129]u8, @splat('n')), "Speaker", "speaker loud", "lamp" }) |text| {
        try std.testing.expectEqual(null, Choice.parse(text, .output, true));
    }
}

fn expectUsed(side: Side, picked: Picked, present: *const Present, used: Choice, why: Why) !void {
    const resolved = resolve(side, &picked, present);
    try std.testing.expectEqualStrings(used.label(), resolved.used.label());
    try std.testing.expectEqual(why, resolved.why);
}

test "earphones without a microphone take the output and leave the input" {
    const present: Present = .{ .plug = true };
    try expectUsed(.output, .{}, &present, .headphones, .automatic);
    try expectUsed(.input, .{}, &present, .built_in, .automatic);
    try expectUsed(.input, .{ .app = .built_in }, &present, .built_in, .chosen);
    // Headphones over Bluetooth or USB without a microphone have no input in PipeWire.
    var wireless: Present = .{};
    wireless.outputs.add("bluez_output.02_00_00_00_00_01.1", "Studio Headphones");
    wireless.outputs.add("alsa_output.usb-DAC-00.analog-stereo", "DAC");
    try expectUsed(.output, .{}, &wireless, wireless_label, .automatic);
    try expectUsed(.input, .{}, &wireless, .built_in, .automatic);
    // Who knows that the plug has one chooses it.
    try expectUsed(.input, .{ .system = .headset }, &present, .headset, .chosen);
    try expectUsed(.input, .{ .app = .headset }, &present, .headset, .chosen);
}

const wireless_label: Choice = .{ .device = Device.init("bluez_output.02_00_00_00_00_01.1", "Studio Headphones").? };

test "Automatic is what PipeWire says it uses" {
    const names = "\tName: bluez_output.02_00_00_00_00_01.1\n\tDescription: Studio Headphones\n\tName: alsa_output.platform-3f902000.hdmi.hdmi-stereo\n\tDescription: Screen\n-\n-\n";
    const hdmi = testDevice("alsa_output.platform-3f902000.hdmi.hdmi-stereo", "Screen");
    try expectUsed(.output, .{}, &Present.parse("Default Sink: alsa_output.platform-3f902000.hdmi.hdmi-stereo\nDefault Source: x\n" ++ names).?, hdmi, .automatic);
    try expectUsed(.output, .{}, &Present.parse("Default Sink: " ++ own_output ++ "\n" ++ names).?, .speaker, .automatic);
    // One that isn't in the list says nothing, and neither does the monitor that stands in where there is no microphone.
    try expectUsed(.output, .{}, &Present.parse("Default Sink: gone\n" ++ names).?, wireless_label, .automatic);
    try expectUsed(.input, .{}, &Present.parse("Default Source: bluez_output.02_00_00_00_00_01.1.monitor\n" ++ names).?, .built_in, .automatic);
    // A choice goes before it.
    try expectUsed(.output, .{ .app = .speaker }, &Present.parse("Default Sink: bluez_output.02_00_00_00_00_01.1\n" ++ names).?, .speaker, .chosen);
}

test "the output and the input are chosen apart" {
    const present = Present.parse(test_output).?;
    // The one with an input of its own is used for it, and the other one for the output.
    try expectUsed(.output, .{}, &present, wireless_label, .automatic);
    try expectUsed(.input, .{}, &present, testDevice("alsa_input.usb-Generic_USB_Audio-00.analog-stereo", "USB Headset"), .automatic);
    try expectUsed(.output, .{ .system = .speaker }, &present, .speaker, .chosen);
    try expectUsed(.input, .{ .system = .built_in }, &present, .built_in, .chosen);
    // HDMI and what nobody knows are only used when they are chosen.
    var screen: Present = .{};
    screen.outputs.add("alsa_output.platform-3f902000.hdmi.hdmi-stereo", "Screen");
    screen.outputs.add("loopback", "Loopback");
    try expectUsed(.output, .{}, &screen, .speaker, .automatic);
    const hdmi = testDevice("alsa_output.platform-3f902000.hdmi.hdmi-stereo", "Screen");
    try expectUsed(.output, .{ .app = hdmi }, &screen, hdmi, .chosen);
}

test "an app goes before the system, and what is away is passed over until it is back" {
    const headset = testDevice("alsa_input.usb-Generic_USB_Audio-00.analog-stereo", "USB Headset");
    const all = Present.parse(test_output).?;
    const none: Present = .{};
    try expectUsed(.input, .{ .app = headset, .system = .built_in }, &all, headset, .chosen);
    try expectUsed(.input, .{ .app = headset, .system = .built_in }, &none, .built_in, .away);
    try expectUsed(.output, .{ .app = .speaker, .system = wireless_label }, &all, .speaker, .chosen);
    try expectUsed(.output, .{ .app = .system, .system = wireless_label }, &all, wireless_label, .chosen);
    // From the app to the system, and from there to Automatic.
    const other = testDevice("bluez_output.02_00_00_00_00_02.1", "Other");
    try expectUsed(.output, .{ .app = other, .system = wireless_label }, &all, wireless_label, .away);
    try expectUsed(.output, .{ .app = other, .system = wireless_label }, &none, .speaker, .away);
    try expectUsed(.output, .{ .app = .headphones }, &none, .speaker, .away);
    try expectUsed(.input, .{ .app = .headset, .system = .headset }, &none, .built_in, .away);
    // The plug has the say over the speaker. Without an answer about it there is none.
    try expectUsed(.output, .{ .system = .speaker }, &.{ .plug = true }, .headphones, .plugged);
    try expectUsed(.output, .{ .system = .headphones }, &.{ .plug = null }, .speaker, .away);
}

test "only an app with a choice names a device, and only who asks for it gets the headset microphone" {
    const headset = testDevice("alsa_input.usb-Generic_USB_Audio-00.analog-stereo", "USB Headset");
    try std.testing.expectEqual(null, (Picked{ .system = headset }).target(.input));
    try std.testing.expectEqualStrings(headset.device.name(), (Picked{ .app = headset }).target(.input).?);
    try std.testing.expectEqualStrings(own_input, (Picked{ .app = .built_in, .system = headset }).target(.input).?);
    try std.testing.expectEqualStrings(own_output, (Picked{ .app = .speaker }).target(.output).?);
    for ([_]struct { Picked, Line }{
        .{ .{}, .built_in },
        .{ .{ .system = .headset }, .headset },
        .{ .{ .app = .built_in, .system = .headset }, .built_in },
        .{ .{ .app = .headset, .system = .built_in }, .headset },
        // When it is away the system's choice counts.
        .{ .{ .app = headset, .system = .headset }, .headset },
        .{ .{ .app = headset }, .built_in },
    }) |case| {
        try std.testing.expectEqual(case[1], case[0].line(true));
        try std.testing.expectEqual(Line.built_in, case[0].line(false));
        try std.testing.expectEqual(Line.built_in, case[0].line(null));
    }
}

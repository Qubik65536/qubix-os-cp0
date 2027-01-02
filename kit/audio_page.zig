//! The page that chooses an output and a microphone: for the whole system in Settings, and for one app in Messages, Recorder and
//! Scope. It lists what is there now, and says what is in use and why. See audio_choice.zig for the rules.
//!
//!     page.open(.of(choices, may_look), .output);   // the app shows it
//!     switch (page.handleKey(event)) { .back => ..., .changed => ..., .none => {} }
//!     page.tick(elapsed_ms);                        // while it shows
//!     ui.submit(page.view(ui.builder(), "Recorder / Audio", null));

const std = @import("std");
const audio = @import("audio.zig");
const audio_choice = @import("audio_choice.zig");
const Devices = @import("audio_devices.zig").Devices;
const events = @import("event.zig");
const settings = @import("settings.zig");
const ui = @import("ui/ui.zig");

const Builder = ui.screens.Builder;
const Choice = audio_choice.Choice;
const KeyEvent = events.KeyEvent;
const Side = audio_choice.Side;

/// The fixed choices, every device, and a saved one that is away.
const max_rows = 12;
/// How many show at once. There is room for the sides above and two lines below.
const shown_rows = 4;

/// Invented devices for the emulator and for pictures: headphones are in the jack, and a screen is at the HDMI port.
fn sample() audio_choice.Present {
    var present: audio_choice.Present = .{ .plug = true };
    present.outputs.add("alsa_output.platform-3f902000.hdmi.hdmi-stereo", "Desk Screen");
    return present;
}

pub const AudioPage = struct {
    pub const Options = struct {
        /// Null in the emulator, in tests and in pictures, where the devices are invented.
        io: ?std.Io = null,
        /// The settings file, in which an app keeps its choices. Null keeps them in memory.
        file: ?File = null,
        /// Null for the system. Settings saves that itself, with its other values.
        app: ?settings.AudioApp = null,

        pub const File = struct { io: std.Io, path: []const u8 };

        /// For an app that reads its choices with audio.zig. `may_look` is that of hardware.zig.
        pub fn of(choices: audio.Choices, may_look: bool) Options {
            return .{
                .io = if (may_look) choices.io else null,
                .file = if (choices.path) |path| .{ .io = choices.io, .path = path } else null,
                .app = choices.app,
            };
        }
    };

    pub const Outcome = enum { none, back, changed };

    options: Options = .{},
    side: Side = .output,
    values: settings.Values = .{},
    devices: Devices = .{ .present = sample() },
    list: ui.ListState = .{ .rows = shown_rows, .scroll = .as_needed },
    save_failed: bool = false,

    /// Gets ready to ask what is there, without the page. Settings shows it in its rows.
    pub fn begin(self: *AudioPage, options: Options) void {
        self.options = options;
        const io = options.io orelse return;
        if (self.devices.io == null) self.devices.present = .{};
        self.devices.io = io;
    }

    /// Opens the page on the choice in use. An app's values come from the file.
    pub fn open(self: *AudioPage, options: Options, side: Side) void {
        self.begin(options);
        if (options.file) |file| if (options.app != null) {
            self.values = settings.load(file.io, file.path);
        };
        self.save_failed = false;
        self.devices.problem = null;
        self.devices.look();
        self.turnTo(side);
    }

    /// Stops asking PipeWire.
    pub fn close(self: *AudioPage) void {
        self.devices.close();
    }

    fn hasOutput(self: *const AudioPage) bool {
        return self.options.app != .scope;
    }

    fn picked(self: *const AudioPage, side: Side) audio_choice.Picked {
        return self.values.audio(self.options.app, side);
    }

    fn saved(self: *const AudioPage, side: Side) Choice {
        const both = self.picked(side);
        return if (self.options.app == null) both.system else both.app;
    }

    fn turnTo(self: *AudioPage, side: Side) void {
        self.side = side;
        self.list.reset();
        var buffer: [max_rows]Choice = undefined;
        const current = self.saved(side);
        for (self.rows(&buffer), 0..) |*choice, index| if (isSame(choice, &current)) {
            self.list.selected = index;
        };
        self.list.clamp(max_rows);
    }

    /// A device that was renamed is still the same.
    fn isSame(a: *const Choice, b: *const Choice) bool {
        if (std.meta.activeTag(a.*) != std.meta.activeTag(b.*)) return false;
        return a.* != .device or std.mem.eql(u8, a.device.name(), b.device.name());
    }

    /// What can be chosen now. What is chosen stays in the list when it is away.
    fn rows(self: *const AudioPage, buffer: *[max_rows]Choice) []Choice {
        var count: usize = 0;
        const has_plug = self.devices.present.plug orelse false;
        const fixed: [3]?Choice = switch (self.side) {
            .output => .{ null, if (has_plug) .headphones else .speaker, null },
            .input => .{ null, .built_in, if (has_plug) .headset else null },
        };
        for (fixed, 0..) |choice, index| {
            buffer[count] = if (index == 0) (if (self.options.app == null) .automatic else .system) else choice orelse continue;
            count += 1;
        }
        for (self.devices.present.list(self.side).all()) |device| {
            buffer[count] = .{ .device = device };
            count += 1;
        }
        const current = self.saved(self.side);
        for (buffer[0..count]) |*choice| if (isSame(choice, &current)) return buffer[0..count];
        buffer[count] = current;
        return buffer[0 .. count + 1];
    }

    fn isThere(self: *const AudioPage, choice: *const Choice) bool {
        const has_plug = self.devices.present.plug orelse false;
        return switch (choice.*) {
            .speaker => !has_plug,
            .headphones, .headset => has_plug,
            .device => |*device| self.devices.present.list(self.side).has(device),
            else => true,
        };
    }

    /// A choice of the system in a few words, with what it means now: "Automatic (Speaker)".
    pub fn summary(self: *const AudioPage, b: Builder, side: Side, choice: *const Choice) []const u8 {
        if (!self.isKnown()) return b.format("{s}", .{choice.shortLabel()});
        const resolved = audio_choice.resolve(side, &.{ .system = choice.* }, &self.devices.present);
        return switch (resolved.why) {
            .chosen => b.format("{s}", .{choice.shortLabel()}),
            .automatic => b.format("Automatic ({s})", .{resolved.used.shortLabel()}),
            // What is used counts more than what waits.
            .away, .plugged => b.format("{s} for Now", .{resolved.used.shortLabel()}),
        };
    }

    /// Whether anybody has said yet what is there.
    fn isKnown(self: *const AudioPage) bool {
        return self.devices.io == null or self.devices.has_looked;
    }

    fn choose(self: *AudioPage, choice: *const Choice) Outcome {
        // It is the saved one, and PipeWire still has it too. It takes no default that is away.
        if (choice.* == .device and !self.isThere(choice)) return .none;
        const before = self.values;
        self.values.chooseAudio(self.options.app, self.side, choice.*);
        self.save_failed = false;
        if (self.options.app != null) if (self.options.file) |file| {
            var kept = before;
            settings.saveChanges(file.io, file.path, &kept, &self.values) catch |err| {
                std.log.info("can't save {s}: {t}", .{ file.path, err });
                // The next sound reads the file, so nothing else would be true.
                self.values = before;
                self.save_failed = true;
                return .none;
            };
        };
        if (self.options.app == null) self.devices.setDefault(self.side, choice);
        return .changed;
    }

    pub fn handleKey(self: *AudioPage, event: KeyEvent) Outcome {
        if (!event.down or event.ctrl or event.alt) return .none;
        var plain = event;
        if (event.key == .character) plain.key = .{ .character = std.ascii.toLower(event.key.character) };
        if (self.options.app != null and self.hasOutput()) if (ui.nav(plain)) |direction| switch (direction) {
            .left, .right => {
                if (!event.repeat) self.turnTo(if (self.side == .output) .input else .output);
                return .none;
            },
            else => {},
        };
        var buffer: [max_rows]Choice = undefined;
        const shown = self.rows(&buffer);
        return switch (self.list.handleKey(plain, shown.len) orelse return .none) {
            .select => .none,
            .confirm => |row| if (event.repeat) .none else self.choose(&shown[row]),
            .cancel => if (event.repeat) .none else .back,
        };
    }

    pub fn tickInterval(self: *const AudioPage) ?u32 {
        return self.devices.tickInterval();
    }

    /// The selection stays on its choice when a device comes or goes.
    pub fn tick(self: *AudioPage, elapsed_ms: u32) void {
        var buffer: [max_rows]Choice = undefined;
        const before = self.rows(&buffer);
        const selected = before[@min(self.list.selected, before.len - 1)];
        self.devices.tick(elapsed_ms, true);
        const now = self.rows(&buffer);
        for (now, 0..) |*choice, index| if (isSame(choice, &selected)) {
            self.list.selected = index;
        };
        self.list.clamp(now.len);
    }

    /// What a choice does that its name doesn't say. Each fits on a line.
    fn noteOf(self: *const AudioPage, choice: *const Choice) []const u8 {
        if (!self.isThere(choice)) return switch (choice.*) {
            .speaker => "It is off while a plug is in.",
            .headphones, .headset => "It waits for a plug in the jack.",
            else => "It is used again when it's back.",
        };
        return switch (choice.*) {
            .system => "Settings, Sound decides.",
            .automatic => if (self.side == .output) "Bluetooth, USB, then the device's own." else "Earphones don't change it.",
            .speaker => "A plug in the jack turns it off.",
            .headphones => "They are in the jack.",
            .built_in => "It stays on when a plug is in.",
            .headset => "Silent if the plug has no microphone.",
            .device => |*device| switch (device.kind()) {
                .bluetooth => if (self.side == .output) "It is connected over Bluetooth." else "Music may sound worse meanwhile.",
                .usb => "It is connected over USB.",
                .hdmi => "It is the screen at the HDMI port.",
                .own, .other => "",
            },
        };
    }

    fn problem(self: *const AudioPage) ?[]const u8 {
        return if (self.save_failed) "The choice can't be saved." else self.devices.problem;
    }

    /// `notice` is a message of the app over the page.
    pub fn view(self: *const AudioPage, b: Builder, title: []const u8, notice: ?[]const u8) ui.screens.Screen {
        var buffer: [max_rows]Choice = undefined;
        const all = self.rows(&buffer);
        const current = self.saved(self.side);
        const first = self.list.first(all.len);
        var items: [shown_rows]ui.ListItem = undefined;
        const shown = all[first..@min(first + items.len, all.len)];
        for (items[0..shown.len], shown, first..) |*item, *choice, index| {
            const is_current = isSame(choice, &current);
            const words: []const u8 = if (self.isKnown() and !self.isThere(choice)) "Away" else if (is_current) "Chosen" else if (choice.* == .device) choice.device.kind().label() else "";
            item.* = .{
                .label = b.format("{s}", .{choice.label()}),
                .value = if (words.len > 0) words else null,
                .value_color = if (is_current) b.selectedRole(index == self.list.selected, .highlight) else null,
            };
        }
        const has_sides = self.options.app != null and self.hasOutput();
        const used = audio_choice.resolve(self.side, &self.picked(self.side), &self.devices.present);
        const now = if (self.isKnown()) b.format("Now: {s}", .{used.used.label()}) else "Now: ...";
        const selected = &all[@min(self.list.selected, all.len - 1)];
        // The hints have no room for them beside Z and C.
        if (has_sides) b.help(&.{.{ .key = "F/X", .action = "Select" }});
        return .{
            .title = title,
            .body = b.column(.{
                if (has_sides) b.tabs(&.{ .selected = @backingInt(self.side) }, &.{ "Output", "Input" }, .{ .style = .segmented }) else null,
                b.listWindow(&self.list, items[0..shown.len], all.len, .{ .density = .compact, .scroll_bar = true }),
                b.spacer(),
                b.text(now).color(.name).ellipsis().paddingX(.small),
                if (self.problem()) |text| b.text(text).color(.highlight).paddingX(.small) else b.text(self.noteOf(selected)).paddingX(.small),
            }).gap(.screen),
            .notification = notice,
            .hints = .of(if (has_sides)
                &.{ .{ .key = "Z/C", .action = "In/Out" }, .{ .key = "Ent", .action = "Use" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Use" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }
};

var test_canvas: @import("canvas.zig").Canvas = .{};

/// Presses the keys, with "\n" for Enter and "q" for Esc.
fn press(page: *AudioPage, keys: []const u8) AudioPage.Outcome {
    var outcome: AudioPage.Outcome = .none;
    for (keys) |character| outcome = page.handleKey(.{ .down = true, .key = switch (character) {
        '\n' => .{ .named = .enter },
        'q' => .{ .named = .esc },
        else => .{ .character = character },
    } });
    return outcome;
}

/// Draws the page in both themes, and checks that everything fits and that it shows these texts.
fn expectShown(page: *const AudioPage, texts: []const []const u8) !void {
    const Shown = struct {
        page: *const AudioPage,
        pub fn view(self: *const @This(), b: Builder) ui.screens.Screen {
            return self.page.view(b, "Recorder / Audio", null);
        }
    };
    const BuiltInTheme = @import("theme.zig").BuiltIn;
    for ([_]BuiltInTheme{ .default, .orange }) |built_in| {
        const theme = built_in.load();
        var frame: ui.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        ui.build(&frame, &Shown{ .page = page });
        frame.end();
        try std.testing.expect(!frame.overflowed and frame.problem == null);
        for (texts) |text| {
            var is_there = false;
            for (0..frame.count) |index| {
                const content = frame.element(@intCast(index)).content;
                if (content == .text and std.mem.eql(u8, content.text, text)) is_there = true;
            }
            if (!is_there) std.debug.print("the page doesn't show \"{s}\"\n", .{text});
            try std.testing.expect(is_there);
        }
    }
}

test "the page lists what is there, says what is in use, and keeps a choice that goes away" {
    var page: AudioPage = .{};
    page.open(.{ .app = .recorder }, .output);
    try expectShown(&page, &.{ "System Default", "Headphones", "Desk Screen", "Now: Headphones" });
    try std.testing.expectEqual(.changed, press(&page, "xx\n"));
    try expectShown(&page, &.{ "Desk Screen", "Chosen", "Now: Desk Screen" });
    // The screen is unplugged, and the plug too. The row stays, and Enter on it changes nothing.
    page.devices.present = .{ .plug = false };
    page.list.clamp(3);
    try expectShown(&page, &.{ "Speaker", "Desk Screen", "Away", "Now: Speaker" });
    try std.testing.expectEqual(.none, press(&page, "\n"));
    try std.testing.expect(page.values.recorder_output == .device);
    // The input has its own list and its own choice.
    _ = press(&page, "c");
    try expectShown(&page, &.{ "System Default", "Built-in Microphone", "Now: Built-in Microphone" });
    try std.testing.expect(page.values.recorder_input == .system);
    try std.testing.expectEqual(.back, press(&page, "q"));
    // The system's page has one side, and Automatic.
    page = .{};
    page.open(.{}, .input);
    try expectShown(&page, &.{ "Automatic", "Chosen", "Built-in Microphone", "Headset Microphone", "Now: Built-in Microphone" });
    _ = press(&page, "c");
    try std.testing.expectEqual(Side.input, page.side);
    try std.testing.expectEqual(.changed, press(&page, "xx\n"));
    try expectShown(&page, &.{ "Now: Headset Microphone", "Silent if the plug has no microphone." });
}

test "the selection stays on its device when another one comes, and every note fits" {
    var page: AudioPage = .{};
    page.open(.{ .app = .messages }, .output);
    for ([_][2][]const u8{ .{ "bluez_output.02_00_00_00_00_01.1", "A Pair of Headphones with a Very Long Name" }, .{ "alsa_output.usb-DAC-00.analog-stereo", "USB DAC" }, .{ "loopback", "Loopback" } }) |device| {
        page.devices.present.outputs.add(device[0], device[1]);
        page.devices.present.inputs.add(device[0], device[1]);
    }
    for (std.enums.values(Side)) |side| for ([_]?bool{ true, false, null }) |plug| for ([_]Choice{ .system, if (side == .output) .speaker else .built_in, if (side == .output) .headphones else .headset, .{ .device = audio_choice.Device.init("gone", "Gone").? } }) |choice| {
        page.devices.present.plug = plug;
        page.values.chooseAudio(.messages, side, choice);
        page.turnTo(side);
        for (0..9) |_| {
            try expectShown(&page, &.{});
            var buffer: [max_rows]Choice = undefined;
            const all = page.rows(&buffer);
            // One line under the list, without the edges of the screen and the room in front.
            try std.testing.expect(@import("font.zig").mono.measure(page.noteOf(&all[page.list.selected])) <= 308);
            _ = press(&page, "x");
        }
    };
    page.devices.problem = "PipeWire didn't take the change.";
    try expectShown(&page, &.{"PipeWire didn't take the change."});
}

test "a choice that can't be saved isn't taken" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    var page: AudioPage = .{};
    page.open(.{ .app = .messages, .file = .{ .io = io, .path = path } }, .output);
    try std.testing.expectEqual(.changed, press(&page, "x\n"));
    try std.testing.expectEqual(Choice.headphones, settings.load(io, path).messages_output);
    // A folder has its name.
    try directory.dir.deleteFile(io, "settings.conf");
    try directory.dir.createDir(io, "settings.conf", .default_dir);
    try std.testing.expectEqual(.none, press(&page, "f\n"));
    try expectShown(&page, &.{"The choice can't be saved."});
    try std.testing.expectEqual(Choice.headphones, page.values.messages_output);
}

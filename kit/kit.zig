//! The kit: the library that apps for Qubix OS are built with.

const app = @import("app.zig");
const audio_page = @import("audio_page.zig");
const canvas = @import("canvas.zig");
const child = @import("child.zig");
const command = @import("command.zig");
const date = @import("date.zig");
const device_controls = @import("device_controls.zig");
const event = @import("event.zig");
const fitting = @import("fit.zig");
const font = @import("font.zig");
const held_keys = @import("held_keys.zig");
const host = @import("host.zig");
const icon = @import("icon.zig");
const input = @import("input.zig");
const input_method = @import("input_method.zig");
/// The limits of the kit's fixed buffers, and the log line that says one was reached.
pub const limits = @import("limits.zig");
const linux = @import("linux.zig");
const marquee = @import("marquee.zig");
const password = @import("password.zig");
const pinyin = @import("pinyin.zig");
/// The app's side of the system's Pinyin program, which the runtime opens.
pub const pinyin_client = @import("pinyin_client.zig");
const pinyin_notice = @import("pinyin_notice.zig");
/// What the runtime draws once over an app when librime isn't installed.
pub const PinyinNotice = pinyin_notice.Notice;
/// What apps and the Pinyin program of the system say to each other.
pub const pinyin_protocol = @import("pinyin_protocol.zig");
const text_field = @import("text_field.zig");
const theme = @import("theme.zig");

/// Hears when Linux asks the app to end. See stopping.zig.
pub const stopping = @import("stopping.zig");
/// Runs apt-get as root: its commands, progress and errors. See apt.zig.
pub const apt = @import("apt.zig");
pub const battery = @import("battery.zig");
/// Sound in and out through the system's programs, such as arecord and aplay.
pub const audio = @import("audio.zig");
/// Which output and which microphone are used: the choices and the rules. See audio_choice.zig.
pub const audio_choice = @import("audio_choice.zig");
/// What PipeWire has to choose from, and how a choice is carried out. See audio_devices.zig.
pub const audio_devices = @import("audio_devices.zig");
/// Whether sound comes from the speaker or goes to headphones. See audio_route.zig.
pub const audio_route = @import("audio_route.zig");
/// Which cap an app has found: for the lock screen. See cap_record.zig.
pub const cap_record = @import("cap_record.zig");
/// The power, pins and overlay that a cap needs while its app runs, and the lines of `--check`.
pub const caps = @import("caps.zig");
/// The text that apps copy and paste, shared by all of them.
pub const clipboard = @import("clipboard.zig");
/// A client for D-Bus, through which programs on Linux call each other, such as BlueZ.
pub const dbus = @import("dbus.zig");
/// Debian packages: valid names and versions, which version is newer, and what dpkg has installed.
pub const debian = @import("debian.zig");
/// A round dial with north at the top, for the sky and for a radar.
pub const dial = @import("dial.zig");
/// The example of the system's tour that the app was opened for, and how it reports it done.
pub const example = @import("example.zig");
/// Places on the Earth: distance, bearing, and where to look for something in the sky.
pub const geo = @import("geo.zig");
/// Whether an app may touch the hardware and the system: yes on the device, no in the emulator.
pub const hardware = @import("hardware.zig");
/// A second run of the app's own program, with root if it needs it, for a change of the system
/// that is put back when the app ends.
pub const helper = @import("helper.zig");
/// When the count of Turn Off had the display. See cover.zig.
pub const cover = @import("cover.zig");
/// Turning the device off, and the seconds that count down meanwhile. See leaving.zig.
pub const leaving = @import("leaving.zig");
/// Which stay of an app in front this is, for a choice that must not outlast it. See front.zig.
pub const front = @import("front.zig");
/// The rules of a low battery.
pub const low_battery = @import("low_battery.zig");
/// The key codes of Linux, and what the keyboard of the device sends.
pub const keyboard = @import("keyboard.zig");
/// Where apps keep their files: the home folder, settings and state.
pub const paths = @import("paths.zig");
/// A small picture, such as the one an official app brings, in the colours of the theme.
pub const picture = @import("picture.zig");
/// A picture file, such as a photo, read beside the app and scaled to fit a box. See picture_reader.zig.
pub const picture_reader = @import("picture_reader.zig");
/// Where the user is, from GPS or by hand, and the screen that sets it.
pub const place = @import("place.zig");
/// PNG files: reads them row by row, and writes their parts.
pub const png = @import("png.zig");
/// Runs a program that receives with a USB receiver, and says why when it can't.
pub const relay = @import("relay.zig");
pub const rtl_sdr = @import("rtl_sdr.zig");
/// Screenshots, which the system takes with Fn+J.
pub const screenshot = @import("screenshot.zig");
pub const settings = @import("settings.zig");
/// SPI through Linux's spidev, for the radios and readers of the caps.
pub const spi = @import("spi.zig");
/// Local time: the time zone, and the date and time of day of a moment.
pub const time = @import("time.zig");
pub const ui = @import("ui/ui.zig");
pub const utf8 = @import("utf8.zig");
pub const wallpaper = @import("wallpaper.zig");
/// WAV files of 16-bit PCM.
pub const wav = @import("wav.zig");
pub const widgets = @import("widgets.zig");
/// The places of the time zone database.
pub const zones = @import("zones.zig");

/// The version of Qubix OS and its kit, such as 0.1.0.
pub const version: []const u8 = @import("config").version;

/// The revision of the C interface that an app's build.zig names, for c_app.zig to check. Null
/// when it names none, as the build of an app made before revision 2 does.
pub const app_interface: ?u32 = @import("config").app_interface;

pub const Action = app.Action;
/// The page that chooses an output and a microphone, for Settings and for one app. See audio_page.zig.
pub const AudioPage = audio_page.AudioPage;
/// The bindings of a screen: for each action its key and the hint that names it.
pub const Bindings = ui.bindings.Bindings;
pub const Binding = ui.bindings.Binding;
/// Builds the elements of a frame, in a view that returns a Screen.
pub const Builder = ui.screens.Builder;
pub const BuiltInTheme = theme.BuiltIn;
pub const Canvas = canvas.Canvas;
pub const Color = canvas.Color;
/// A program that runs beside the app, read and written without waiting.
pub const Command = command.Command;
/// The name of an app as people read it, from the name of its folder. See app_title.zig.
pub const appTitle = @import("app_title.zig").titleOf;
/// A question with two answers that says which was given: .confirmed, .cancelled or .pending.
pub const Confirmation = ui.confirmations.Confirmation;
pub const Context = app.Context;
pub const Date = date.Date;
/// The volume, mute and brightness of the device: reads them, and applies changes.
pub const DeviceControls = device_controls.DeviceControls;
pub const Level = event.Level;
pub const Levels = device_controls.Levels;
/// The orange keys for the music, for an app that plays in the background: see app.zig.
pub const Media = event.Media;
/// The state of a checkbox: off, on or mixed.
pub const Check = ui.screens.Check;
/// A checkbox's state and keys: Enter turns it over.
pub const CheckboxState = ui.controls.CheckboxState;
/// One of a few options side by side, with its keys: Z/C choose.
pub const ChoiceState = ui.controls.ChoiceState;
/// How many rows a list fits: standard, compact or dense.
pub const Density = ui.screens.Density;
/// A handle to an element of the frame being built.
pub const Element = ui.screens.Element;
pub const Environment = app.Environment;
/// The display alone, for a program without keys.
pub const Framebuffer = linux.Framebuffer;
/// Fields declared once, with the focus and the keys of a form. See ui/form.zig.
pub const Form = ui.forms.Form;
pub const Program = app.Program;
/// A variable that a program which practises gets.
pub const Variable = app.Variable;
pub const Event = event.Event;
pub const Modifiers = event.Modifiers;
/// The hints of a screen, from bindings or written by hand.
pub const Hints = ui.bindings.Hints;
pub const Icon = icon.Icon;
pub const IconBitmap = icon.Bitmap;
pub const InputMethod = input_method.InputMethod;
pub const InputLanguage = input_method.Language;
/// A command run to its end within a time limit, polled on ticks.
pub const Job = command.Job;
/// Who a held key belongs to, across changes of screen.
pub const HeldKeys = held_keys.HeldKeys;
/// The help that Fn+H opens over a screen: open and offer. See ui/help.zig.
pub const help = ui.help;
pub const KeyEvent = event.KeyEvent;
pub const ListState = ui.ListState;
/// A line too long for its room, which scrolls to its end and starts over. See marquee.zig.
pub const Marquee = marquee.Marquee;
pub const drawMarqueeLine = marquee.drawLine;
pub const ListOptions = ui.screens.ListOptions;
/// An app that is a menu of pages, each with its own state. See ui/navigation.zig.
pub const MenuApp = ui.navigation.MenuApp;
/// A layer that takes the keys while it is open, such as a question.
pub const Modal = ui.screens.Modal;
/// Why a program didn't work: it couldn't start, or ended with an error at once.
pub const Failure = child.Failure;
pub const Leave = child.Leave;
pub const LowBattery = event.LowBattery;
pub const OpenProgram = child.OpenProgram;
pub const NamedKey = event.NamedKey;
pub const Nav = ui.Nav;
/// The pages of an app that open from one place, for an app with a home of its own.
pub const Navigation = ui.navigation.Navigation;
/// Reads picture files for a box of some size. See picture_reader.zig.
pub const PictureReader = picture_reader.PictureReader;
/// The prompt for the user's password, for a step that needs root. See password.zig.
pub const Password = password.Password;
/// A label and its value, for a description list.
pub const Pair = ui.screens.Pair;
/// Ctrl+P, which shows a password that is being typed, and its hint.
pub const isShowKey = text_field.isShowKey;
pub const showHint = password.showHint;
/// What a view returns: the title, the body, the hints and any layers of a frame.
pub const Screen = ui.screens.Screen;
/// A value on a track between two limits, with its keys: Z/C move it by a step.
pub const SliderState = ui.controls.SliderState;
/// A count between two limits, shown as its number, with the keys of a slider.
pub const StepperState = ui.controls.StepperState;
/// A setting that is on or off, with its key: Enter turns it over.
pub const SwitchState = ui.controls.SwitchState;
/// Short text kept inside a struct. See text.zig.
pub const Text = @import("text.zig").Text;
/// How long a message stays, by its length. See text.zig.
pub const readingMs = @import("text.zig").readingMs;
pub const Theme = theme.Theme;
pub const Rect = canvas.Rect;
pub const Role = ui.Role;
pub const TabsState = ui.TabsState;
pub const TextField = text_field.TextField;
/// The key of a binding: a direction, a named key or a character.
pub const Trigger = ui.bindings.Trigger;
pub const Ui = ui.Ui;

/// How long Esc or Tab must be down to go Home or to lock.
pub const hold_ms = event.hold_ms;
/// Esc or Tab down for less than this is a tap.
pub const tap_ms = event.tap_ms;
/// Plain Esc or Tab, whose hold the system takes, or null for any other key.
pub const holdKey = child.holdKey;
pub const height = canvas.height;
/// The bytes that `Canvas.image` needs for a rectangle.
pub const imageSize = canvas.imageSize;
/// How many `Program.arguments` a program can have.
pub const max_arguments = child.max_arguments;
pub const max_frame_size = canvas.max_frame_size;
pub const max_open = child.max_open;
pub const max_scale = canvas.max_scale;
pub const preview_size = child.preview_size;
pub const width = canvas.width;

/// How many cells text or a code point takes: two for a Chinese character.
pub const cells = font.cells;
/// Text cut to a number of cells, keeping its start or its end and a suffix whole, with a
/// marker such as ~ where it was cut. See fit.zig.
pub const fit = fitting.fit;
pub const FitOptions = fitting.Options;
pub const cellsOf = font.cellsOf;
/// A field of a kit.Form: its label and the control that holds its value.
pub const field = ui.forms.field;
pub const clock = font.clock;
pub const large = font.large;
pub const mono = font.mono;
pub const nav = ui.nav;
/// A page of a kit.MenuApp: its name in the menu and its screen type.
pub const page = ui.navigation.page;
/// Whether L, M, Page Up or Page Down turns to the next page or to the one before.
pub const pageForward = ui.pageForward;
pub const run = app.run;
pub const small = font.small;

/// Whether the C header has the line for a value: "pgdn" in Zig is QUBIX_KEY_PGDN = 15 in C.
fn headerLists(header: []const u8, prefix: []const u8, name: []const u8, number: i64) !bool {
    var buffer: [64]u8 = undefined;
    const line = try @import("std").fmt.bufPrint(&buffer, "{s}{s} = {d}", .{ prefix, name, number });
    for (line[prefix.len..][0..name.len]) |*character| character.* = @import("std").ascii.toUpper(character.*);
    var from: usize = 0;
    while (@import("std").mem.indexOfPos(u8, header, from, line)) |at| : (from = at + 1) {
        // "= 1" must not match "= 10".
        const after = at + line.len;
        if (after < header.len and (header[after] == ',' or header[after] == ' ')) return true;
    }
    return false;
}

/// Checks that the header lists every value of an enum, numbered from first.
fn expectEnumListed(header: []const u8, prefix: []const u8, comptime E: type, first: i64) !void {
    const std = @import("std");
    for (std.meta.fieldNames(E), 0..) |name, index| {
        std.testing.expect(try headerLists(header, prefix, name, first + @as(i64, @intCast(index)))) catch |err| {
            std.debug.print("qubix.h lacks {s}{s}\n", .{ prefix, name });
            return err;
        };
    }
}

test "the C header lists every key, icon and value of the Ui with its number" {
    const std = @import("std");
    const header = @embedFile("include/qubix.h");
    for (std.enums.values(NamedKey), 1..) |key, number| try std.testing.expect(try headerLists(header, "QUBIX_KEY_", @tagName(key), @intCast(number)));
    for (std.enums.values(Icon), 0..) |drawing, number| try std.testing.expect(try headerLists(header, "QUBIX_ICON_", @tagName(drawing), @intCast(number)));
    for (std.meta.fieldNames(Role), 0..) |name, number| try std.testing.expect(try headerLists(header, "QUBIX_ROLE_", name, @intCast(number)));
    try expectEnumListed(header, "QUBIX_ALIGN_", ui.Align, 0);
    try expectEnumListed(header, "QUBIX_JUSTIFY_", ui.Justify, 0);
    try expectEnumListed(header, "QUBIX_CORNER_", ui.Corner, 0);
    try expectEnumListed(header, "QUBIX_TAB_STYLE_", ui.TabStyle, 0);
    try expectEnumListed(header, "QUBIX_CHART_STYLE_", ui.ChartStyle, 0);
    try std.testing.expect(try headerLists(header, "QUBIX_CHART_", "missing", ui.missing_sample));
    try expectEnumListed(header, "QUBIX_SCROLL_", ListState.Scroll, 0);
    try expectEnumListed(header, "QUBIX_NAV_", Nav, 1);
    try expectEnumListed(header, "QUBIX_LIST_", @typeInfo(ListState.Event).@"union".tag_type.?, 1);
    try expectEnumListed(header, "QUBIX_TABS_", @typeInfo(TabsState.Event).@"union".tag_type.?, 1);
    inline for (comptime std.meta.fieldNames(ui.Space)) |name| try std.testing.expect(try headerLists(header, "QUBIX_SPACE_", name, @field(ui.Space, name).pixels()));
    try std.testing.expect(try headerLists(header, "QUBIX_KEEP_", "start", 0));
    try std.testing.expect(try headerLists(header, "QUBIX_KEEP_", "end", 1));
}

test "the C header names the limits of the Ui" {
    const std = @import("std");
    const header = @embedFile("include/qubix.h");
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "elements", ui.max_elements));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "frame_text", ui.max_bytes));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "hints", ui.max_hints));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "help_keys", ui.help.max_keys));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "clipboard", clipboard.max_bytes));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "table_columns", @import("ui/table.zig").max_columns));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "chart_values", @import("ui/chart.zig").max_values));
    try std.testing.expect(try headerLists(header, "QUBIX_MAX_", "chart_guides", ui.max_chart_guides));
}

test "the C header gives the measures of the screen and the components" {
    const std = @import("std");
    const header = @embedFile("include/qubix.h");
    try std.testing.expect(try headerLists(header, "QUBIX_", "screen_width", width));
    try std.testing.expect(try headerLists(header, "QUBIX_", "screen_height", height));
    try std.testing.expect(try headerLists(header, "QUBIX_", "content_y", widgets.content.y));
    try std.testing.expect(try headerLists(header, "QUBIX_", "content_height", widgets.content.h));
    try std.testing.expect(try headerLists(header, "QUBIX_", "body_height", ui.body_height));
    try std.testing.expectEqual(0, widgets.content.x);
    try std.testing.expectEqual(width, widgets.content.w);
    try std.testing.expect(try headerLists(header, "QUBIX_", "row_height", ui.row_height));
    try std.testing.expect(try headerLists(header, "QUBIX_", "compact_height", ui.compact_height));
    try std.testing.expect(try headerLists(header, "QUBIX_", "dense_height", ui.dense_height));
    try std.testing.expect(try headerLists(header, "QUBIX_", "field_height", ui.field_height));
    try std.testing.expect(try headerLists(header, "QUBIX_", "screen_gap", ui.screen_gap));
    try std.testing.expect(try headerLists(header, "QUBIX_", "title_room", ui.title_room));
}

/// The names of the functions a text declares or exports: each qubix_ name right before "(".
fn functionNames(text: []const u8, buffer: [][]const u8) [][]const u8 {
    const std = @import("std");
    var count: usize = 0;
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, text, from, "qubix_")) |at| {
        var end = at + "qubix_".len;
        while (end < text.len and (std.ascii.isAlphanumeric(text[end]) or text[end] == '_')) end += 1;
        from = end;
        if (end == text.len or text[end] != '(' or (at > 0 and text[at - 1] == '"')) continue;
        const name = text[at..end];
        if (std.mem.startsWith(u8, name, "qubix_app_")) continue;
        for (buffer[0..count]) |seen| {
            if (std.mem.eql(u8, seen, name)) break;
        } else {
            buffer[count] = name;
            count += 1;
        }
    }
    return buffer[0..count];
}

test "the C header declares every function that c_app.zig exports, and no other" {
    const std = @import("std");
    const header = @embedFile("include/qubix.h");
    const source = @embedFile("c_app.zig");
    var declared_buffer: [256][]const u8 = undefined;
    var exported_buffer: [256][]const u8 = undefined;
    const declared = functionNames(header, &declared_buffer);
    var exported: usize = 0;
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |line| {
        const start = std.mem.indexOf(u8, line, "export fn qubix_") orelse continue;
        const name = line[start + "export fn ".len ..][0 .. std.mem.indexOfScalar(u8, line[start..], '(').? - "export fn ".len];
        exported_buffer[exported] = name;
        exported += 1;
    }
    for (exported_buffer[0..exported]) |name| {
        for (declared) |other| {
            if (std.mem.eql(u8, name, other)) break;
        } else {
            std.debug.print("qubix.h doesn't declare {s}\n", .{name});
            return error.TestUnexpectedResult;
        }
    }
    for (declared) |name| {
        for (exported_buffer[0..exported]) |other| {
            if (std.mem.eql(u8, name, other)) break;
        } else {
            std.debug.print("c_app.zig doesn't export {s}\n", .{name});
            return error.TestUnexpectedResult;
        }
    }
    try std.testing.expect(exported > 100);
}

test {
    @import("std").testing.refAllDecls(@This());
    _ = .{ app, apt, audio, audio_choice, audio_devices, audio_page, audio_route, battery, canvas, cap_record, caps, child, clipboard, command, cover, date, dbus, debian, dial, event, example, fitting, font, front, geo, held_keys, helper, host, icon, input, input_method, keyboard, leaving, linux, low_battery, marquee, password, paths, picture, picture_reader, pinyin, pinyin_client, pinyin_notice, pinyin_protocol, place, png, relay, rtl_sdr, screenshot, spi, stopping, text_field, theme, time, ui, utf8, wallpaper, wav, widgets, @import("inflate.zig"), @import("text.zig") };
}

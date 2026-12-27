//! The Builder and the Screen: how a view says what is on the screen. A view builds elements
//! with the Builder and returns a Screen: the title, the body, the hints and any layers, all in
//! one value that the kit lays out and paints.
//!
//!     pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
//!         return .{
//!             .title = "parts",
//!             .body = b.row(.{ b.text("Parts").grow(), b.textf("{d}", .{self.value}) }),
//!             .hints = keys.hints(),
//!         };
//!     }
//!
//! What lasts how long:
//!
//! - The app owns its state, such as a count or a ListState, from frame to frame.
//! - An Element lasts one frame. A part that several screens show is a function that builds a
//!   fresh one at each place, from state that the caller passes in.
//! - b.text, b.textf and the components copy their text into the frame, so a label printed
//!   into a local buffer is safe. Text the frame has already is not copied again. b.format
//!   gives frame text for a title or a label; b.borrowText takes text that stays put until the
//!   frame is painted, without a copy.
//! - Children, whether one, a tuple, an array or a slice, are attached during the call, so a
//!   local array of elements may end with the function.
//! - Descriptors such as list items and the data of a drawing are taken by value. What they
//!   point to, such as a bitmap, a text field or a list state, must last until the frame is
//!   painted: keep it in the app's state.
//!
//! All of it lives in fixed buffers: 256 elements and 8 KiB of text and drawing data a frame.

const std = @import("std");
const canvases = @import("../canvas.zig");
const icons = @import("../icon.zig");
const mono = @import("../font.zig").mono;
const themes = @import("../theme.zig");
const TextField = @import("../text_field.zig").TextField;
const widgets = @import("../widgets.zig");
const bindings = @import("bindings.zig");
const components = @import("components.zig");
const Confirmation = @import("confirmation.zig").Confirmation;
const controls = @import("controls.zig");
const elements = @import("element.zig");
const keys = @import("keys.zig");
const ui_module = @import("ui.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Ui = ui_module.Ui;
const Hints = bindings.Hints;

/// A handle to an element of the frame being built. It lasts until the frame is painted.
pub const Element = *elements.Element;

/// Where the body goes.
pub const Layout = enum {
    /// In the content box of the standard screen, with its margins, as on Home and in Search.
    standard,
    /// The whole room between the bars, for a screen of its own, such as a game.
    edge_to_edge,
};

/// A layer that takes the keys while it is open, such as a question. Its hints replace the
/// screen's until it closes.
pub const Modal = struct {
    content: Element,
    hints: Hints = .{},
};

/// Details over the bottom of an element, such as a list. A strip of it stays in view.
pub const Sheet = struct { over: Element, content: Element };

/// A short explanation beside an element, such as the setting that has the focus.
pub const Popover = struct { beside: Element, content: Element };

/// What a view returns: everything on the screen for this frame.
pub const Screen = struct {
    /// The title bar, with the device status on its right. Null leaves its room to the body.
    /// Text made for this frame comes from b.format.
    title: ?[]const u8 = null,
    /// How a long title is cut: .{ .keep = .end } for a path, so its last folder shows, and a
    /// suffix, such as the input language, that stays whole.
    title_fit: widgets.TitleFit = .{},
    /// What is between the bars: one element. A row or a column holds several.
    body: ?Element = null,
    /// The hint bar, usually from the bindings that handle the keys.
    hints: Hints = .{},
    /// The page dots at the right end of the hint bar.
    pages: ?widgets.PageIndicator = null,
    /// The text field that has the keys, in the app's state. While it spells a word its hints
    /// replace the screen's, and its candidates show over the body.
    focus: ?*const TextField = null,
    /// A question over the screen, which takes the keys while it is open.
    modal: ?Modal = null,
    /// A short message over the top of the screen.
    notification: ?[]const u8 = null,
    sheet: ?Sheet = null,
    popover: ?Popover = null,
    layout: Layout = .standard,
    /// What the title bar shows on the right, for this screen only, such as a status that a
    /// demo makes up.
    status: ?widgets.DeviceStatus = null,
};

/// How many rows a list fits in its room.
pub const Density = enum {
    /// Rows of 26 pixels, two line boxes, as on Home and in Search.
    standard,
    /// Rows as high as a compact control, 18 pixels. Rows with icons need the full height.
    compact,
    /// Rows of 16 pixels, for a short fixed list that must show every row, such as the eight
    /// Quick Controls.
    dense,
};

pub const ListOptions = struct {
    /// A thin bar in the margin right of the rows that shows which part of a longer list is
    /// in view.
    scroll_bar: bool = false,
    density: Density = .standard,
    /// Muted, with no row marked, as a disabled table.
    disabled: bool = false,
};

/// The state of a checkbox. Mixed: only some of a group are on.
pub const Check = enum { off, on, mixed };

/// A label and its value, as a description list shows them.
pub const Pair = struct { label: []const u8, value: []const u8 };

/// The type of a component's parameter, so the builder takes the same options.
fn Parameter(comptime function: anytype, comptime index: usize) type {
    return @typeInfo(@TypeOf(function)).@"fn".param_types[index].?;
}

/// Builds the elements of one frame. It can read the theme and the device status, and it can
/// make elements, but it can't change the bars, the focus or the canvas: what the screen has
/// is what the view returns.
pub const Builder = struct {
    /// The frame. Apps use the methods below.
    frame: *Ui,

    /// The theme the frame is drawn in.
    pub fn theme(self: Builder) *const Theme {
        return self.frame.theme;
    }

    /// The device status that the title bar shows.
    pub fn status(self: Builder) widgets.DeviceStatus {
        return self.frame.status;
    }

    /// Draws this frame in a theme of the screen's own, such as one just chosen in Settings,
    /// before the system applies it. Call it first: the selection of a list takes its look
    /// from the theme when it is built.
    pub fn useTheme(self: Builder, own: *const Theme) void {
        if (self.frame.count > 0) self.frame.report(.late_theme);
        self.frame.useTheme(own);
    }

    /// Keys that work here beside those of the hint bar, for the help that Fn+H opens, such as
    /// "ctrl+s" and "save". The hints are in it already. Their text must last until the frame is
    /// painted, as constant text and that of b.format do.
    pub fn help(self: Builder, others: []const widgets.Hint) void {
        self.frame.help(others);
    }

    /// This screen handles Fn+H itself, the key .help, such as to show a guide of its own.
    pub fn ownHelp(self: Builder) void {
        self.frame.ownHelp();
    }

    /// A line of text, copied into the frame. Several lines with .wrap().
    pub fn text(self: Builder, value: []const u8) Element {
        return self.frame.text(value);
    }

    /// Text printed into the frame, as an element, such as "60%".
    pub fn textf(self: Builder, comptime format_string: []const u8, arguments: anytype) Element {
        return self.frame.textf(format_string, arguments);
    }

    /// Text printed into the frame, for a title, a label or a list item.
    pub fn format(self: Builder, comptime format_string: []const u8, arguments: anytype) []const u8 {
        return self.frame.print(format_string, arguments);
    }

    /// A line of text that isn't copied. It must stay put until the frame is painted, as
    /// constant text or text in the app's state does.
    pub fn borrowText(self: Builder, value: []const u8) Element {
        return self.frame.new(.{ .text = value });
    }

    /// Children side by side: an element, an optional one, or a tuple, array or slice of them.
    pub fn row(self: Builder, children: anytype) Element {
        return self.frame.row().child(children);
    }

    /// Children one under the other, in the same forms as row.
    pub fn column(self: Builder, children: anytype) Element {
        return self.frame.column().child(children);
    }

    /// An empty box, for a shape, a colour or children placed with child.
    pub fn box(self: Builder) Element {
        return self.frame.box();
    }

    /// An empty box that grows: it pushes what follows it to the end.
    pub fn spacer(self: Builder) Element {
        return self.frame.spacer();
    }

    pub fn icon(self: Builder, value: icons.Icon) Element {
        return self.frame.icon(value);
    }

    /// An icon read at run time, such as that of an installed app. It must last until the
    /// frame is painted.
    pub fn bitmap(self: Builder, value: *const icons.Bitmap) Element {
        return self.frame.bitmap(value);
    }

    /// A copy of a value in the frame, such as an icon read at run time that a local variable
    /// holds. Null when the frame's storage is full.
    pub fn keep(self: Builder, value: anytype) ?*const @TypeOf(value) {
        return self.frame.keep(value);
    }

    /// A drawing of the app's own in the rect that layout gives it. The data is copied, so
    /// pass a pointer for large state. Give it a size, or let it grow.
    pub fn paint(
        self: Builder,
        data: anytype,
        comptime function: fn (data: @TypeOf(data), canvas: *Canvas, rect: Rect, theme: *const Theme) void,
    ) Element {
        return self.frame.paint(data, function);
    }

    /// A text field from the app's state. Building it gives it no keys: the screen's focus
    /// says which field has them.
    pub fn input(self: Builder, field: *const TextField, prompt_text: []const u8) Element {
        return self.inputWith(field, prompt_text, .{});
    }

    /// A text field that may show without its cursor, where another field has the keys, or
    /// marked wrong. A form draws its fields so.
    pub fn inputWith(self: Builder, field: *const TextField, prompt_text: []const u8, look: TextField.Look) Element {
        return self.frame.new(.{ .input = .{ .field = field, .prompt = self.frame.keepBytes(prompt_text), .look = look } }).fillWidth();
    }

    /// The rows of a kit.Form: each field's label, marked where the focus is, and its control.
    pub fn form(self: Builder, fields: anytype) Element {
        return fields.view(self);
    }

    fn legacyList(options: ListOptions) components.ListOptions {
        return .{ .scroll_bar = options.scroll_bar, .compact = options.density == .compact, .dense = options.density == .dense, .disabled = options.disabled };
    }

    /// The rows in view of a list: names, or ListItems with values and icons. The state says
    /// which is selected and how many rows show; only those rows are built.
    pub fn list(self: Builder, state: *const keys.ListState, items: anytype, options: ListOptions) Element {
        return components.list(self.frame, state, items, legacyList(options));
    }

    /// A list of which only the rows in view are given, from state.first(total) on.
    pub fn listWindow(self: Builder, state: *const keys.ListState, shown: anytype, total: usize, options: ListOptions) Element {
        return components.listWindow(self.frame, state, shown, total, legacyList(options));
    }

    pub fn listRow(self: Builder, item: components.ListItem, selected: bool) Element {
        return components.listRow(self.frame, item, selected);
    }

    /// A checkbox: off, on, or mixed when only some of a group are on.
    pub fn checkbox(self: Builder, label: []const u8, options: struct { check: Check = .off, disabled: bool = false }) Element {
        return components.checkbox(self.frame, label, .{ .checked = options.check == .on, .mixed = options.check == .mixed, .disabled = options.disabled });
    }

    /// Labels and values in two columns, one pair to a line, the values lined up.
    pub fn descriptionList(self: Builder, pairs: []const Pair, options: struct { selected: ?usize = null }) Element {
        var label_width: i32 = 0;
        for (pairs) |each| label_width = @max(label_width, mono.measure(each.label));
        const all = self.frame.column().gap(.medium);
        for (pairs, 0..) |each, index| {
            _ = all.child(components.pair(self.frame, each.label, each.value, .{ .label_width = label_width, .selected = options.selected == index }));
        }
        return all;
    }

    /// A question for the screen's modal: its box, with the selected answer filled, and the
    /// hints of the keys that answer it.
    pub fn dialog(self: Builder, question: *const Confirmation) Modal {
        const answers = question.answers();
        const labels = [2][]const u8{ question.label(answers[0]), question.label(answers[1]) };
        const focus: keys.TabsState = .{ .selected = question.selectedIndex() };
        const disabled: ?usize = if (!question.confirm_disabled) null else if (answers[0] == .confirm) 0 else 1;
        return .{ .content = components.dialogBoxWith(self.frame, question.message, &labels, &focus, disabled), .hints = question.hints() };
    }

    /// The box of a question of the app's own, with a button for each answer and the selected
    /// one filled. Give it to the screen as a modal, with the hints of the keys that answer it.
    pub fn dialogBox(self: Builder, message: []const u8, answers: []const []const u8, focus: *const keys.TabsState) Element {
        return components.dialogBox(self.frame, message, answers, focus);
    }

    /// The same box with an answer that shows but can't be given, kept in the disabled colour.
    pub fn dialogBoxWith(self: Builder, message: []const u8, answers: []const []const u8, focus: *const keys.TabsState, disabled_answer: ?usize) Element {
        return components.dialogBoxWith(self.frame, message, answers, focus, disabled_answer);
    }

    /// The look of a selected list row on a box of the app's own: filled or framed, as the
    /// theme says.
    pub fn selectable(self: Builder, element: Element, selected: bool) Element {
        return components.selectable(self.frame, element, selected);
    }

    /// The look of a selected tile of Home on a box of the app's own.
    pub fn selectableTile(self: Builder, element: Element, selected: bool) Element {
        return components.selectableTile(self.frame, element, selected);
    }

    /// The role of a part with a colour of its own inside a selectable box.
    pub fn selectedRole(self: Builder, selected: bool, role: elements.Role) elements.Role {
        return components.selectedRole(self.frame, selected, role);
    }

    pub fn tabs(self: Builder, state: *const keys.TabsState, labels: []const []const u8, options: Parameter(components.tabs, 3)) Element {
        return components.tabs(self.frame, state, labels, options);
    }

    pub fn button(self: Builder, label: []const u8, options: Parameter(components.button, 2)) Element {
        return components.button(self.frame, label, options);
    }

    pub fn radio(self: Builder, label: []const u8, options: Parameter(components.radio, 2)) Element {
        return components.radio(self.frame, label, options);
    }

    /// A switch: on or off as a bool says, or as a kit.SwitchState says, muted when it is
    /// disabled.
    pub fn toggleSwitch(self: Builder, on: anytype, options: Parameter(components.toggleSwitch, 2)) Element {
        if (@TypeOf(on) == *const controls.SwitchState or @TypeOf(on) == *controls.SwitchState) {
            var own = options;
            own.disabled = options.disabled or on.disabled;
            return components.toggleSwitch(self.frame, on.value, own);
        }
        return components.toggleSwitch(self.frame, on, options);
    }

    /// A track: a percentage, or where a kit.SliderState is between its limits, muted when it
    /// is disabled.
    pub fn slider(self: Builder, value: anytype, options: Parameter(components.slider, 2)) Element {
        if (@TypeOf(value) == *const controls.SliderState or @TypeOf(value) == *controls.SliderState) {
            var own = options;
            own.disabled = options.disabled or value.disabled;
            return components.slider(self.frame, value.percent(), own);
        }
        return components.slider(self.frame, value, options);
    }

    /// The number of a kit.StepperState between marks that say which way it can still go.
    pub fn stepper(self: Builder, state: *const controls.StepperState) Element {
        const widest = @max(mono.measure(self.format("{d}", .{state.min})), mono.measure(self.format("{d}", .{state.max})));
        const at_min = state.disabled or state.value <= state.min;
        const at_max = state.disabled or state.value >= state.max;
        return self.row(.{
            self.text("<").color(if (at_min) elements.Role.muted else .highlight),
            self.textf("{d}", .{state.value}).width(widest).textAlign(.center).color(if (state.disabled) elements.Role.muted else .name),
            self.text(">").color(if (at_max) elements.Role.muted else .highlight),
        }).alignment(.center).gap(.medium);
    }

    /// The options of a kit.ChoiceState as a segmented control, the chosen one filled.
    pub fn choice(self: Builder, state: *const controls.ChoiceState) Element {
        const focus: keys.TabsState = .{ .selected = @min(state.value, state.labels.len -| 1), .disabled = state.disabled };
        return components.tabs(self.frame, &focus, state.labels, .{ .style = .segmented });
    }

    pub fn progress(self: Builder, percent: u8, options: Parameter(components.progress, 2)) Element {
        return components.progress(self.frame, percent, options);
    }

    pub fn badge(self: Builder, count: usize, options: Parameter(components.badge, 2)) Element {
        return components.badge(self.frame, count, options);
    }

    pub fn keyBadge(self: Builder, key: []const u8) Element {
        return components.keyBadge(self.frame, key);
    }

    pub fn emptyState(self: Builder, message: []const u8, options: Parameter(components.emptyState, 2)) Element {
        return components.emptyState(self.frame, message, options);
    }

    pub fn spinner(self: Builder, angle: f32, running: bool) Element {
        return components.spinner(self.frame, angle, running);
    }

    pub fn scrollBar(self: Builder, first: usize, visible: usize, total: usize) Element {
        return components.scrollBar(self.frame, first, visible, total);
    }

    pub fn tile(self: Builder, shown: icons.Icon, name: []const u8, selected: bool) Element {
        return components.tile(self.frame, shown, name, selected);
    }

    pub fn pair(self: Builder, label: []const u8, value: []const u8, options: Parameter(components.pair, 3)) Element {
        return components.pair(self.frame, label, value, options);
    }

    pub fn accordion(self: Builder, title: []const u8, open: bool, body: Element, options: Parameter(Ui.accordion, 4)) Element {
        return Ui.accordion(self.frame, title, open, body, options);
    }

    pub fn alert(self: Builder, title: []const u8, message: []const u8, options: Parameter(Ui.alert, 3)) Element {
        return Ui.alert(self.frame, title, message, options);
    }

    pub fn chart(self: Builder, values: []const i32, options: Parameter(Ui.chart, 2)) Element {
        return Ui.chart(self.frame, values, options);
    }

    pub fn menu(self: Builder, state: *const keys.TabsState, labels: []const []const u8) Element {
        return Ui.menu(self.frame, state, labels);
    }

    pub fn prompt(self: Builder, value: Parameter(Ui.prompt, 1), max_width: i32) Element {
        return Ui.prompt(self.frame, value, max_width);
    }

    pub fn rating(self: Builder, value: usize, most: usize, options: Parameter(Ui.rating, 3)) Element {
        return Ui.rating(self.frame, value, most, options);
    }

    pub fn select(self: Builder, labels: []const []const u8, saved: usize, options: Parameter(Ui.select, 3)) Element {
        return Ui.select(self.frame, labels, saved, options);
    }

    pub fn skeleton(self: Builder, characters: usize) Element {
        return Ui.skeleton(self.frame, characters);
    }

    pub fn splitView(self: Builder, first: Element, second: Element, options: Parameter(Ui.splitView, 3)) Element {
        return Ui.splitView(self.frame, first, second, options);
    }

    pub fn steps(self: Builder, names: []const []const u8, current: usize, options: Parameter(Ui.steps, 3)) Element {
        return Ui.steps(self.frame, names, current, options);
    }

    pub fn table(self: Builder, columns: []const ui_module.TableColumn, rows: []const []const []const u8, options: Parameter(Ui.table, 3)) Element {
        return Ui.table(self.frame, columns, rows, options);
    }
};

// Too large for the stack.
var canvas: Canvas = .{};
var expected: Canvas = .{};

fn testContext(theme: *const Theme) @import("../app.zig").Context {
    return .{ .theme = theme, .status = .{} };
}

const app_names = [_][]const u8{ "files", "gps", "ssh", "settings", "store" };
const keep_or_reset = [_][]const u8{ "Keep", "Reset" };

const screen_keys = bindings.Bindings(enum { open, back }).init(.{
    .open = .press(.enter, "Open"),
    .back = .press(.esc, "Back"),
});

const question_keys = bindings.Bindings(enum { left, right, choose, keep }).init(.{
    .left = .press(.left, ""),
    .right = .press(.right, ""),
    .choose = .press(.enter, "Choose"),
    .keep = .press(.esc, "Keep"),
}).group(.left, .right, "Move");

/// The same screen built both ways: with the Ui, and as a Screen.
const Both = struct {
    rows: keys.ListState = .{ .rows = 3, .selected = 2 },
    question: ?keys.TabsState = null,

    fn legacy(self: *const Both, ui: *Ui) void {
        ui.title("Find");
        if (self.question == null) {
            ui.hint("Ent", "Open");
            ui.hint("Esc", "Back");
        } else {
            ui.hint("Z/C", "Move");
            ui.hint("Ent", "Choose");
            ui.hint("Esc", "Keep");
        }
        ui.add(.{ ui.list(&self.rows, &app_names, .{ .scroll_bar = true }), ui.text("5 apps").color(.highlight) });
        if (self.question) |*choice| ui.dialog("Reset the count?", &keep_or_reset, choice);
    }

    pub fn view(self: *const Both, b: Builder) Screen {
        return .{
            .title = "Find",
            .body = b.column(.{ b.list(&self.rows, &app_names, .{ .scroll_bar = true }), b.text("5 apps").color(.highlight) }).gap(.screen),
            .hints = screen_keys.hints(),
            .modal = if (self.question) |*choice| .{ .content = b.dialogBox("Reset the count?", &keep_or_reset, choice), .hints = question_keys.hints() } else null,
        };
    }
};

const Legacy = struct {
    both: *const Both,

    pub fn view(self: *const Legacy, ui: *Ui) void {
        self.both.legacy(ui);
    }
};

/// Builds a screen in a frame and lays it out, for the tests that look at the result.
fn frameOf(ui: *Ui, subject: anytype, theme: *const Theme) void {
    canvas.clear(theme.background);
    ui.* = .begin(&canvas, testContext(theme));
    ui_module.build(ui, subject);
    ui.end();
}

test "a view that returns a screen draws what the same view with the Ui draws" {
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        for ([_]?keys.TabsState{ null, .{}, .{ .selected = 1 } }) |question| {
            const both: Both = .{ .question = question };
            ui_module.draw(&Legacy{ .both = &both }, &expected, testContext(&theme));
            ui_module.draw(&both, &canvas, testContext(&theme));
            try std.testing.expectEqualSlices(canvases.Color, &expected.pixels, &canvas.pixels);
        }
    }
}

test "a dialog's hints replace the screen's, which come back when it closes" {
    const theme = themes.BuiltIn.default.load();
    var both: Both = .{ .question = .{} };
    var ui: Ui = undefined;
    frameOf(&ui, &both, &theme);
    try std.testing.expectEqualStrings("Z/C", ui.fittingHints()[0].key);
    try std.testing.expectEqualStrings("Keep", ui.fittingHints()[2].action);
    both.question = null;
    frameOf(&ui, &both, &theme);
    try std.testing.expectEqual(2, ui.fittingHints().len);
    try std.testing.expectEqualStrings("Ent", ui.fittingHints()[0].key);
}

/// A part of a screen: rows printed through one local buffer, as an app might.
fn numberedRows(b: Builder, count: usize) Element {
    const rows = b.column(.{});
    for (0..count) |index| {
        var buffer: [16]u8 = undefined;
        _ = rows.child(b.text(std.fmt.bufPrint(&buffer, "row {d}", .{index}) catch unreachable));
    }
    return rows;
}

const Reuse = struct {
    pub fn view(_: *const Reuse, b: Builder) Screen {
        return .{
            .title = "two lists",
            .body = b.row(.{ numberedRows(b, 3).grow(), numberedRows(b, 2).grow() }),
            .hints = screen_keys.hints(),
        };
    }
};

test "text from a reused local buffer stays distinct, and a part used twice leaves the screen alone" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = undefined;
    frameOf(&ui, &Reuse{}, &theme);
    const body = ui.element(ui.body_index);
    const left = ui.element(body.first);
    var texts: [3][]const u8 = undefined;
    var children = left.iterator();
    var count: usize = 0;
    while (children.next()) |each| : (count += 1) texts[count] = each.content.text;
    try std.testing.expectEqualStrings("row 0", texts[0]);
    try std.testing.expectEqualStrings("row 2", texts[2]);
    try std.testing.expectEqualStrings("two lists", ui.title_text.?);
    try std.testing.expectEqual(2, ui.fittingHints().len);
    try std.testing.expectEqual(null, ui.problem);
}

test "an element in a second parent, or from an earlier frame, is reported and left out" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&canvas, testContext(&theme));
    const b = ui.builder();
    const label = b.text("once");
    const first = b.row(label);
    const second = b.row(label);
    try std.testing.expectEqual(ui_module.Problem.attached_twice, ui.problem.?);
    try std.testing.expectEqual(first.first, label.index);
    try std.testing.expectEqual(elements.none, second.first);
    const kept = b.text("earlier");
    ui.end();

    var later: Ui = .begin(&canvas, testContext(&theme));
    const lb = later.builder();
    const fresh = lb.row(kept);
    try std.testing.expectEqual(ui_module.Problem.stale_element, later.problem.?);
    try std.testing.expectEqual(elements.none, fresh.first);
    later.end();
}

const Unattached = struct {
    field: *const TextField,

    pub fn view(self: *const Unattached, b: Builder) Screen {
        _ = b.input(self.field, "~$");
        return .{ .title = "Plain", .body = b.text("nothing typed here") };
    }
};

test "an input that the screen doesn't use has no effect on it" {
    const theme = themes.BuiltIn.default.load();
    var field: TextField = .init(8);
    _ = field.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    var ui: Ui = undefined;
    frameOf(&ui, &Unattached{ .field = &field }, &theme);
    try std.testing.expectEqual(null, ui.focus);
    try std.testing.expectEqual(0, ui.fittingHints().len);
    // No hint bar: the body may reach the bottom of the screen.
    try std.testing.expectEqual(canvases.height, ui.element(ui.body_index).rect.y + ui.element(ui.body_index).rect.h + 1);
}

const EdgeToEdge = struct {
    pub fn view(_: *const EdgeToEdge, b: Builder) Screen {
        return .{ .title = "Game", .body = b.box().background(.tile), .layout = .edge_to_edge, .hints = screen_keys.hints() };
    }
};

test "the body has the standard margins once, or none edge to edge" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = undefined;
    frameOf(&ui, &Reuse{}, &theme);
    try std.testing.expectEqual(Rect{ .x = 4, .y = 22, .w = 312, .h = 130 }, ui.element(ui.body_index).rect);
    frameOf(&ui, &EdgeToEdge{}, &theme);
    try std.testing.expectEqual(Rect{ .x = 0, .y = widgets.content.y, .w = canvases.width, .h = widgets.content.h }, ui.element(ui.body_index).rect);
}

const Preview = struct {
    own: *const Theme,
    late: bool = false,

    pub fn view(self: *const Preview, b: Builder) Screen {
        if (!self.late) b.useTheme(self.own);
        const rows = b.list(&.{}, &app_names, .{});
        if (self.late) b.useTheme(self.own);
        return .{ .title = "Settings", .body = rows };
    }
};

test "a theme preview comes first, and one that comes late is reported" {
    const theme = themes.BuiltIn.default.load();
    const own = themes.BuiltIn.orange.load();
    var ui: Ui = undefined;
    frameOf(&ui, &Preview{ .own = &own }, &theme);
    try std.testing.expectEqual(null, ui.problem);
    try std.testing.expectEqual(own.background, canvas.pixels[canvases.width * 100 + 2]);
    frameOf(&ui, &Preview{ .own = &own, .late = true }, &theme);
    try std.testing.expectEqual(ui_module.Problem.late_theme, ui.problem.?);
}

test "named options: one density, one check value and pairs of label and value" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&canvas, testContext(&theme));
    const b = ui.builder();
    const dense = b.list(&.{}, &app_names, .{ .density = .dense });
    const mixed = b.checkbox("all", .{ .check = .mixed });
    const described = b.descriptionList(&.{ .{ .label = "Name", .value = "qubix" }, .{ .label = "Size", .value = "4 KiB" } }, .{ .selected = 1 });
    ui.submit(.{ .body = b.column(.{ dense, mixed, described }) });
    ui.end();
    try std.testing.expectEqual(5 * components.dense_height, dense.rect.h);
    // The mark of mixed is a short bar.
    try std.testing.expectEqual(2, ui.element(ui.element(mixed.first).first).rect.h);
    // The values line up after the widest label.
    const first_value = ui.element(ui.element(described.first).last);
    const second_value = ui.element(ui.element(described.last).last);
    try std.testing.expectEqual(first_value.rect.x, second_value.rect.x);
}

test "a sheet beside an element that isn't on the screen is reported" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&canvas, testContext(&theme));
    const b = ui.builder();
    const elsewhere = b.text("not shown");
    ui.submit(.{ .body = b.text("shown"), .sheet = .{ .over = elsewhere, .content = b.text("details") } });
    ui.end();
    try std.testing.expectEqual(ui_module.Problem.missing_anchor, ui.problem.?);
}

test "every function of the builder compiles" {
    std.testing.refAllDecls(Builder);
}

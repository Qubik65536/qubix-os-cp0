//! The Ui: the frame a screen is built in. It keeps the elements of one frame in a fixed
//! buffer, lays them out and paints them when the frame ends, and draws on top what every
//! screen shares: the title bar, the hint bar, dialogs, sheets, popovers and notifications. So
//! an app says what is on the screen, and never where a layer goes.
//!
//! A view builds its elements with a kit.Builder and returns a kit.Screen (see builder.zig):
//!
//!     pub fn view(self: *const App, b: kit.Builder) kit.Screen {
//!         return .{ .title = "Find", .body = b.list(&self.results, names, .{}), .hints = keys.hints() };
//!     }
//!
//! The older form takes the Ui itself and returns nothing; the kit draws both the same way:
//!
//!     pub fn view(self: *const App, ui: *kit.Ui) void {
//!         ui.title("Find");
//!         ui.hint("Ent", "Open");
//!         ui.add(.{ ui.input(&self.query, "~$"), ui.list(&self.results, names, .{}) });
//!     }
//!
//! One Ui is open at a time. Elements live until the frame ends, and so must the text they
//! show. A Builder copies text into the frame; with the Ui, ui.print keeps text that is made
//! for one frame.

const builtin = @import("builtin");
const std = @import("std");
const app = @import("../app.zig");
const canvases = @import("../canvas.zig");
const mono = @import("../font.zig").mono;
const icons = @import("../icon.zig");
const themes = @import("../theme.zig");
const TextField = @import("../text_field.zig").TextField;
const widgets = @import("../widgets.zig");
const components = @import("components.zig");
const elements = @import("element.zig");
const keys = @import("keys.zig");
const limits = @import("../limits.zig");
const builders = screens;
const layout = @import("layout.zig");
const painting = @import("paint.zig");
const charts = @import("chart.zig");
const popovers = @import("popover.zig");
const sheets = @import("sheet.zig");
const tables = @import("table.zig");
const splits = @import("split_view.zig");
const accordions = @import("accordion.zig");
const alerts = @import("alert.zig");
const menus = @import("menu.zig");
const ratings = @import("rating.zig");
const selects = @import("select.zig");
const sequences = @import("steps.zig");
const helps = @import("help.zig");
const prompts = @import("prompt.zig");
const skeletons = @import("skeleton.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const none = elements.none;

pub const bindings = @import("bindings.zig");
pub const confirmations = @import("confirmation.zig");
pub const controls = @import("controls.zig");
pub const forms = @import("form.zig");
pub const help = helps;
pub const navigation = @import("navigation.zig");
pub const screens = @import("builder.zig");

const Confirmation = confirmations.Confirmation;

pub const Align = elements.Align;
pub const ChartStyle = charts.ChartStyle;
/// A labelled line across a chart.
pub const ChartGuide = charts.Guide;
pub const max_chart_guides = charts.max_guides;
/// A sample of a chart that wasn't taken: its slot stays empty.
pub const missing_sample = charts.missing;
pub const TableColumn = tables.Column;
pub const Corner = elements.Corner;
pub const Element = elements.Element;
pub const Part = elements.Part;
pub const Font = elements.Font;
pub const Justify = elements.Justify;
pub const ListItem = components.ListItem;
pub const ListOptions = components.ListOptions;
pub const ListState = keys.ListState;
pub const Prompt = prompts.Prompt;
pub const Nav = keys.Nav;
pub const Role = elements.Role;
pub const ScrollData = components.ScrollData;
pub const Space = elements.Space;
pub const TabStyle = components.TabStyle;
pub const TabsState = keys.TabsState;
pub const nav = keys.nav;
pub const pageForward = keys.pageForward;

pub const compact_height = components.compact_height;
pub const dense_height = components.dense_height;
pub const field_height = components.field_height;
pub const row_height = components.row_height;
pub const screen_gap = components.screen_gap;
pub const drawScrollBar = components.drawScrollBar;
/// Cells of a title: half the bar. The title bar cuts a longer one, keeping its start or its
/// end and a suffix whole, as the screen's title_fit says.
pub const title_room = widgets.title_room;
pub const TitleFit = widgets.TitleFit;

/// Where the content of the standard screen sits between the bars: 4 pixels from the sides,
/// a gap below the title bar's line, and 1 pixel above the hint bar's line, as its badges are.
/// So the content box is 312 by 130 pixels, at 4, 22.
pub const screen_padding: elements.Sides = .{ .top = screen_gap, .right = Space.small.pixels(), .bottom = 1, .left = Space.small.pixels() };

/// The height of the content box of the standard screen: 130 pixels.
pub const body_height = widgets.content.h - screen_padding.top - screen_padding.bottom;

/// The height left in the content box for one part, such as a list, after the parts above and
/// below it, each a screen gap away: roomLeft(&.{field_height}) is the room under a field.
pub fn roomLeft(parts: []const i32) i32 {
    var room: i32 = body_height;
    for (parts) |part| room -= part + screen_gap;
    return room;
}

/// How many whole rows of a height fit in a room. A list's ListState.rows takes it, so that
/// drawing, scrolling and paging agree before the screen is drawn:
///
///     .rows = kit.ui.rowsThatFit(kit.ui.roomLeft(&.{kit.ui.field_height}), kit.ui.row_height)
pub fn rowsThatFit(room: i32, height: i32) usize {
    return @intCast(@max(0, @divTrunc(room, height)));
}

pub const max_elements = 256;
/// Room for text that the Ui keeps or prints, and for the data of drawings, each frame.
pub const max_bytes = 8192;
pub const max_hints = bindings.max_hints;
/// Sheets, popovers, open menus, a notification and a dialog. The last is kept for a dialog.
const max_overlays = 6;

/// A mistake in how a view builds its frame. The frame still draws what it can; a build with
/// safety checks says once which call went wrong, and Ui.problem keeps the first for tests.
pub const Problem = enum {
    /// An element made in an earlier frame. Build a fresh one each frame: reuse the function
    /// that makes it, and the state it shows.
    stale_element,
    /// An element given a second parent. It stays with its first; build one for each place.
    attached_twice,
    /// An element put inside itself.
    cycle,
    /// A frame begun while another was still being built: the first one's elements are gone.
    nested_frame,
    /// A sheet or popover beside an element that isn't on the screen.
    missing_anchor,
    /// A theme preview asked for after elements were built in the other theme.
    late_theme,
    /// Parts one under the other that need more height than their box has, so the last ones
    /// reach past it, such as into the hint bar.
    overflow,

    pub fn message(self: Problem) []const u8 {
        return switch (self) {
            .stale_element => "an element of an earlier frame was used; build a fresh one each frame",
            .attached_twice => "an element was given a second parent; build one for each place",
            .cycle => "an element was put inside itself",
            .nested_frame => "a frame was used after another one began",
            .missing_anchor => "a sheet or popover is beside an element that isn't on the screen",
            .late_theme => "useTheme came after elements were built; call it first",
            .overflow => "parts need more height than their box; let one grow and clip, or fit the rows with kit.ui.rowsThatFit",
        };
    }
};

/// The frames begun so far. Each element carries the number of its own.
var frames_begun: u32 = 0;
/// The problems already written to the log, so that a view that redraws doesn't repeat them.
var logged: std.EnumSet(Problem) = .{};

/// Where a layer goes: in the middle, as a dialog; along the top, as a notification; over the
/// bottom of an element, as a sheet; beside an element, as a popover; or under or over an
/// element, where there is more room, as the menu of a select.
const Place = enum {
    center,
    top,
    bottom_of,
    beside,
    menu,

    /// The order layers are painted in: those beside an element over the body, then a
    /// dialog, then a notification, which waits while a dialog is open.
    fn depth(self: Place) u2 {
        return switch (self) {
            .bottom_of, .beside, .menu => 0,
            .center => 1,
            .top => 2,
        };
    }
};

/// Something drawn over the screen. Sheets, popovers and menus go where an element of the
/// frame is; a menu scrolls to its child at scroll_to.
const Overlay = struct { index: u16, place: Place, anchor: u16 = none, scroll_to: u16 = none };

// Too large for the stack. The last element is a spare that takes the calls made after the
// buffer is full, so a screen with too many elements still draws, with a marker.
var storage: [max_elements + 1]Element = undefined;
var arena: [max_bytes]u8 align(16) = undefined;

pub const Ui = struct {
    canvas: *Canvas,
    theme: *const Theme,
    /// What the title bar shows. An app may change it before the frame ends.
    status: widgets.DeviceStatus,
    count: u16 = 0,
    used: usize = 0,
    /// More elements or text than the buffers hold: the frame shows a marker.
    overflowed: bool = false,
    root_index: u16 = none,
    title_text: ?[]const u8 = null,
    /// How a long title is cut: keeping its start or its end, and a suffix whole.
    title_fit: widgets.TitleFit = .{},
    hint_buffer: [max_hints]widgets.Hint = undefined,
    hint_count: usize = 0,
    page_indicator: ?widgets.PageIndicator = null,
    bar_spacing: widgets.BarSpacing = .{},
    /// The keys that the help shows after the hints; see help.zig.
    help_buffer: [helps.max_keys]widgets.Hint = undefined,
    help_count: usize = 0,
    /// The screen has a help of its own, so Fn+H is its key.
    own_help: bool = false,
    /// This frame is the help itself, which has no help.
    is_help: bool = false,
    /// The text field that has the keys. While it spells a word, its hints replace the app's.
    focus: ?*const TextField = null,
    overlays: [max_overlays]Overlay = undefined,
    overlay_count: usize = 0,
    /// The body of a kit.Screen, placed in the content box instead of the root.
    body_index: u16 = none,
    /// The body fills the whole room between the bars, without the standard padding.
    edge_to_edge: bool = false,
    /// Text given to text() is copied into the frame, as a Builder does.
    copies_text: bool = false,
    /// This frame's number; see Problem.
    frame: u32 = 0,
    /// The first mistake in building this frame, if any.
    problem: ?Problem = null,
    /// The limits this frame reached. The frame ends by saying which, and on which screen.
    limits_reached: std.EnumSet(limits.Limit) = .{},
    /// The hints the bar shows, as fittingHints chooses them.
    shown_hints: [max_hints]widgets.Hint = undefined,

    /// Starts a frame. It draws over what is on the canvas: the runtime clears it first.
    pub fn begin(canvas: *Canvas, context: app.Context) Ui {
        frames_begun +%= 1;
        return .{ .canvas = canvas, .theme = context.theme, .status = context.status, .frame = frames_begun };
    }

    /// Notes a mistake in building the frame, and says what it was once, in a build with
    /// safety checks.
    pub fn report(self: *Ui, problem: Problem) void {
        if (self.problem == null) self.problem = problem;
        if (!std.debug.runtime_safety or builtin.is_test or logged.contains(problem)) return;
        logged.insert(problem);
        std.log.warn("kit: {s}", .{problem.message()});
    }

    /// Notes that the frame reached a limit; Ui.end says which in the log.
    pub fn reached(self: *Ui, limit: limits.Limit) void {
        self.limits_reached.insert(limit);
    }

    fn capacityOf(self: *const Ui, limit: limits.Limit) usize {
        return switch (limit) {
            .elements => max_elements,
            .frame_text => max_bytes,
            .hints => max_hints,
            .hint_room => @intCast(self.hintRoom()),
            .help_keys => helps.max_keys,
            .layers => max_overlays,
            .fields => painting.max_fields,
            .held_keys => @import("../held_keys.zig").HeldKeys.capacity,
            // The C interface and the bindings report these themselves, with their own sizes.
            .labels, .list_rows, .table, .formatted_text, .paint_data => 0,
        };
    }

    /// The builder of this frame. Its text is copied into the frame from now on.
    pub fn builder(self: *Ui) builders.Builder {
        self.copies_text = true;
        return .{ .frame = self };
    }

    /// The element at an index of this frame, for the parts of the kit that walk the tree.
    pub fn element(self: *Ui, index: u16) *Element {
        _ = self;
        return &storage[index];
    }

    /// An element that holds this content. The constructors below are the usual way.
    pub fn new(self: *Ui, content: elements.Content) *Element {
        if (self.frame != frames_begun) self.report(.nested_frame);
        const index: u16 = if (self.count < max_elements) self.count else max_elements;
        if (index == max_elements) {
            self.overflowed = true;
            self.reached(.elements);
        } else self.count += 1;
        storage[index] = .{ .ui = self, .index = index, .content = content, .frame = self.frame };
        return &storage[index];
    }

    /// Whether an element was made in this frame and is still in its buffer.
    fn isCurrent(self: *const Ui, item: *const Element) bool {
        return item.frame == self.frame and (item.index < self.count or item.index == max_elements);
    }

    fn isAncestor(self: *Ui, candidate: *const Element, of: *const Element) bool {
        var at = of.index;
        while (at != none) : (at = self.element(at).parent) if (at == candidate.index) return true;
        return false;
    }

    fn link(self: *Ui, parent: *Element, child: *Element) void {
        if (!self.isCurrent(parent) or !self.isCurrent(child)) return self.report(.stale_element);
        if (parent.index == max_elements or child.index == max_elements) return;
        if (child.parent != none or child.index == self.root_index or child.index == self.body_index) return self.report(.attached_twice);
        if (self.isAncestor(child, parent)) return self.report(.cycle);
        child.parent = parent.index;
        if (parent.last == none) parent.first = child.index else self.element(parent.last).next = child.index;
        parent.last = child.index;
    }

    /// Adds children in order: an element, an optional one, null, or a tuple, array or slice
    /// of these. Every place that takes children takes these forms.
    pub fn attach(self: *Ui, parent: *Element, items: anytype) void {
        const T = @TypeOf(items);
        if (T == *Element) return self.link(parent, items);
        switch (@typeInfo(T)) {
            .null => return,
            .optional => if (items) |found| self.attach(parent, found),
            .array => for (items) |each| self.attach(parent, each),
            .pointer => |pointer| if (pointer.size == .slice or @typeInfo(pointer.child) == .array) {
                for (items) |each| self.attach(parent, each);
            } else @compileError(accepted ++ @typeName(T)),
            .@"struct" => |info| if (info.is_tuple) {
                inline for (items) |each| self.attach(parent, each);
            } else @compileError(accepted ++ @typeName(T)),
            else => @compileError(accepted ++ @typeName(T)),
        }
    }

    const accepted = "a child is an element, an optional element, null, or a tuple, array or slice of them, not ";

    /// The column that fills the screen between the bars, with the standard padding and gap.
    /// Add puts elements into it; change it for a screen of another kind, such as a game.
    pub fn root(self: *Ui) *Element {
        if (self.root_index == none) {
            const created = self.new(.none);
            created.style.padding = screen_padding;
            created.style.gap = screen_gap;
            if (created.index != max_elements) self.root_index = created.index;
            return created;
        }
        return self.element(self.root_index);
    }

    /// Puts elements on the screen, from the top down: one, or a tuple of them.
    pub fn add(self: *Ui, items: anytype) void {
        const parent = self.root();
        if (@typeInfo(@TypeOf(items)) == .@"struct" and @typeInfo(@TypeOf(items)).@"struct".is_tuple) {
            inline for (items) |item| self.attach(parent, item);
        } else self.attach(parent, items);
    }

    /// Children one under the other.
    pub fn column(self: *Ui) *Element {
        return self.new(.none);
    }

    /// Children side by side.
    pub fn row(self: *Ui) *Element {
        const created = self.new(.none);
        created.style.direction = .row;
        return created;
    }

    /// An empty box, for a shape or a colour.
    pub fn box(self: *Ui) *Element {
        return self.new(.none);
    }

    /// An empty box that grows: it pushes what follows it to the end.
    pub fn spacer(self: *Ui) *Element {
        return self.new(.none).grow();
    }

    /// A line of text, one line box high (see Font.lineHeight), or several with wrap. In a
    /// frame built with a Builder the text is copied, unless it is the frame's already.
    pub fn text(self: *Ui, value: []const u8) *Element {
        return self.new(.{ .text = if (self.copies_text) self.keepBytes(value) else value });
    }

    /// Whether bytes are in the frame's buffer already, so they need no second copy.
    fn inArena(bytes: []const u8) bool {
        const start = @intFromPtr(bytes.ptr);
        return start >= @intFromPtr(&arena) and start + bytes.len <= @intFromPtr(&arena) + arena.len;
    }

    /// Text printed into the frame's buffer, such as "60%".
    pub fn print(self: *Ui, comptime format: []const u8, arguments: anytype) []const u8 {
        const written = std.fmt.bufPrint(arena[self.used..], format, arguments) catch {
            self.overflowed = true;
            self.reached(.frame_text);
            return "";
        };
        self.used += written.len;
        return written;
    }

    /// Text printed into the frame's buffer, as an element.
    pub fn textf(self: *Ui, comptime format: []const u8, arguments: anytype) *Element {
        return self.text(self.print(format, arguments));
    }

    pub fn icon(self: *Ui, value: icons.Icon) *Element {
        return self.new(.{ .icon = value });
    }

    /// An icon read at run time, such as that of an installed app.
    pub fn bitmap(self: *Ui, value: *const icons.Bitmap) *Element {
        return self.new(.{ .bitmap = value });
    }

    /// A copy of bytes that lives until the frame ends, such as text from another language.
    /// Bytes that are the frame's already are not copied again.
    pub fn keepBytes(self: *Ui, bytes: []const u8) []const u8 {
        if (bytes.len == 0 or inArena(bytes)) return bytes;
        if (self.used + bytes.len > arena.len) {
            self.overflowed = true;
            self.reached(.frame_text);
            return "";
        }
        const kept = arena[self.used..][0..bytes.len];
        @memcpy(kept, bytes);
        self.used += bytes.len;
        return kept;
    }

    /// A copy of a value that lives until the frame ends, such as a bitmap from another language.
    pub fn keep(self: *Ui, value: anytype) ?*const @TypeOf(value) {
        const T = @TypeOf(value);
        const start = std.mem.alignForward(usize, self.used, @alignOf(T));
        if (start + @sizeOf(T) > arena.len) {
            self.overflowed = true;
            self.reached(.frame_text);
            return null;
        }
        const kept: *T = @ptrCast(@alignCast(&arena[start]));
        kept.* = value;
        self.used = start + @sizeOf(T);
        return kept;
    }

    /// An element that the app draws itself, such as a chart or a game, in the rect that
    /// layout gives it. The data is copied, so pass a pointer for large state. Give it a size,
    /// or let it grow: on its own it has none.
    pub fn paint(
        self: *Ui,
        data: anytype,
        comptime function: fn (data: @TypeOf(data), canvas: *Canvas, rect: Rect, theme: *const Theme) void,
    ) *Element {
        const Data = @TypeOf(data);
        const Call = struct {
            fn call(erased: *const anyopaque, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
                const typed: *const Data = @ptrCast(@alignCast(erased));
                function(typed.*, canvas, rect, theme);
            }
        };
        const kept = self.keep(data) orelse return self.new(.none);
        // A cast, because data that is itself a pointer, as for large state, makes a double pointer.
        return self.new(.{ .paint = .{ .function = Call.call, .data = @ptrCast(kept) } });
    }

    /// Draws the frame in a theme of the app's own, such as one just chosen in Settings, before
    /// the system applies it: the background again, and all that follows.
    pub fn useTheme(self: *Ui, theme: *const Theme) void {
        self.theme = theme;
        self.canvas.clear(theme.background);
    }

    /// The title bar, with the device status on its right. A long title is cut and ends in ~.
    pub fn title(self: *Ui, value: []const u8) void {
        self.title_text = value;
    }

    /// A title that keeps its end when it is cut, as a path does, or a suffix that stays whole,
    /// such as the input language: ui.titleWith(path, .{ .keep = .end, .suffix = " EN" }).
    pub fn titleWith(self: *Ui, value: []const u8, how: widgets.TitleFit) void {
        self.title_text = value;
        self.title_fit = how;
    }

    /// A key and what it does, for the hint bar. When they don't all fit, the last stays,
    /// usually Esc, and the others are left out from its left; the log says so.
    pub fn hint(self: *Ui, key: []const u8, action: []const u8) void {
        if (self.hint_count == max_hints) return self.reached(.hints);
        self.hint_buffer[self.hint_count] = .{ .key = key, .action = action };
        self.hint_count += 1;
    }

    pub fn hints(self: *Ui, all: []const widgets.Hint) void {
        for (all) |each| self.hint(each.key, each.action);
    }

    /// Smaller gaps between the hints, for a screen whose hints need the whole bar.
    pub fn tightHints(self: *Ui) void {
        self.bar_spacing = .tight;
    }

    /// Keys that work here beside those of the hint bar, for the help that Fn+H opens, such as
    /// "ctrl+s" and "save". The hints are in it already. A dialog leaves these keys out, as they
    /// wait until it closes.
    pub fn help(self: *Ui, others: []const widgets.Hint) void {
        for (others) |each| {
            if (self.help_count == helps.max_keys) return self.reached(.help_keys);
            self.help_buffer[self.help_count] = each;
            self.help_count += 1;
        }
    }

    /// This screen handles Fn+H itself, the key .help, such as to show a guide of its own.
    pub fn ownHelp(self: *Ui) void {
        self.own_help = true;
    }

    /// The page dots at the right end of the hint bar.
    pub fn pages(self: *Ui, count: usize, current: usize) void {
        self.page_indicator = .{ .count = count, .current = current };
    }

    fn overlay(self: *Ui, top: *Element, place: Place, anchor: ?*const Element) void {
        self.overlayScrolled(top, place, anchor, none);
    }

    fn overlayScrolled(self: *Ui, top: *Element, place: Place, anchor: ?*const Element, scroll_to: u16) void {
        if (!self.isCurrent(top) or (anchor != null and !self.isCurrent(anchor.?))) return self.report(.stale_element);
        if (top.index == max_elements) return;
        // The last place is kept for a dialog, so that a question is never hidden by others.
        const room: usize = if (place == .center) max_overlays else max_overlays - 1;
        if (self.overlay_count >= room) return self.reached(.layers);
        self.overlays[self.overlay_count] = .{ .index = top.index, .place = place, .anchor = if (anchor) |found| found.index else none, .scroll_to = scroll_to };
        self.overlay_count += 1;
    }

    /// A question over the screen, with a button for each answer. The focused button is the
    /// one that the state has selected; Z/C move it, as on any tabs.
    pub fn dialog(self: *Ui, message: []const u8, answers: []const []const u8, focus: *const keys.TabsState) void {
        self.overlay(components.dialogBox(self, message, answers, focus), .center, null);
    }

    /// A message over the top of the screen, such as one that just arrived. A long one wraps, so that it can be read whole. How long it
    /// stays is up to the app: see kit.readingMs.
    pub fn notification(self: *Ui, message: []const u8) void {
        const room = [2]i32{ canvases.width - screen_padding.left - screen_padding.right, widgets.content.h - screen_padding.top - screen_padding.bottom };
        self.overlay(components.banner(self, message, room), .top, null);
    }

    /// Details over the bottom of an element, such as a list. A strip of the element stays in
    /// view above it.
    pub fn sheet(self: *Ui, over: *const Element, content: *Element) void {
        self.overlay(sheets.sheetBox(self, content), .bottom_of, over);
    }

    /// A short explanation beside an element, such as the setting that has the focus.
    pub fn popover(self: *Ui, beside: *const Element, content: *Element) void {
        self.overlay(popovers.popoverBox(self, content), .beside, beside);
    }

    /// An open menu under an element, or over it when there is more room there, scrolled so
    /// that its child number `shown` is in view. Later parts of the screen can't cover it.
    pub fn menuLayer(self: *Ui, under: *const Element, content: *Element, shown: usize) void {
        var at = content.first;
        for (0..shown) |_| if (at != none) {
            at = self.element(at).next;
        };
        self.overlayScrolled(content, .menu, under, at);
    }

    /// Hints from bindings, for the hint bar.
    pub fn addHints(self: *Ui, shown: bindings.Hints) void {
        for (shown.slice()) |each| {
            var buffer: [24]u8 = undefined;
            const named = bindings.badge(each.keys, &buffer);
            // A badge of two keys is written into the buffer, which ends with this call.
            const written = @intFromPtr(named.ptr) == @intFromPtr(&buffer);
            self.hint(if (written) self.keepBytes(named) else named, each.action);
        }
    }

    /// A kit.Confirmation over the screen, and its hints after the screen's. A view that
    /// returns a Screen gives b.dialog(question) as its modal instead.
    pub fn confirmation(self: *Ui, question: *const Confirmation) void {
        const answers = question.answers();
        const labels = [2][]const u8{ question.label(answers[0]), question.label(answers[1]) };
        const focus: keys.TabsState = .{ .selected = question.selectedIndex() };
        self.addHints(question.hints());
        self.overlay(components.dialogBox(self, question.message, &labels, &focus), .center, null);
    }

    /// Takes what a view returned: the title, the hints, the body and the layers. A dialog's
    /// hints replace the screen's while it is open, and it covers a focused field.
    pub fn submit(self: *Ui, screen: builders.Screen) void {
        self.title_text = screen.title;
        self.title_fit = screen.title_fit;
        if (screen.status) |status| self.status = status;
        self.page_indicator = screen.pages;
        self.addHints(if (screen.modal) |modal| modal.hints else screen.hints);
        self.focus = if (screen.modal == null) screen.focus else null;
        self.edge_to_edge = screen.layout == .edge_to_edge;
        if (screen.body) |body| {
            if (!self.isCurrent(body)) {
                self.report(.stale_element);
            } else if (body.parent != none) {
                self.report(.attached_twice);
            } else if (body.index != max_elements) self.body_index = body.index;
        }
        if (screen.notification) |message| self.notification(message);
        if (screen.sheet) |sheet_layer| self.sheet(sheet_layer.over, sheet_layer.content);
        if (screen.popover) |popover_layer| self.popover(popover_layer.beside, popover_layer.content);
        if (screen.modal) |modal| self.overlay(modal.content, .center, null);
    }

    /// Whether an element is in what the frame shows: under the root, the body or a layer.
    fn isShown(self: *Ui, item: *const Element) bool {
        var at = item.index;
        while (self.element(at).parent != none) at = self.element(at).parent;
        if (at == self.root_index or at == self.body_index) return true;
        for (self.overlays[0..self.overlay_count]) |shown| if (shown.index == at) return true;
        return false;
    }

    /// A row of a list as a test sees it: what it says, whether it is selected and where it
    /// is. Tests that check these, and not how the elements nest, keep working when a
    /// component's insides change.
    pub const RowView = struct { label: []const u8, value: ?[]const u8 = null, selected: bool, rect: Rect };

    /// The rows of the lists on the screen, from the first built, after Ui.end.
    pub fn listedRows(self: *Ui, buffer: []RowView) []RowView {
        var count: usize = 0;
        for (storage[0..self.count]) |*each| {
            if ((each.part != .row and each.part != .selected_row) or !self.isShown(each) or count == buffer.len) continue;
            var view: RowView = .{ .label = "", .selected = each.part == .selected_row, .rect = each.rect };
            var parts = each.iterator();
            while (parts.next()) |part| switch (part.part) {
                .row_label => view.label = part.content.text,
                .row_value => view.value = part.content.text,
                else => {},
            };
            buffer[count] = view;
            count += 1;
        }
        return buffer[0..count];
    }

    /// The first row on the screen whose label starts with this text.
    pub fn findRow(self: *Ui, label: []const u8) ?RowView {
        var buffer: [max_elements / 4]RowView = undefined;
        for (self.listedRows(&buffer)) |each| if (std.mem.startsWith(u8, each.label, label)) return each;
        return null;
    }

    /// The area between the bars that are shown.
    fn contentRect(self: *const Ui) Rect {
        const top: i32 = if (self.title_text != null) widgets.content.y else 0;
        const has_hints = self.hint_count > 0 or self.page_indicator != null or self.focus != null;
        const bottom: i32 = if (has_hints) widgets.content.y + widgets.content.h else canvases.height;
        return .{ .x = 0, .y = top, .w = canvases.width, .h = bottom - top };
    }

    /// The width of the hint bar left for hints: all of it but the page dots or their number.
    fn hintRoom(self: *const Ui) i32 {
        const pages_width = if (self.page_indicator) |indicator| indicator.width(canvases.width) else 0;
        return canvases.width - pages_width;
    }

    /// The hints of the screen, or those of a word being spelled.
    fn allHints(self: *const Ui) []const widgets.Hint {
        if (self.focus) |field| if (field.hints()) |shown| return shown;
        return self.hint_buffer[0..self.hint_count];
    }

    /// The hints the bar shows. When they don't all fit beside the page dots, the last stays, as
    /// it is usually Esc, and as many as fit from the start come before it.
    pub fn fittingHints(self: *Ui) []const widgets.Hint {
        const all = self.allHints();
        const room = self.hintRoom();
        var width: i32 = 4;
        for (all) |each| width += widgets.hintWidthWith(each, self.bar_spacing);
        if (width <= room) return all;
        self.reached(.hint_room);
        const last = all[all.len - 1];
        var used: i32 = 4 + widgets.hintWidthWith(last, self.bar_spacing);
        var count: usize = 0;
        for (all[0 .. all.len - 1]) |each| {
            used += widgets.hintWidthWith(each, self.bar_spacing);
            if (used > room or count + 1 == max_hints) break;
            self.shown_hints[count] = each;
            count += 1;
        }
        self.shown_hints[count] = last;
        return self.shown_hints[0 .. count + 1];
    }

    /// Lays out and paints a tree. Its text fields come last, each cut where its parents cut
    /// it, with their candidates over the rest; under a dialog they show no cursor or
    /// candidates, as the dialog has the keys.
    fn layOutAndPaint(self: *Ui, top: *Element, rect: Rect, under_dialog: bool) void {
        layout.inherit(top, .mono, .text, false);
        layout.place(top, rect);
        var deferred: painting.Deferred = .{};
        painting.paint(self.canvas, self.theme, top, &deferred);
        for (deferred.items[0..deferred.count]) |waiting| {
            const field = waiting.element.content.input;
            var look = field.look;
            look.active = look.active and !under_dialog;
            look.clip = waiting.clip;
            field.field.drawWith(self.canvas, self.theme, waiting.element.rect, field.prompt, look);
        }
    }

    /// Where a menu goes under or over an element: where it fits, or else on the side with
    /// more room, as high as that room.
    fn menuRect(anchor: Rect, size: [2]i32, area: Rect) Rect {
        const below = area.y + area.h - (anchor.y + anchor.h);
        const above = anchor.y - area.y;
        const opens_below = size[1] <= below or below >= above;
        const h = @max(0, @min(size[1], if (opens_below) below else above));
        return .{ .x = anchor.x, .y = if (opens_below) anchor.y + anchor.h else anchor.y - h, .w = anchor.w, .h = h };
    }

    /// Paints a menu in its room, scrolled so that the child it shows is in view.
    fn paintMenu(self: *Ui, top: *Element, shown: Overlay, room: Rect, height: i32) void {
        var offset: i32 = 0;
        if (height > room.h and shown.scroll_to != none) {
            layout.place(top, .{ .x = room.x, .y = room.y, .w = room.w, .h = height });
            const target = self.element(shown.scroll_to).rect;
            offset = std.math.clamp(target.y + target.h - (room.y + room.h), 0, height - room.h);
        }
        const saved = self.canvas.setClip(room.intersect(self.canvas.clip));
        defer _ = self.canvas.setClip(saved);
        self.layOutAndPaint(top, .{ .x = room.x, .y = room.y - offset, .w = room.w, .h = height }, false);
    }

    /// Lays out and paints the frame: the elements, then the bars, then dialogs and
    /// notifications over everything.
    pub fn end(self: *Ui) void {
        const content = self.contentRect();
        var has_dialog = false;
        for (self.overlays[0..self.overlay_count]) |shown| has_dialog = has_dialog or shown.place == .center;
        if (self.root_index != none) self.layOutAndPaint(self.element(self.root_index), content, has_dialog);
        // The standard padding once, around the body, as the root has it.
        if (self.body_index != none) self.layOutAndPaint(self.element(self.body_index), if (self.edge_to_edge) content else .{
            .x = content.x + screen_padding.left,
            .y = content.y + screen_padding.top,
            .w = content.w - screen_padding.left - screen_padding.right,
            .h = content.h - screen_padding.top - screen_padding.bottom,
        }, has_dialog);
        for (self.overlays[0..self.overlay_count]) |shown| {
            if (shown.anchor != none and !self.isShown(self.element(shown.anchor))) self.report(.missing_anchor);
        }
        if (self.title_text) |shown| widgets.drawTitleBarWith(self.canvas, self.theme, shown, self.title_fit, self.status);
        if (!self.is_help) helps.note(.{ .theme = self.theme, .status = self.status }, self.allHints(), if (has_dialog) &.{} else self.help_buffer[0..self.help_count], self.own_help);
        const shown_hints = self.fittingHints();
        if (shown_hints.len > 0 or self.page_indicator != null) widgets.drawHintBarWith(self.canvas, self.theme, shown_hints, self.page_indicator, self.bar_spacing);
        const inner_width = content.w - screen_padding.left - screen_padding.right;
        const inner: Rect = .{ .x = screen_padding.left, .y = content.y + screen_padding.top, .w = inner_width, .h = content.h - screen_padding.top - screen_padding.bottom };
        for (0..3) |depth| for (self.overlays[0..self.overlay_count]) |shown| {
            if (shown.place.depth() != depth) continue;
            // A notification waits while a dialog is open.
            if (shown.place == .top and has_dialog) continue;
            const top = self.element(shown.index);
            layout.inherit(top, .mono, .text, false);
            const anchor = if (shown.anchor == none) inner else self.element(shown.anchor).rect;
            const size = layout.measure(top, switch (shown.place) {
                .bottom_of, .menu => anchor.w,
                .beside => popovers.room(anchor, inner),
                .center, .top => inner_width,
            });
            const rect: Rect = switch (shown.place) {
                .center => .{ .x = @divTrunc(canvases.width - size[0], 2), .y = content.y + @divTrunc(content.h - size[1], 2), .w = size[0], .h = size[1] },
                .top => .{ .x = inner.x, .y = inner.y, .w = inner_width, .h = size[1] },
                .bottom_of => sheets.place(anchor, size[1]),
                .beside => popovers.place(anchor, size, inner),
                .menu => menuRect(anchor, size, inner),
            };
            // A dialog stands alone between the bars: rows cut off around it would only
            // clutter it, and it names what it asks about.
            if (shown.place == .center) self.canvas.fill(.{ .x = 0, .y = widgets.content.y, .w = canvases.width, .h = content.y + content.h - widgets.content.y }, self.theme.background);
            if (shown.place == .menu) self.paintMenu(top, shown, rect, size[1]) else self.layOutAndPaint(top, rect, false);
        };
        if (self.overflowed) self.canvas.fill(.{ .x = canvases.width - 6, .y = 0, .w = 6, .h = 6 }, self.theme.highlight);
        var reached_limits = self.limits_reached.iterator();
        while (reached_limits.next()) |limit| limits.reach(limit, self.capacityOf(limit), self.title_text orelse "");
    }

    pub const accordion = accordions.accordion;
    pub const alert = alerts.alert;
    pub const badge = components.badge;
    pub const button = components.button;
    pub const chart = charts.chart;
    pub const checkbox = components.checkbox;
    pub const descriptionList = components.descriptionList;
    pub const emptyState = components.emptyState;
    pub const input = components.input;
    pub const keyBadge = components.keyBadge;
    pub const list = components.list;
    pub const listRow = components.listRow;
    pub const listWindow = components.listWindow;
    pub const menu = menus.menu;
    pub const pair = components.pair;
    pub const progress = components.progress;
    pub const prompt = prompts.prompt;
    pub const radio = components.radio;
    pub const rating = ratings.rating;
    pub const scrollBar = components.scrollBar;
    pub const select = selects.select;
    pub const selectable = components.selectable;
    pub const selectableTile = components.selectableTile;
    pub const selectedRole = components.selectedRole;
    pub const skeleton = skeletons.skeleton;
    pub const slider = components.slider;
    pub const spinner = components.spinner;
    pub const splitView = splits.splitView;
    pub const steps = sequences.steps;
    pub const table = tables.table;
    pub const tabs = components.tabs;
    pub const tile = components.tile;
    pub const toggleSwitch = components.toggleSwitch;
};

/// Whether a type's view takes a Builder and returns a Screen, rather than taking the Ui.
pub fn returnsScreen(comptime T: type) bool {
    return @typeInfo(@TypeOf(T.view)).@"fn".return_type.? == builders.Screen;
}

/// Builds a frame with a view: the screen it returns, or what it adds to the Ui.
pub fn build(ui: *Ui, subject: anytype) void {
    if (comptime returnsScreen(std.meta.Child(@TypeOf(subject)))) ui.submit(subject.view(ui.builder())) else subject.view(ui);
}

/// A whole frame of an app that has view: the theme's plain background, then what view
/// builds. The runtime draws with it, and so can a snapshot that shows an app outside it.
pub fn draw(subject: anytype, canvas: *Canvas, context: app.Context) void {
    canvas.clear(context.theme.background);
    var ui: Ui = .begin(canvas, context);
    build(&ui, subject);
    ui.end();
}

test {
    _ = @import("example.zig");
    _ = @import("builder.zig");
    _ = @import("bindings.zig");
    _ = @import("tests.zig");
    _ = .{ confirmations, controls, forms, navigation };
    _ = @import("control_tests.zig");
    _ = @import("prompt.zig");
    _ = .{ charts, helps, popovers, sheets, splits, tables };
}

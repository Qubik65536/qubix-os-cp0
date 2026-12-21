//! Elements: the boxes, text and icons a screen is built of, and the methods that style and
//! nest them. Each method returns the element, so calls chain:
//!
//!     ui.row().gap(.small).background(.tile).child(ui.text("Hello"))

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const icons = @import("../icon.zig");
const themes = @import("../theme.zig");
const TextField = @import("../text_field.zig").TextField;
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Color = canvases.Color;
const Rect = canvases.Rect;
const Theme = themes.Theme;

/// A colour role of the theme. Elements take roles, never colours, so every screen follows
/// the theme.
pub const Role = enum {
    main,
    text_on_main,
    highlight,
    background,
    tile,
    selected_tile,
    icon,
    name,
    text,
    wallpaper,
    disabled,

    /// The role of disabled parts: their text, icons and lines.
    pub const muted: Role = .disabled;

    pub fn of(self: Role, theme: *const Theme) Color {
        return switch (self) {
            inline else => |role| @field(theme, @tagName(role)),
        };
    }
};

/// The kit's three fonts.
pub const Font = enum {
    mono,
    small,
    clock,

    pub fn face(self: Font) fonts.Font {
        return switch (self) {
            .mono => fonts.mono,
            .small => fonts.small,
            .clock => fonts.clock,
        };
    }
};

/// The spacing scale: gaps and padding are one of these steps, so screens line up. A drawing
/// that needs another distance says so with .px, as in .gap(.px(5)).
pub const Space = enum(i32) {
    none = 0,
    /// Between a frame and what it holds.
    tiny = 2,
    /// Between small parts that belong together, such as a key and its action.
    small = 4,
    /// Inside a box, from its edge to its text; between the lines of a group.
    medium = 8,
    /// Between groups, and inside dialogs.
    large = 12,
    /// Between the parts of the standard screen, such as a field and the list under it, and
    /// between tiles and segments.
    screen = 3,
    _,

    pub fn px(amount: i32) Space {
        return @fromBackingInt(@intCast(amount));
    }

    pub fn pixels(self: Space) i32 {
        return @backingInt(self);
    }
};

pub const Direction = enum { row, column };

/// Where children sit across the direction of their parent: at its start, centre or end, or
/// stretched over the whole width of a column or height of a row.
pub const Align = enum { stretch, start, center, end };

/// Where text sits in the width of its element: a text element that is wider than its text,
/// such as one that grows, puts its text at the start, the middle or the end.
pub const TextAlign = enum { start, center, end };

/// How children share the free room along the direction of their parent.
pub const Justify = enum { start, center, end, between };

pub const Corner = enum { top_left, top_right, bottom_left, bottom_right };

/// The size of an element along one axis.
pub const Size = union(enum) {
    /// As large as its content.
    fit,
    fixed: i32,
    /// The whole room its parent has inside.
    fill,
    /// A part of the room its parent has inside, from 0 to 100.
    percent: u8,
};

/// Distances on the four sides, in pixels.
pub const Sides = struct {
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
    left: i32 = 0,

    pub fn all(amount: i32) Sides {
        return .{ .top = amount, .right = amount, .bottom = amount, .left = amount };
    }
};

/// A place out of the flow of the parent: a corner of the parent, and the distance inwards
/// from it. A negative distance reaches outside.
pub const Anchor = struct { corner: Corner, x: i32, y: i32 };

pub const Style = struct {
    direction: Direction = .column,
    gap: i32 = 0,
    padding: Sides = .{},
    width: Size = .fit,
    height: Size = .fit,
    /// Shares the free room along the parent's direction with other growing children.
    grow: u8 = 0,
    alignment: Align = .stretch,
    justify: Justify = .start,
    background: ?Role = null,
    border: ?Role = null,
    /// Each edge's line, 0 for none.
    border_width: Sides = .{},
    /// The width of the lines that border, borderTop and borderBottom draw, so the width and
    /// the colour can be given in either order.
    border_thickness: i32 = 1,
    /// The four short corner lines that tiles and fields have.
    corners: ?Role = null,
    /// Text and icons: null takes the parent's.
    color: ?Role = null,
    /// Null takes the parent's.
    font: ?Font = null,
    /// Text, icons, borders and corners in the muted role, here and in every child.
    disabled: bool = false,
    clip: bool = false,
    anchor: ?Anchor = null,
    /// Text: breaks lines at spaces to fit the width. One overflow at a time: wrap clears
    /// ellipsis and ellipsis clears wrap.
    wrap: bool = false,
    /// Text: a line that is too long ends in "...".
    ellipsis: bool = false,
    text_align: TextAlign = .start,
};

/// A drawing of the app's own inside an element, such as a chart or a game.
pub const Paint = struct {
    function: *const fn (data: *const anyopaque, canvas: *Canvas, rect: Rect, theme: *const Theme) void,
    data: *const anyopaque,
};

pub const Content = union(enum) {
    none,
    text: []const u8,
    icon: icons.Icon,
    bitmap: *const icons.Bitmap,
    paint: Paint,
    /// A text field and its prompt. It is drawn after everything else, because its
    /// candidates may cover what is below it.
    input: struct { field: *const TextField, prompt: []const u8, look: TextField.Look = .{} },
};

pub const none: u16 = std.math.maxInt(u16);

/// What a part of a component means, for the queries that tests make: a row of a list, its
/// label or its value. Most elements are none.
pub const Part = enum { none, row, selected_row, row_label, row_value };

/// What an element inherits from its parents, worked out before layout.
pub const Resolved = struct {
    font: Font = .mono,
    color: Role = .text,
    muted: bool = false,
};

pub const Element = struct {
    ui: *Ui,
    index: u16,
    content: Content = .none,
    style: Style = .{},
    parent: u16 = none,
    first: u16 = none,
    last: u16 = none,
    next: u16 = none,
    /// Where layout put it, in logical pixels.
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    resolved: Resolved = .{},
    /// Layout's note that a growing element keeps the size of its content.
    frozen: bool = false,
    /// The frame that made it. An element lasts one frame; see Ui.Problem.
    frame: u32 = 0,
    /// What it means in a component, for tests: see Ui.listedRows.
    part: Part = .none,

    /// Adds children: an element, an optional one, null, or a tuple, array or slice of
    /// these, in order. Absent ones are left out. An element that has a parent already stays
    /// where it is.
    pub fn child(self: *Element, items: anytype) *Element {
        self.ui.attach(self, items);
        return self;
    }

    /// The same as child, for a tuple such as .{ ui.text("a"), ui.text("b") }.
    pub fn children(self: *Element, items: anytype) *Element {
        self.ui.attach(self, items);
        return self;
    }

    pub fn gap(self: *Element, amount: Space) *Element {
        self.style.gap = amount.pixels();
        return self;
    }

    pub fn padding(self: *Element, amount: Space) *Element {
        self.style.padding = .all(amount.pixels());
        return self;
    }

    pub fn paddingX(self: *Element, amount: Space) *Element {
        self.style.padding.left = amount.pixels();
        self.style.padding.right = amount.pixels();
        return self;
    }

    pub fn paddingY(self: *Element, amount: Space) *Element {
        self.style.padding.top = amount.pixels();
        self.style.padding.bottom = amount.pixels();
        return self;
    }

    pub fn paddingTop(self: *Element, amount: Space) *Element {
        self.style.padding.top = amount.pixels();
        return self;
    }

    pub fn paddingRight(self: *Element, amount: Space) *Element {
        self.style.padding.right = amount.pixels();
        return self;
    }

    pub fn paddingBottom(self: *Element, amount: Space) *Element {
        self.style.padding.bottom = amount.pixels();
        return self;
    }

    pub fn paddingLeft(self: *Element, amount: Space) *Element {
        self.style.padding.left = amount.pixels();
        return self;
    }

    pub fn width(self: *Element, amount: i32) *Element {
        self.style.width = .{ .fixed = amount };
        return self;
    }

    pub fn height(self: *Element, amount: i32) *Element {
        self.style.height = .{ .fixed = amount };
        return self;
    }

    pub fn size(self: *Element, w: i32, h: i32) *Element {
        return self.width(w).height(h);
    }

    pub fn fillWidth(self: *Element) *Element {
        self.style.width = .fill;
        return self;
    }

    pub fn fillHeight(self: *Element) *Element {
        self.style.height = .fill;
        return self;
    }

    pub fn widthPercent(self: *Element, percent: u8) *Element {
        self.style.width = .{ .percent = @min(percent, 100) };
        return self;
    }

    /// Takes the free room along the parent's direction, shared with other growing children.
    pub fn grow(self: *Element) *Element {
        self.style.grow = 1;
        return self;
    }

    /// Where the children sit across this element's direction.
    pub fn alignment(self: *Element, value: Align) *Element {
        self.style.alignment = value;
        return self;
    }

    /// How the children share the free room along this element's direction.
    pub fn justify(self: *Element, value: Justify) *Element {
        self.style.justify = value;
        return self;
    }

    /// Puts the children in the middle, both ways.
    pub fn center(self: *Element) *Element {
        return self.alignment(.center).justify(.center);
    }

    pub fn background(self: *Element, role: Role) *Element {
        self.style.background = role;
        return self;
    }

    /// A line around the inside edge, one pixel wide unless borderWidth says otherwise.
    pub fn border(self: *Element, role: Role) *Element {
        self.style.border = role;
        self.style.border_width = .all(self.style.border_thickness);
        return self;
    }

    /// The width of the border's lines, before or after its colour.
    pub fn borderWidth(self: *Element, amount: i32) *Element {
        const widths = &self.style.border_width;
        const any = widths.top + widths.right + widths.bottom + widths.left > 0;
        inline for (.{ "top", "right", "bottom", "left" }) |edge| {
            if (!any or @field(widths, edge) > 0) @field(widths, edge) = amount;
        }
        self.style.border_thickness = amount;
        return self;
    }

    /// A line along the top edge. With borderBottom, both edges have one.
    pub fn borderTop(self: *Element, role: Role) *Element {
        self.style.border = role;
        self.style.border_width.top = self.style.border_thickness;
        return self;
    }

    pub fn borderBottom(self: *Element, role: Role) *Element {
        self.style.border = role;
        self.style.border_width.bottom = self.style.border_thickness;
        return self;
    }

    pub fn corners(self: *Element, role: Role) *Element {
        self.style.corners = role;
        return self;
    }

    /// The colour of text and icons, here and in children that don't set their own.
    pub fn color(self: *Element, role: Role) *Element {
        self.style.color = role;
        return self;
    }

    pub fn font(self: *Element, value: Font) *Element {
        self.style.font = value;
        return self;
    }

    pub fn disabled(self: *Element, is_disabled: bool) *Element {
        self.style.disabled = is_disabled;
        return self;
    }

    /// Cuts what the children draw at this element's edge.
    pub fn clip(self: *Element) *Element {
        self.style.clip = true;
        return self;
    }

    /// Takes the element out of the flow and puts it in a corner of its parent, this far in.
    pub fn at(self: *Element, corner: Corner, x: Space, y: Space) *Element {
        self.style.anchor = .{ .corner = corner, .x = x.pixels(), .y = y.pixels() };
        return self;
    }

    /// Text: breaks lines at spaces to fit the width, instead of ending in "...".
    pub fn wrap(self: *Element) *Element {
        self.style.wrap = true;
        self.style.ellipsis = false;
        return self;
    }

    /// Text: a line that is too long ends in "...", instead of wrapping.
    pub fn ellipsis(self: *Element) *Element {
        self.style.ellipsis = true;
        self.style.wrap = false;
        return self;
    }

    /// Where the text sits in the element's width. Alignment and center place children; this
    /// places the text of a text element.
    pub fn textAlign(self: *Element, value: TextAlign) *Element {
        self.style.text_align = value;
        return self;
    }

    /// The children, in order.
    pub fn iterator(self: *const Element) Children {
        return .{ .ui = self.ui, .at = self.first };
    }
};

pub const Children = struct {
    ui: *Ui,
    at: u16,

    pub fn next(self: *Children) ?*Element {
        if (self.at == none) return null;
        const found = self.ui.element(self.at);
        self.at = found.next;
        return found;
    }
};

test "every colour of a theme has a role" {
    const info = @typeInfo(Theme).@"struct";
    inline for (info.field_names, info.field_types) |name, field_type| {
        if (field_type == Color) _ = @field(Role, name);
    }
    try std.testing.expectEqual(std.meta.fieldNames(Role).len, info.field_names.len - 1);
}

test "the spacing scale has named steps, and other distances when asked" {
    try std.testing.expectEqual(8, Space.medium.pixels());
    try std.testing.expectEqual(5, Space.px(5).pixels());
}

//! Forms: fields declared once, each with a label and a control. The form keeps the focus,
//! gives each key to the focused control first, and moves the focus with F/X, or with the
//! arrows where a text field has the letters, and with Tab. When a value changes it says which
//! field, by the name it was declared with, so a new label or another order changes nothing.
//!
//!     const Controls = kit.Form(.{
//!         .volume = kit.field("Volume", kit.SliderState.init(.{ .step = 10, .value = 70 })),
//!         .brightness = kit.field("Brightness", kit.SliderState.init(.{ .step = 5, .value = 40 })),
//!     });
//!
//!     switch (self.controls.handleKey(event)) {
//!         .changed => |field| switch (field) {
//!             .volume => self.pending_volume = self.controls.value(.volume),
//!             .brightness => self.pending_brightness = self.controls.value(.brightness),
//!         },
//!         .used => {},
//!         .ignored => ... the screen's own keys, such as Esc,
//!     }
//!
//! Each instance has its own values and focus. A screen with a focus of its own, such as a list
//! of rows that each hold a control, gives the keys to the control it chose instead.

const std = @import("std");
const events = @import("../event.zig");
const mono = @import("../font.zig").mono;
const TextField = @import("../text_field.zig").TextField;
const bindings = @import("bindings.zig");
const builders = @import("builder.zig");
const components = @import("components.zig");
const controls = @import("controls.zig");

const KeyEvent = events.KeyEvent;
const Hints = bindings.Hints;
const Builder = builders.Builder;
const Element = builders.Element;

/// A field of a form: its label and the control that holds its value.
pub fn Field(comptime State: type) type {
    return struct { label: []const u8, state: State };
}

/// A field for kit.Form: a label, and the control with its first value, such as a SliderState
/// or a TextField.
pub fn field(label: []const u8, state: anytype) Field(@TypeOf(state)) {
    return .{ .label = label, .state = state };
}

/// The hints of a control, and none for a text field, which has the letters.
fn controlHints(state: anytype) Hints {
    if (@TypeOf(state.*) == TextField) return .{};
    return state.hints();
}

/// The number of a slider or a stepper, as wide as its widest value so that nothing moves.
fn number(b: Builder, state: anytype) Element {
    const widest = @max(mono.measure(b.format("{d}", .{state.min})), mono.measure(b.format("{d}", .{state.max})));
    return b.textf("{d}", .{state.value}).width(widest).textAlign(.end);
}

/// A slider with its number beside it, as a form shows one. The C interface draws it too.
pub fn sliderWithValue(b: Builder, state: *const controls.SliderState) Element {
    return b.row(.{ b.slider(state, .{}).grow(), number(b, state) }).alignment(.center).gap(.medium);
}

/// A row of a form: the label, as wide as label_width, the widest label's text, marked where
/// the focus is and in the highlight colour when the field is wrong, then the control.
pub fn fieldRow(b: Builder, label_text: []const u8, label_width: i32, control: Element, focused: bool, invalid: bool) Element {
    const label = b.row(b.text(label_text)).height(components.compact_height).alignment(.center)
        .paddingX(.medium).width(label_width + 2 * 8);
    if (invalid and !focused) _ = label.color(.highlight);
    return b.row(.{ b.selectable(label, focused), control.grow() }).height(components.row_height).alignment(.center).gap(.medium);
}

/// The control of a field as the form shows it.
fn controlElement(b: Builder, state: anytype, focused: bool, invalid: bool) Element {
    const State = @TypeOf(state.*);
    if (State == TextField) return b.inputWith(state, "", .{ .active = focused, .invalid = invalid });
    if (State == controls.SliderState) return sliderWithValue(b, state);
    if (State == controls.StepperState) return b.stepper(state);
    if (State == controls.SwitchState) return b.toggleSwitch(state, .{});
    if (State == controls.CheckboxState) return b.checkbox("", .{ .check = if (state.value) .on else .off, .disabled = state.disabled });
    if (State == controls.ChoiceState) return b.choice(state);
    @compileError("a form can't show a " ++ @typeName(State));
}

/// A form of the fields in a declaration, a struct of kit.field values. The declaration gives
/// each field's name, label and first value.
pub fn Form(comptime declaration: anytype) type {
    const Declared = @TypeOf(declaration);
    const names = @typeInfo(Declared).@"struct".field_names;
    if (names.len == 0) @compileError("a form needs a field");
    const Controls = controls_type: {
        var types: [names.len]type = undefined;
        var attributes: [names.len]std.builtin.Type.Struct.FieldAttributes = undefined;
        for (names, &types, &attributes) |name, *Type, *attribute| {
            const declared = &@field(declaration, name).state;
            Type.* = @TypeOf(declared.*);
            attribute.* = .{ .default_value_ptr = declared };
        }
        break :controls_type @Struct(.auto, null, names, &types, &attributes);
    };

    return struct {
        const Self = @This();

        /// The names of the fields, in the order they were declared.
        pub const Name = std.meta.FieldEnum(Declared);
        /// What a key did: nothing for the form, a key it took with no change, such as moving the
        /// focus or C at a limit, or a change of this field's value.
        pub const Event = union(enum) { ignored, used, changed: Name };
        pub const Keys = bindings.Bindings(enum { previous, next, tab });

        /// F/X or the arrows move to the field above or below and stop at the ends. Tab goes to
        /// the next one, and from the last to the first.
        pub const default_keys: Keys = Keys.init(.{
            .previous = .repeatable(.up, ""),
            .next = .repeatable(.down, ""),
            .tab = .press(.tab, ""),
        }).group(.previous, .next, "field");

        pub const labels: std.EnumArray(Name, []const u8) = labels: {
            var all: std.EnumArray(Name, []const u8) = undefined;
            for (names) |name| all.set(@field(Name, name), @field(declaration, name).label);
            break :labels all;
        };

        /// The value of each field, by name.
        controls: Controls = .{},
        focus: Name = @fromBackingInt(@intCast(0)),
        keys: Keys = default_keys,
        /// The fields that the screen found wrong. A change to one clears its mark.
        invalid: std.EnumSet(Name) = .{},

        fn Value(comptime name: Name) type {
            const State = @FieldType(Controls, @tagName(name));
            return if (State == TextField) []const u8 else @FieldType(State, "value");
        }

        /// The control of a field, to change it or its keys.
        pub fn control(self: *Self, comptime name: Name) *@FieldType(Controls, @tagName(name)) {
            return &@field(self.controls, @tagName(name));
        }

        pub fn controlConst(self: *const Self, comptime name: Name) *const @FieldType(Controls, @tagName(name)) {
            return &@field(self.controls, @tagName(name));
        }

        /// The value of a field: a number, a bool, the chosen option, or a text field's text.
        pub fn value(self: *const Self, comptime name: Name) Value(name) {
            const state = self.controlConst(name);
            return if (@TypeOf(state.*) == TextField) state.text() else state.value;
        }

        /// The text field that has the keys, for the screen's focus: its candidates and the
        /// hints of a word being spelled show with it.
        pub fn textFocus(self: *const Self) ?*const TextField {
            switch (self.focus) {
                inline else => |name| {
                    const state = self.controlConst(name);
                    return if (@TypeOf(state.*) == TextField) state else null;
                },
            }
        }

        /// Moves the focus. A text field that loses it drops a word half spelled and lets go of
        /// a held key, so neither reaches the next field.
        pub fn setFocus(self: *Self, name: Name) void {
            if (name == self.focus) return;
            switch (self.focus) {
                inline else => |left| {
                    const state = self.control(left);
                    if (@TypeOf(state.*) == TextField) state.leave();
                },
            }
            self.focus = name;
        }

        /// Marks a field wrong and gives it the focus, as when a check before saving fails.
        pub fn reject(self: *Self, name: Name) void {
            self.invalid.insert(name);
            self.setFocus(name);
        }

        /// The form's keys: where a text field has the letters, the arrows alone.
        fn activeKeys(self: *const Self) Keys {
            return if (self.textFocus() != null) self.keys.arrowsOnly() else self.keys;
        }

        /// Gives the key to the focused control, then moves the focus. Every event goes to the
        /// control, releases too, as a text field's input method needs.
        pub fn handleKey(self: *Self, event: KeyEvent) Event {
            switch (self.focus) {
                inline else => |name| switch (self.control(name).handleKey(event)) {
                    .changed => {
                        self.invalid.remove(name);
                        return .{ .changed = name };
                    },
                    .used => return .used,
                    .ignored => {},
                },
            }
            if (names.len < 2) return .ignored;
            const last = names.len - 1;
            const at: usize = @backingInt(self.focus);
            const to: usize = switch (self.activeKeys().match(event) orelse return .ignored) {
                .previous => at -| 1,
                .next => @min(at + 1, last),
                .tab => if (at == last) 0 else at + 1,
            };
            self.setFocus(@fromBackingInt(@intCast(to)));
            return .used;
        }

        /// The hints of the form's keys, then those of the focused control.
        pub fn hints(self: *const Self) Hints {
            const own: Hints = if (names.len > 1) self.activeKeys().hints() else .{};
            return switch (self.focus) {
                inline else => |name| own.concat(controlHints(self.controlConst(name))),
            };
        }

        /// A row for each field: its label, marked where the focus is, and its control. The
        /// labels share the width of the longest, so the controls line up.
        pub fn view(self: *const Self, b: Builder) Element {
            var label_width: i32 = 0;
            for (labels.values) |label| label_width = @max(label_width, mono.measure(label));
            const rows = b.column(.{}).gap(.screen);
            inline for (names) |name| {
                const id = @field(Name, name);
                const focused = self.focus == id;
                const invalid = self.invalid.contains(id);
                _ = rows.child(fieldRow(b, labels.get(id), label_width, controlElement(b, self.controlConst(id), focused, invalid), focused, invalid));
            }
            return rows;
        }
    };
}

fn press(key: events.Key) KeyEvent {
    return .{ .key = key, .down = true };
}

fn tap(form: anytype, character: u8) @TypeOf(form.*).Event {
    const event = form.handleKey(press(.{ .character = character }));
    _ = form.handleKey(.{ .key = .{ .character = character }, .down = false });
    return event;
}

const Levels = Form(.{
    .volume = field("Volume", controls.SliderState.init(.{ .min = 0, .max = 100, .step = 10, .value = 70 })),
    .brightness = field("Brightness", controls.SliderState.init(.{ .min = 0, .max = 100, .step = 5, .value = 40 })),
});

test "keys go to the focused slider, F/X move the focus, and a change names its field" {
    var form: Levels = .{};
    try std.testing.expectEqual(Levels.Event.used, tap(&form, 'x'));
    try std.testing.expectEqual(.brightness, form.focus);
    // C before the next frame changes Brightness at once.
    try std.testing.expectEqual(Levels.Event{ .changed = .brightness }, tap(&form, 'c'));
    try std.testing.expectEqual(45, form.value(.brightness));
    try std.testing.expectEqual(70, form.value(.volume));
    try std.testing.expectEqual(Levels.Event.used, tap(&form, 'f'));
    try std.testing.expectEqual(Levels.Event{ .changed = .volume }, tap(&form, 'z'));
    try std.testing.expectEqual(60, form.value(.volume));
    var shortcut = press(.{ .character = 'c' });
    shortcut.ctrl = true;
    try std.testing.expectEqual(Levels.Event.ignored, form.handleKey(shortcut));
    try std.testing.expectEqual(Levels.Event.ignored, form.handleKey(press(.{ .named = .esc })));
    try std.testing.expectEqual(60, form.value(.volume));
}

test "at a limit or an end the key is taken with no change, and Tab goes round" {
    var form: Levels = .{};
    form.control(.brightness).value = 95;
    form.setFocus(.brightness);
    var changes: usize = 0;
    for (0..2) |_| if (tap(&form, 'c') == .changed) {
        changes += 1;
    };
    try std.testing.expectEqual(1, changes);
    try std.testing.expectEqual(100, form.value(.brightness));
    try std.testing.expectEqual(Levels.Event.used, tap(&form, 'x'));
    try std.testing.expectEqual(.brightness, form.focus);
    _ = form.handleKey(press(.{ .named = .tab }));
    try std.testing.expectEqual(.volume, form.focus);
}

test "two forms keep their own values and focus" {
    var first: Levels = .{};
    var second: Levels = .{};
    _ = tap(&first, 'x');
    _ = tap(&first, 'c');
    try std.testing.expectEqual(.volume, second.focus);
    try std.testing.expectEqual(40, second.value(.brightness));
}

test "the hints follow the focus, and a label of one slider changes only its own" {
    var form: Levels = .{};
    form.control(.brightness).keys = controls.SliderState.default_keys.relabel(.more, "brighter");
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("f/x", bindings.badge(form.hints().slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("+", form.hints().slice()[2].action);
    _ = tap(&form, 'x');
    try std.testing.expectEqualStrings("brighter", form.hints().slice()[2].action);
}

const Contact = Form(.{
    .name = field("Name", TextField.init(16)),
    .city = field("City", TextField.init(16)),
    .notify = field("Notify", controls.SwitchState{}),
});

test "in a text field the letters type, the arrows move, and leaving drops a half-spelled word" {
    var form: Contact = .{};
    try std.testing.expectEqual(Contact.Event{ .changed = .name }, tap(&form, 'x'));
    try std.testing.expectEqualStrings("x", form.value(.name));
    try std.testing.expect(form.textFocus() == form.controlConst(.name));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("fn+f/x", bindings.badge(form.hints().slice()[0].keys, &buffer));
    // Pinyin: switch, spell a word, then move on before it is chosen.
    const switch_key: KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    _ = form.handleKey(switch_key);
    _ = form.handleKey(.{ .key = .{ .named = .space }, .down = false });
    _ = tap(&form, 'n');
    try std.testing.expect(form.controlConst(.name).isComposing());
    // While a word is spelled every key is the word's: the focus stays.
    try std.testing.expectEqual(Contact.Event.used, form.handleKey(press(.{ .named = .down })));
    try std.testing.expectEqual(.name, form.focus);
    // Esc drops the word, and is the screen's only the next time.
    try std.testing.expectEqual(Contact.Event.used, form.handleKey(press(.{ .named = .esc })));
    try std.testing.expectEqual(Contact.Event.used, form.handleKey(.{ .key = .{ .named = .esc }, .down = false }));
    try std.testing.expectEqual(Contact.Event.ignored, form.handleKey(press(.{ .named = .esc })));
    try std.testing.expectEqual(Contact.Event.used, form.handleKey(press(.{ .named = .down })));
    try std.testing.expectEqual(.city, form.focus);
    // A focus that the screen moves drops a word half spelled: no letter reaches the next field.
    _ = form.handleKey(switch_key);
    _ = form.handleKey(.{ .key = .{ .named = .space }, .down = false });
    _ = tap(&form, 'n');
    try std.testing.expect(form.controlConst(.city).isComposing());
    form.setFocus(.name);
    try std.testing.expect(!form.controlConst(.city).isComposing());
    try std.testing.expectEqualStrings("x", form.value(.name));
    try std.testing.expectEqualStrings("", form.value(.city));
    form.setFocus(.city);
    _ = form.handleKey(press(.{ .named = .down }));
    try std.testing.expectEqual(null, form.textFocus());
    try std.testing.expectEqual(Contact.Event{ .changed = .notify }, form.handleKey(press(.{ .named = .enter })));
    try std.testing.expect(form.value(.notify));
}

test "a rejected field gets the focus and its mark, and a change clears the mark" {
    var form: Contact = .{};
    form.setFocus(.notify);
    form.reject(.city);
    try std.testing.expectEqual(.city, form.focus);
    try std.testing.expect(form.invalid.contains(.city));
    _ = tap(&form, 'a');
    try std.testing.expect(!form.invalid.contains(.city));
}

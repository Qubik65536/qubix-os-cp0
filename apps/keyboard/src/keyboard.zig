//! The Keyboard and mouse screen: the list of destinations, waiting for a cable or a pairing,
//! and the session. It owns the transport and lets go of every key when anything ends.

const std = @import("std");
const kit = @import("kit");
const hid = @import("hid.zig");
const computers = @import("computers.zig");
const draw = @import("draw.zig");
const keys = @import("keys.zig");
const macros = @import("macros.zig");
const profiles = @import("profile.zig");
const sessions = @import("session.zig");
const storage = @import("storage.zig");
const transports = @import("transport.zig");
const FakeBluez = @import("bluetooth.zig").FakeBluez;
const Editor = @import("editor.zig").Editor;
const Outcome = @import("editor.zig").Outcome;
const Output = @import("output.zig").Output;
const View = @import("slides.zig").View;

const Session = sessions.Session;
const Tap = sessions.Tap;

pub const Screen = enum { devices, usb, pairing, connecting, session };

/// A line of the Devices list.
pub const Row = union(enum) {
    usb,
    pair,
    saved: usize,

    pub fn kind(self: Row) transports.Kind {
        return if (self == .usb) .usb else .bluetooth;
    }
};

/// The line at a place of Devices: the cable, pairing, then the saved computers.
pub fn rowAt(index: usize) Row {
    return switch (index) {
        0 => .usb,
        1 => .pair,
        else => .{ .saved = index - 2 },
    };
}

/// Esc or Tab while down: a tap once it comes up early enough. Shift+Tab sends Shift with it.
const HeldTap = struct { key: Tap, shift: bool = false, ms: u32 = 0 };

/// How often time passes while Esc or Tab is down, to tell a tap from a hold.
const tap_check_ms = 50;

/// A question over the screen, with its text.
const Dialog = struct {
    about: union(enum) {
        /// Whether a new computer may use this device, by the number of the question.
        allow: u32,
        /// Whether a saved computer goes, by its place.
        forget: usize,
    },
    box: kit.Confirmation = undefined,
    text: kit.Text(200) = .{},
    ms: u32 = 0,
};

/// A question that comes up by itself takes no answer for so long: the key was meant for
/// what was there before.
const unready_ms = 600;

/// A state for a documentation picture: the screen, the mode and keys pressed after.
pub const Example = struct {
    screen: Screen = .devices,
    saved_computer: ?[]const u8 = null,
    mode: sessions.Mode = .type,
    modes_open: bool = false,
    tab: macros.Kind = .shortcut,
    slides_view: View = .controls,
    slides_elapsed_ms: u64 = 0,
    keys: []const kit.KeyEvent = &.{},
    /// USB asks for the password, with some of it typed.
    password: ?std.Io = null,
    /// A new computer asks while the device waits for one.
    asks: bool = false,
    /// A phone came over its connection for sound while the device waits.
    is_classic: bool = false,
};

/// What the prompt for the password says.
const usb_purpose = "Keyboard over USB needs your password.";

// Too large for the stack.
var macros_text: [macros.max_file_size]u8 = undefined;

pub const Keyboard = struct {
    out: Output,
    computers: computers.Computers = .{},
    library: macros.Library = .samples(),
    computers_file: ?storage.File = null,
    macros_file: ?storage.File = null,
    screen: Screen = .devices,
    /// The selected line of Devices.
    selected: usize = 0,
    /// The line that was opened: the computer of the session.
    destination: Row = .usb,
    /// Why the last session ended, such as a lost connection.
    notice: ?[]const u8 = null,
    session: Session = .{},
    editor: ?Editor = null,
    /// Why the last save of a file failed.
    save_problem: ?anyerror = null,
    /// The list has a change that isn't in the file, as it couldn't be saved.
    is_list_unsaved: bool = false,
    /// Which screen each key that is down belongs to: this one, or one that has gone.
    held_keys: kit.HeldKeys = .{},
    held_tap: ?HeldTap = null,
    /// Asks for the user's password when sudo wants it for USB.
    password: kit.Password = .{},
    dialog: ?Dialog = null,
    /// The place of the saved computer whose pairing is being taken back.
    forgetting: ?usize = null,

    pub fn rowCount(self: *const Keyboard) usize {
        return 2 + self.computers.count;
    }

    pub fn rowName(self: *const Keyboard, line: Row) []const u8 {
        return switch (line) {
            .usb => "USB Cable",
            .pair => "Bluetooth LE",
            .saved => |index| self.computers.saved[index].name(),
        };
    }

    /// The computer's name in a session. A USB computer gives none.
    pub fn computerName(self: *const Keyboard) []const u8 {
        return switch (self.destination) {
            .usb, .pair => "Computer",
            .saved => |index| self.computers.saved[index].name(),
        };
    }

    pub fn profileOf(self: *const Keyboard, line: Row) profiles.Profile {
        return switch (line) {
            .usb, .pair => self.computers.usb_profile,
            .saved => |index| self.computers.saved[index].profile,
        };
    }

    fn readMacros(self: *Keyboard) bool {
        if (self.macros_file) |*file| if (file.read(&macros_text)) |text| {
            self.library = .parse(text);
            return true;
        };
        return false;
    }

    fn readComputers(self: *Keyboard) bool {
        var buffer: [computers.max_file_size]u8 = undefined;
        if (self.computers_file) |*file| if (file.read(&buffer)) |text| {
            self.computers = .parse(text);
            return true;
        };
        return false;
    }

    /// Why the macros on the screen aren't those of the file.
    pub fn macrosAreUnread(self: *const Keyboard) bool {
        return if (self.macros_file) |file| file.is_unread else false;
    }

    pub fn computersAreUnread(self: *const Keyboard) bool {
        return if (self.computers_file) |file| file.is_unread else false;
    }

    /// Reads both files at the start.
    pub fn load(self: *Keyboard) void {
        _ = self.readMacros();
        // The samples are for a first start. Here they would look as if they had replaced the user's own.
        if (self.macrosAreUnread()) self.library = .{};
        _ = self.readComputers();
    }

    fn saveComputers(self: *Keyboard) void {
        const file = self.computers_file orelse return;
        // The screen says it as long as it is so.
        if (file.is_unread) return;
        var buffer: [computers.max_file_size]u8 = undefined;
        file.write(self.computers.format(&buffer)) catch |err| {
            self.save_problem = err;
            self.is_list_unsaved = true;
            return;
        };
        self.save_problem = null;
        self.is_list_unsaved = false;
    }

    /// Takes the list from the file, where Settings may have forgotten a computer since. The selection stays on its computer. A change that
    /// couldn't be saved is only here, so then the list stays.
    fn refreshComputers(self: *Keyboard) void {
        const selected: ?computers.Computer = switch (rowAt(self.selected)) {
            .usb, .pair => null,
            .saved => |index| if (index < self.computers.count) self.computers.saved[index] else null,
        };
        if (self.is_list_unsaved or !self.readComputers()) return;
        if (selected) |*computer| if (self.computers.find(computer.address, computer.name())) |index| {
            self.selected = self.rowCount() - self.computers.count + index;
        };
        self.selected = @min(self.selected, self.rowCount() - 1);
    }

    fn saveMacros(self: *Keyboard) void {
        const file = self.macros_file orelse return;
        if (file.is_unread) return;
        file.write(self.library.format(&macros_text)) catch |err| {
            self.save_problem = err;
            return;
        };
        self.save_problem = null;
    }

    /// A new screen: keys still down belong to the old one and never reach the computer.
    fn changed(self: *Keyboard) void {
        // Their releases are not needed: what the old screen sent is let go of already.
        _ = self.held_keys.handOver();
        self.held_tap = null;
    }

    fn open(self: *Keyboard) void {
        const line = rowAt(self.selected);
        self.destination = line;
        self.notice = null;
        self.out.forget();
        self.out.failed = false;
        self.out.transport.start(switch (line) {
            .usb => .usb,
            .pair => .{ .pair = self.computers.saved[0..self.computers.count] },
            .saved => |index| .{ .saved = self.computers.saved[index].address },
        });
        self.screen = switch (line) {
            .usb => .usb,
            .pair => .pairing,
            .saved => .connecting,
        };
        self.changed();
        self.checkLink();
    }

    fn enterSession(self: *Keyboard) void {
        if (self.destination == .pair) {
            const peer = self.out.transport.peer();
            const index = self.computers.add(peer.address, peer.name, self.computers.usb_profile);
            self.destination = .{ .saved = index };
            self.saveComputers();
        }
        self.session = .{ .profile = self.profileOf(self.destination) };
        self.screen = .session;
        self.changed();
    }

    /// Keeps the name that a computer has now. A phone may tell it only after it has paired.
    fn followName(self: *Keyboard) void {
        const index = switch (self.destination) {
            .usb, .pair => return,
            .saved => |index| index,
        };
        const saved = &self.computers.saved[index];
        const peer = self.out.transport.peer();
        if (peer.name.len == 0 or saved.address == null or peer.address == null) return;
        if (!saved.address.?.is(peer.address.?) or std.mem.eql(u8, saved.name(), peer.name)) return;
        saved.label = computers.cleanName(peer.name);
        self.changed();
        if (self.is_list_unsaved) return self.saveComputers();
        // Settings may have changed the list since the session began: only the name goes into the newest one. The session keeps its own,
        // where it has its place.
        const own = self.computers;
        defer self.computers = own;
        if (self.readComputers()) {
            const place = self.computers.find(peer.address, "") orelse return;
            self.computers.saved[place].label = computers.cleanName(peer.name);
        }
        self.saveComputers();
    }

    /// Ends the session or the wait: lets go of everything, then ends the connection.
    fn backToDevices(self: *Keyboard, notice: ?[]const u8) void {
        if (self.screen == .session) self.session.interrupt(&self.out);
        self.password.close();
        self.out.transport.end();
        self.dialog = null;
        self.editor = null;
        self.screen = .devices;
        self.refreshComputers();
        self.notice = notice;
        self.changed();
    }

    /// The connection is gone. The computer has let go by itself, and nothing waits for the
    /// next connection.
    fn loseConnection(self: *Keyboard) void {
        self.session.lose();
        self.out.forget();
        self.out.failed = false;
        self.out.transport.end();
        self.editor = null;
        self.screen = .devices;
        self.refreshComputers();
        self.notice = "The connection is lost.";
        self.changed();
    }

    /// The prompt over the USB screen. A key that is down stays with what was there before.
    fn askPassword(self: *Keyboard) void {
        if (self.password.isOpen() or self.out.transport != .device) return;
        self.password.open(self.out.transport.device.usb.io, .{ .sudo = self.out.transport.sudo() }, usb_purpose, .{});
        self.changed();
    }

    fn openDialog(self: *Keyboard, dialog: Dialog, answers: struct { yes: []const u8, no: []const u8, first: kit.Confirmation.Choice }) void {
        self.dialog = dialog;
        const open_dialog = &self.dialog.?;
        // The box shows the text from here, so it is made last.
        open_dialog.box = .init(.{ .message = open_dialog.text.get(), .confirm_label = answers.yes, .cancel_label = answers.no, .default_choice = answers.first });
        self.changed();
    }

    /// Shows the question of a new computer, and takes it away when the computer gives up.
    fn followQuestion(self: *Keyboard) void {
        const asking = self.out.transport.asking();
        if (self.dialog) |*dialog| if (dialog.about == .allow) {
            if (asking) |found| if (found.number == dialog.about.allow) return;
            self.dialog = null;
            self.changed();
        };
        const found = asking orelse return;
        var dialog: Dialog = .{ .about = .{ .allow = found.number } };
        if (found.code) |code| {
            dialog.text.print("Let {s} use this as its keyboard? It must show {d:0>3} {d:0>3} too.", .{ found.name, code / 1000 % 1000, code % 1000 });
        } else if (found.is_paired) {
            dialog.text.print("Let {s} use this as its keyboard? It has paired before.", .{found.name});
        } else {
            dialog.text.print("Let {s} use this as its keyboard? It shows no code. Is it yours?", .{found.name});
        }
        self.openDialog(dialog, .{ .yes = "Allow", .no = "No", .first = .cancel });
    }

    fn askToForget(self: *Keyboard, index: usize) void {
        var dialog: Dialog = .{ .about = .{ .forget = index } };
        dialog.text.print("Forget {s}? It has to pair again, for Music too.", .{self.computers.saved[index].name()});
        self.openDialog(dialog, .{ .yes = "Forget", .no = "Keep", .first = .confirm });
    }

    /// Takes a computer off the list, once its pairing is gone.
    fn finishForgetting(self: *Keyboard) void {
        const index = self.forgetting orelse return;
        const outcome = self.out.transport.forgetting();
        if (outcome == .busy) return;
        const gone = self.computers.saved[index];
        self.refreshComputers();
        switch (outcome) {
            .busy => unreachable,
            .none, .done => {
                if (self.computers.find(gone.address, gone.name())) |place| self.computers.remove(place);
                self.selected = @min(self.selected, self.rowCount() - 1);
                self.saveComputers();
                self.notice = "Forgotten";
            },
            .failed => self.notice = self.out.transport.reason(),
        }
        self.forgetting = null;
    }

    fn answerDialog(self: *Keyboard, event: kit.KeyEvent) void {
        const dialog = &self.dialog.?;
        if (dialog.about == .allow and dialog.ms < unready_ms) return;
        const outcome = dialog.box.handleKey(event);
        if (outcome == .pending) return;
        const about = dialog.about;
        self.dialog = null;
        self.changed();
        switch (about) {
            .allow => self.out.transport.answer(outcome == .confirmed),
            .forget => |index| if (outcome == .confirmed) {
                self.forgetting = index;
                self.notice = "Forgetting";
                // One without an address has never paired with this device.
                if (self.computers.saved[index].address) |address| self.out.transport.forget(address);
                self.finishForgetting();
            },
        }
    }

    fn checkLink(self: *Keyboard) void {
        const state = self.out.transport.state();
        switch (self.screen) {
            .devices => self.finishForgetting(),
            .usb, .pairing, .connecting => switch (state) {
                .connected => self.enterSession(),
                .unavailable => self.backToDevices(self.out.transport.reason()),
                .lost => self.backToDevices("The connection is lost."),
                .needs_password => self.askPassword(),
                .idle, .waiting => {},
            },
            .session => if (state != .connected or self.out.failed) self.loseConnection() else self.followName(),
        }
        self.followQuestion();
    }

    fn applyEffect(self: *Keyboard, effect: sessions.Effect) void {
        switch (effect) {
            .none => {},
            .changed => self.changed(),
            .leave => self.backToDevices(null),
            .edit => |which| {
                self.editor = if (which.nth) |nth|
                    .initEdit(self.library.get(which.kind, nth).?, nth)
                else
                    .initNew(which.kind);
                self.changed();
            },
        }
    }

    fn finishEditing(self: *Keyboard, outcome: Outcome) void {
        const editor = &(self.editor orelse return);
        switch (outcome) {
            .none => return,
            .cancel => {},
            .save => {
                const macro = editor.result().macro;
                const nth = self.library.put(editor.nth, macro) catch |err| {
                    editor.problem = if (err == error.TooManyMacros) "The list is full." else "It isn't saved.";
                    return;
                };
                self.saveMacros();
                self.session.tab = macro.kind;
                self.session.selection[@backingInt(macro.kind)] = nth;
            },
        }
        self.editor = null;
        self.session.clampSelection(&self.library);
        self.changed();
    }

    fn handleTap(self: *Keyboard, held: HeldTap) kit.Action {
        const which = held.key;
        switch (self.screen) {
            .devices => if (which == .esc) return .quit,
            .usb, .pairing, .connecting => if (which == .esc) self.backToDevices(null),
            .session => if (self.editor) |*editor| {
                self.finishEditing(editor.tap(which));
            } else {
                self.applyEffect(self.session.tap(&self.out, which, held.shift));
            },
        }
        return .none;
    }

    fn handleDevices(self: *Keyboard, press: keys.Press) void {
        if (!press.down) return;
        const count = self.rowCount();
        if (press.isLetter('f') or press.is(.up)) self.selected -|= 1;
        if (press.isLetter('x') or press.is(.down)) self.selected = @min(self.selected + 1, count - 1);
        // The place of the computer that goes must stay the same meanwhile.
        if (!press.isNew() or self.forgetting != null) return;
        if (press.is(.enter)) return self.open();
        if (press.isLetter('d')) switch (rowAt(self.selected)) {
            .usb, .pair => {},
            .saved => |index| return self.askToForget(index),
        };
        if (press.isLetter('s')) {
            switch (rowAt(self.selected)) {
                .usb => self.computers.usb_profile = self.computers.usb_profile.next(),
                .pair => return,
                .saved => |index| self.computers.saved[index].profile = self.computers.saved[index].profile.next(),
            }
            self.saveComputers();
        }
    }

    fn handlePress(self: *Keyboard, press: keys.Press) void {
        switch (self.screen) {
            .devices => self.handleDevices(press),
            .usb, .pairing, .connecting => {},
            .session => if (self.editor) |*editor| {
                self.finishEditing(editor.handle(press));
            } else {
                self.applyEffect(self.session.handle(&self.out, &self.library, press));
            },
        }
    }

    /// Esc and Tab act when they come up, so that holding them can go Home or lock instead.
    fn handleEscOrTab(self: *Keyboard, which: Tap, press: keys.Press) kit.Action {
        if (press.down) {
            if (press.repeat) return .none;
            // Esc stops text on its way at once, and does nothing more.
            if (which == .esc and self.screen == .session and self.session.typing != null) {
                self.session.stopTyping(&self.out);
                return .none;
            }
            self.held_tap = .{ .key = which, .shift = press.shift };
            return .none;
        }
        const held = self.held_tap orelse return .none;
        self.held_tap = null;
        if (held.key != which or held.ms >= kit.tap_ms) return .none;
        return self.handleTap(held);
    }

    pub fn handleKey(self: *Keyboard, event: kit.KeyEvent) kit.Action {
        // A key held through a change of screen never reaches the computer, but a fresh press
        // always does, even when the release of the last one never came.
        const owned = self.held_keys.filter(event) orelse return .none;
        // The prompt has every key, and none reaches the computer.
        if (self.password.isOpen()) {
            if (self.password.handleKey(owned) == .cancelled) self.backToDevices(self.password.reason());
            return .none;
        }
        if (self.dialog != null) {
            self.answerDialog(owned);
            self.checkLink();
            return .none;
        }
        const press = keys.fromKit(owned);
        // The form's text field has the keys first: while a word is spelled, Esc, Tab and Enter
        // are its own. Nothing typed there can reach the computer.
        if (self.screen == .session) if (self.editor) |*editor| {
            const typed: kit.KeyEvent = .{ .key = press.key, .down = press.down, .ctrl = press.ctrl, .alt = press.alt, .function = press.function, .shift = press.shift, .repeat = press.repeat };
            if (editor.typeKey(typed)) return .none;
        };
        const action: kit.Action = if (press.isPlain() and press.is(.esc))
            self.handleEscOrTab(.esc, press)
        else if (press.isPlain() and press.is(.tab))
            self.handleEscOrTab(.tab, press)
        else blk: {
            self.handlePress(press);
            break :blk .none;
        };
        if (action == .quit) self.backToDevices(null) else self.checkLink();
        return action;
    }

    /// Settings may have forgotten a computer while another app was in front, and a file that couldn't be read
    /// may be repaired.
    fn reload(self: *Keyboard) void {
        if (self.macrosAreUnread() and self.editor == null and self.session.typing == null and self.readMacros()) {
            self.session.clampSelection(&self.library);
            self.changed();
        }
        if (self.screen != .devices or self.dialog != null or self.forgetting != null) return;
        self.refreshComputers();
        self.changed();
    }

    /// The kit says whether the app is in front. On the way out it lets go of everything, since
    /// the releases go to another program, but it keeps the session. It stops waiting for a
    /// computer over Bluetooth: nobody would see who asks.
    pub fn focused(self: *Keyboard, on: bool) void {
        if (on) return self.reload();
        self.password.leave();
        self.dialog = null;
        switch (self.screen) {
            .session => self.session.interrupt(&self.out),
            .pairing, .connecting => return self.backToDevices("It stopped when you left."),
            .devices, .usb => {},
        }
        self.changed();
    }

    /// The app ends, also when the system closed it: the computer keeps no key and no keyboard.
    pub fn close(self: *Keyboard) void {
        if (self.screen != .devices) self.backToDevices(null);
        self.out.transport.finish();
    }

    pub fn tickInterval(self: *const Keyboard) ?u32 {
        var interval: ?u32 = self.out.transport.pollInterval();
        const others = [_]?u32{
            if (self.held_tap != null) tap_check_ms else null,
            self.password.tickInterval(),
            if (self.screen == .session) self.session.tickInterval() else null,
        };
        for (others) |other| if (other) |ms| {
            interval = @min(interval orelse ms, ms);
        };
        return interval;
    }

    pub fn tick(self: *Keyboard, elapsed_ms: u32) void {
        self.out.clock_ms += elapsed_ms;
        if (self.held_tap) |*held| held.ms +|= elapsed_ms;
        if (self.dialog) |*dialog| dialog.ms +|= elapsed_ms;
        if (self.password.tick(elapsed_ms) == .allowed) {
            self.changed();
            self.out.transport.startWithPassword();
        }
        self.out.transport.advance(elapsed_ms);
        if (self.screen == .session) self.session.tick(&self.out, elapsed_ms);
        self.checkLink();
    }

    pub fn view(self: *const Keyboard, ui: *kit.Ui) void {
        draw.view(self, ui);
    }

    /// The whole frame, for the snapshots, which draw the app outside the runtime.
    pub fn render(self: *const Keyboard, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// The app in a given state, for documentation pictures. The simulated computer answers
    /// at once.
    pub fn showing(self: *Keyboard, state: Example) void {
        self.* = .{ .out = .{ .transport = .{ .simulated = .{ .delay_ms = 0 } } } };
        if (state.saved_computer) |name| _ = self.computers.add(.parse("02:00:00:00:00:02"), name, .linux);
        switch (state.screen) {
            .devices => {
                for (state.keys) |event| _ = self.handleKey(event);
                return;
            },
            .usb => {
                self.out.transport.simulated.delay_ms = 1000;
                self.selected = 0;
                self.open();
                const io = state.password orelse return;
                self.password.open(io, .{ .user = "sample" }, usb_purpose, .{});
                self.password.showTyped(false);
                return;
            },
            .pairing => {
                self.out.transport.simulated.delay_ms = if (state.asks) 0 else 1000;
                self.out.transport.simulated.asks = state.asks;
                self.out.transport.simulated.is_classic = state.is_classic;
                if (state.is_classic) self.out.transport.simulated.peer = "Phone";
                self.selected = 1;
                self.open();
                return;
            },
            .connecting, .session => {
                self.selected = if (state.saved_computer != null) 2 else 0;
                if (state.screen == .connecting) self.out.transport.simulated.delay_ms = 1000;
                self.open();
            },
        }
        if (self.screen != .session) return;
        self.session.mode = state.mode;
        if (state.modes_open) self.session.modes = .{ .selected = state.mode, .previous = state.mode };
        self.session.tab = state.tab;
        self.session.slides.view = state.slides_view;
        self.session.slides.elapsed_ms = state.slides_elapsed_ms;
        for (state.keys) |event| _ = self.handleKey(event);
    }
};

// Too large for the stack.
var test_app: Keyboard = undefined;
var test_canvas: kit.Canvas = .{};

fn startApp(delay_ms: u32) *Keyboard {
    test_app = .{ .out = .{ .transport = .{ .simulated = .{ .delay_ms = delay_ms } } } };
    return &test_app;
}

fn simulatedOf(app: *Keyboard) *transports.Simulated {
    return &app.out.transport.simulated;
}

/// Lines of the event protocol, such as "key down ctrl+alt+space", and "tick 100".
fn send(app: *Keyboard, lines: []const u8) kit.Action {
    var action: kit.Action = .none;
    var each = std.mem.tokenizeScalar(u8, lines, '\n');
    while (each.next()) |line| {
        switch (kit.Event.parse(line) catch unreachable) {
            .key => |event| action = app.handleKey(event),
            .tick => |ms| app.tick(ms),
            else => {},
        }
    }
    return action;
}

/// A key pressed and released.
fn hit(app: *Keyboard, name: []const u8) kit.Action {
    var buffer: [64]u8 = undefined;
    _ = send(app, std.fmt.bufPrint(&buffer, "key down {s}", .{name}) catch unreachable);
    return send(app, std.fmt.bufPrint(&buffer, "key up {s}", .{name}) catch unreachable);
}

fn connectByUsb(app: *Keyboard) void {
    app.selected = 0;
    _ = hit(app, "enter");
    _ = send(app, "tick 5000");
    std.debug.assert(app.screen == .session);
}

fn openMode(app: *Keyboard, number: []const u8) void {
    _ = hit(app, "ctrl+alt+space");
    _ = hit(app, number);
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var seen: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (seen[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        seen[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

/// The first key of each report that came to the computer behind the stand-in for BlueZ.
fn expectLastKeys(expected: []const u8) !void {
    var buffer: [16]u8 = undefined;
    for (expected) |usage| {
        const report = (try fake_bluez.report(.keyboard, &buffer)) orelse return error.NoReport;
        try std.testing.expectEqual(usage, report[2]);
    }
    try std.testing.expectEqual(null, try fake_bluez.report(.keyboard, &buffer));
}

fn expectIdle(app: *Keyboard) !void {
    try std.testing.expectEqual(transports.Computer{}, simulatedOf(app).computer);
    try std.testing.expect(app.out.isIdle());
}

/// The keyboard report sent a number of reports from the end.
fn keyboardReport(app: *Keyboard, back: usize) hid.KeyboardReport {
    return simulatedOf(app).recent(back).?.report.keyboard;
}

test "USB shows the warning while it waits, then Type starts" {
    const app = startApp(500);
    _ = hit(app, "enter");
    try std.testing.expectEqual(Screen.usb, app.screen);
    _ = send(app, "tick 400");
    try std.testing.expectEqual(Screen.usb, app.screen);
    _ = send(app, "tick 100");
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqual(sessions.Mode.type, app.session.mode);
}

test "cancelling a pairing saves nothing and connects nothing" {
    const app = startApp(1000);
    _ = hit(app, "x");
    _ = hit(app, "enter");
    try std.testing.expectEqual(Screen.pairing, app.screen);
    _ = hit(app, "esc");
    try std.testing.expectEqual(Screen.devices, app.screen);
    _ = send(app, "tick 2000");
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqual(0, app.computers.count);
    try std.testing.expectEqual(transports.State.idle, app.out.transport.state());
}

test "a paired computer is saved and reconnects from the list" {
    const app = startApp(0);
    _ = hit(app, "x");
    _ = hit(app, "enter");
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqualStrings("Laptop", app.computerName());
    _ = hit(app, "esc");
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqual(3, app.rowCount());
    _ = hit(app, "x");
    _ = hit(app, "x");
    _ = hit(app, "enter");
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqual(Row{ .saved = 0 }, app.destination);
    try std.testing.expectEqual(1, app.computers.count);
}

test "Type sends fxzc as keys going down and up" {
    const app = startApp(0);
    connectByUsb(app);
    for ("fxzc") |letter| _ = hit(app, &.{letter});
    try std.testing.expectEqual(8, simulatedOf(app).sent);
    const usages = [_]u8{ 0x09, 0x1b, 0x1d, 0x06 };
    for (usages, 0..) |usage, index| {
        try std.testing.expectEqual(usage, keyboardReport(app, 7 - index * 2).keys[0]);
        try std.testing.expect(keyboardReport(app, 6 - index * 2).isEmpty());
    }
    // A capital letter brings its Shift, and a held key repeats on the computer, not here.
    _ = send(app, "key down F\nkey repeat F\nkey repeat F");
    try std.testing.expectEqual(9, simulatedOf(app).sent);
    try std.testing.expect(keyboardReport(app, 0).modifiers.shift);
    _ = send(app, "key up F");
    try expectIdle(app);
}

test "a capital comes up on the computer when Shift came up first" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down A");
    try std.testing.expectEqual(0x04, keyboardReport(app, 0).keys[0]);
    _ = send(app, "key up a");
    try expectIdle(app);
}

test "Shift reaches the computer with every key in Type" {
    const app = startApp(0);
    connectByUsb(app);
    const shift: hid.Modifiers = .{ .shift = true };
    // Shift+A: the letter's usage with the Shift bit, while it is held.
    _ = send(app, "key down shift+a");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = shift, .keys = .{ 0x04, 0, 0, 0, 0, 0 } }, keyboardReport(app, 0));
    try std.testing.expectEqualStrings("Sent A", app.session.status());
    _ = send(app, "key up shift+a");
    try expectIdle(app);
    _ = hit(app, "shift+enter");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = shift, .keys = .{ hid.usage.enter, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
    try std.testing.expectEqualStrings("Sent Shift+Enter", app.session.status());
    _ = hit(app, "ctrl+shift+k");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .ctrl = true, .shift = true }, .keys = .{ 0x0e, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
    try std.testing.expectEqualStrings("Sent Ctrl+Shift+K", app.session.status());
    // The device types 1 with Shift: the computer gets Shift+1, which a US layout makes !.
    _ = app.handleKey(.{ .key = .{ .character = '1' }, .down = true, .shift = true });
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = shift, .keys = .{ 0x1e, 0, 0, 0, 0, 0 } }, keyboardReport(app, 0));
    try std.testing.expectEqualStrings("Sent Shift+1", app.session.status());
    _ = app.handleKey(.{ .key = .{ .character = '1' }, .down = false, .shift = true });
    // A tap of Shift+Tab sends Shift+Tab, and a plain Tab only Tab.
    _ = hit(app, "shift+tab");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = shift, .keys = .{ hid.usage.tab, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
    try std.testing.expectEqualStrings("Sent Shift+Tab", app.session.status());
    _ = hit(app, "tab");
    try std.testing.expectEqual(hid.KeyboardReport{ .keys = .{ hid.usage.tab, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
    try expectIdle(app);
}

test "a repeat of a key pressed before the screen opened sends nothing" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key repeat a\nkey repeat enter\nkey up a");
    try std.testing.expectEqual(0, simulatedOf(app).sent);
}

test "the letters of the media keys type letters in Type" {
    const app = startApp(0);
    connectByUsb(app);
    for ("qweasd") |letter| _ = hit(app, &.{letter});
    try std.testing.expectEqual(12, simulatedOf(app).sent);
    try std.testing.expectEqual(0x07, keyboardReport(app, 1).keys[0]);
    // With Fn they are media keys.
    _ = hit(app, "play");
    try std.testing.expectEqual(@backingInt(hid.Media.play_pause), simulatedOf(app).recent(1).?.report.consumer.usage);
    try expectIdle(app);
}

test "Modes opens with Fn+Space, and the computer gets no part of it" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down a");
    _ = send(app, "key down ctrl+alt+space");
    // The held key was let go of, and nothing else went out.
    try expectIdle(app);
    const sent = simulatedOf(app).sent;
    _ = send(app, "key up a\nkey up ctrl+alt+space\nkey down x\nkey up x\nkey down f\nkey up f\nkey down x\nkey up x");
    try std.testing.expectEqual(sessions.Mode.mouse, app.session.modes.?.selected);
    _ = hit(app, "enter");
    try std.testing.expectEqual(sessions.Mode.mouse, app.session.mode);
    try std.testing.expectEqual(null, app.session.modes);
    try std.testing.expectEqual(sent, simulatedOf(app).sent);
    // Esc in Modes returns to the mode before.
    openMode(app, "3");
    _ = hit(app, "ctrl+alt+space");
    _ = hit(app, "esc");
    try std.testing.expectEqual(sessions.Mode.media, app.session.mode);
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqual(sent, simulatedOf(app).sent);
}

test "the tour's example is done when Modes goes from Type to Mouse, and only then" {
    defer setExample("") catch {};
    const Case = struct { example: []const u8, modes: []const []const u8, done: bool };
    for ([_]Case{
        .{ .example = sessions.example_name, .modes = &.{"2"}, .done = true },
        .{ .example = sessions.example_name, .modes = &.{"esc"}, .done = false },
        .{ .example = sessions.example_name, .modes = &.{ "3", "2" }, .done = false },
        .{ .example = "nfc-share", .modes = &.{"2"}, .done = false },
        .{ .example = "", .modes = &.{"2"}, .done = false },
    }) |case| {
        try setExample(case.example);
        const app = startApp(0);
        connectByUsb(app);
        _ = hit(app, "ctrl+alt+space");
        try std.testing.expect(!app.session.example_reached);
        _ = hit(app, "esc");
        for (case.modes) |number| openMode(app, number);
        try std.testing.expectEqual(case.done, app.session.example_reached);
    }
}

test "the help on Fn+H has the keys that the hints leave out" {
    const app = startApp(0);
    connectByUsb(app);
    try expectHelp(app, "Fn+Q");
    _ = hit(app, "ctrl+alt+space");
    try expectHelp(app, "F/X");
    _ = hit(app, "2");
    try expectHelp(app, "R/V");
    openMode(app, "3");
    try expectHelp(app, "Q");
    openMode(app, "4");
    try expectHelp(app, "Z/C");
    for (0..2) |_| _ = hit(app, "v");
    try expectHelp(app, "F/X");
    openMode(app, "5");
    try expectHelp(app, "Fn+Space");
    _ = hit(app, "n");
    try expectHelp(app, "Ctrl+Spc");
    _ = hit(app, "tab");
    try expectHelp(app, "1-4");
}

test "a fresh press goes out even when the release of a key held into Modes never came" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down a\nkey down ctrl+alt+space\nkey up ctrl+alt+space");
    _ = hit(app, "esc");
    try std.testing.expectEqual(null, app.session.modes);
    try expectIdle(app);
    // The release of A was lost: its next press is still a press.
    const sent = simulatedOf(app).sent;
    _ = send(app, "key down a");
    try std.testing.expectEqual(sent + 1, simulatedOf(app).sent);
    try std.testing.expectEqual(0x04, keyboardReport(app, 0).keys[0]);
    _ = send(app, "key up a");
    try expectIdle(app);
}

test "a number held in Modes doesn't reach the new mode" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down ctrl+alt+space\nkey up ctrl+alt+space\nkey down enter\nkey repeat enter\nkey repeat enter");
    try std.testing.expectEqual(sessions.Mode.type, app.session.mode);
    // Its repeats and its release stay with Modes.
    _ = send(app, "key up enter");
    try std.testing.expectEqual(0, simulatedOf(app).sent);
}

test "Fn+Esc sends one Escape, and a tap of Esc returns to Devices" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down ctrl+alt+esc\nkey repeat ctrl+alt+esc\nkey up ctrl+alt+esc");
    try std.testing.expectEqual(2, simulatedOf(app).sent);
    try std.testing.expectEqual(hid.usage.esc, keyboardReport(app, 1).keys[0]);
    try expectIdle(app);
    _ = hit(app, "esc");
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqual(2, simulatedOf(app).sent);
}

test "Fn+Space and Fn+Esc work when the kit reports Fn" {
    if (!keys.kit_has_function) return error.SkipZigTest;
    const app = startApp(0);
    connectByUsb(app);
    _ = hit(app, "fn+esc");
    try std.testing.expectEqual(hid.usage.esc, keyboardReport(app, 1).keys[0]);
    _ = hit(app, "fn+space");
    try std.testing.expect(app.session.modes != null);
    _ = hit(app, "fn+tab");
    try std.testing.expectEqual(2, simulatedOf(app).sent);
}

test "holding Esc or Tab sends no tap" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down esc\ntick 300\nkey repeat esc\ntick 350\nkey up esc");
    try std.testing.expectEqual(Screen.session, app.screen);
    _ = send(app, "key down tab\ntick 700\nkey up tab");
    try std.testing.expectEqual(0, simulatedOf(app).sent);
    _ = send(app, "key down tab\ntick 200\nkey up tab");
    try std.testing.expectEqual(2, simulatedOf(app).sent);
    try std.testing.expectEqual(hid.usage.tab, keyboardReport(app, 1).keys[0]);
}

test "Alt+Tab and Ctrl+Esc pass through in Type" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down alt+tab");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .alt = true }, .keys = .{ hid.usage.tab, 0, 0, 0, 0, 0 } }, keyboardReport(app, 0));
    _ = send(app, "key up alt+tab\nkey down ctrl+esc\nkey up ctrl+esc");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .ctrl = true }, .keys = .{ hid.usage.esc, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
    try std.testing.expectEqual(Screen.session, app.screen);
    try expectIdle(app);
}

test "a drag ends with Modes, focus loss and a lost connection, and the next click works" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "2");
    // Space and Fn+Space are one key, so this drag holds Enter.
    _ = send(app, "key down enter\nkey down c\ntick 100");
    try std.testing.expect(simulatedOf(app).computer.buttons.left);
    _ = send(app, "key down ctrl+alt+space");
    try expectIdle(app);
    _ = send(app, "key up enter\nkey up c\nkey up ctrl+alt+space\nkey down 2\nkey up 2");

    _ = hit(app, "d");
    try std.testing.expect(simulatedOf(app).computer.buttons.left);
    app.focused(false);
    try expectIdle(app);
    _ = send(app, "key down enter");
    try std.testing.expect(simulatedOf(app).computer.buttons.left);
    _ = send(app, "key up enter");
    try expectIdle(app);

    _ = hit(app, "d");
    simulatedOf(app).drop();
    _ = send(app, "tick 10");
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqualStrings("The connection is lost.", app.notice.?);
    connectByUsb(app);
    openMode(app, "2");
    try std.testing.expectEqual(null, app.session.mouse.drag);
    _ = send(app, "key down space");
    try std.testing.expect(simulatedOf(app).computer.buttons.left);
    _ = send(app, "key up space");
    try expectIdle(app);
}

test "closing the app lets go of a held key and ends the connection" {
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down a");
    app.close();
    try expectIdle(app);
    try std.testing.expectEqual(transports.State.idle, app.out.transport.state());
}

test "a new computer gets the keyboard after a yes, and a no saves nothing" {
    const app = startApp(100);
    simulatedOf(app).asks = true;
    app.selected = 1;
    _ = hit(app, "enter");
    _ = send(app, "tick 100");
    try std.testing.expectEqualStrings("Let Laptop use this as its keyboard? It must show 482 913 too.", app.dialog.?.box.message);
    // A key that was meant for the screen before answers nothing, and neither does its release.
    _ = send(app, "key down enter\ntick 700\nkey repeat enter\nkey up enter");
    try std.testing.expect(app.dialog != null and app.screen == .pairing);
    // Enter alone is the safe answer.
    _ = hit(app, "enter");
    try std.testing.expect(app.dialog == null and app.screen == .pairing);
    _ = send(app, "tick 2000");
    try std.testing.expect(app.dialog == null and app.computers.count == 0);
    _ = hit(app, "esc");

    _ = hit(app, "enter");
    _ = send(app, "tick 100\ntick 700");
    _ = hit(app, "c");
    _ = hit(app, "enter");
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqual(0, simulatedOf(app).sent);
    try std.testing.expect(app.computers.saved[0].address != null);
    _ = hit(app, "esc");
    // It reconnects without a question, and its new name is kept.
    app.computers.saved[0].label.set("Computer");
    app.selected = 2;
    _ = hit(app, "enter");
    _ = send(app, "tick 100\ntick 100");
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqualStrings("Laptop", app.computerName());
}

test "leaving the front stops the wait for a computer and its question" {
    const app = startApp(100);
    simulatedOf(app).asks = true;
    app.selected = 1;
    _ = hit(app, "enter");
    _ = send(app, "tick 100");
    try std.testing.expect(app.dialog != null);
    app.focused(false);
    try std.testing.expect(app.dialog == null and app.screen == .devices);
    try std.testing.expectEqual(transports.State.idle, app.out.transport.state());
    _ = send(app, "tick 5000");
    try std.testing.expectEqual(0, app.computers.count);
}

test "a computer that Settings has forgotten is gone when Keyboard comes back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &path_buffer);
    var file_buffer: [1100]u8 = undefined;
    const app = &test_app;
    app.* = .{ .out = .{ .transport = .{ .simulated = .{} } }, .computers_file = .{ .io = io, .path = try std.fmt.bufPrint(&file_buffer, "{s}/keyboard.conf", .{path_buffer[0..length]}) } };
    _ = app.computers.add(null, "Laptop", .macos);
    _ = app.computers.add(null, "Phone", .linux);
    app.saveComputers();
    app.selected = app.rowCount() - 1;
    app.focused(false);
    try directory.dir.writeFile(io, .{ .sub_path = "keyboard.conf", .data = "usb linux\ncomputer macos Laptop\n" });
    app.focused(true);
    try std.testing.expectEqual(1, app.computers.count);
    try std.testing.expectEqualStrings("Laptop", app.computers.saved[0].name());
    try std.testing.expect(app.selected < app.rowCount());
}

test "a computer that Settings has forgotten during a session doesn't come back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &path_buffer);
    var file_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&file_buffer, "{s}/keyboard.conf", .{path_buffer[0..length]});
    // By Esc, by a lost connection, and with a change here that couldn't be saved.
    for ([_]enum { left, lost, unsaved }{ .left, .lost, .unsaved }) |end| {
        const app = startApp(0);
        app.computers_file = .{ .io = io, .path = path };
        _ = app.computers.add(null, "Laptop", .macos);
        _ = app.computers.add(null, "Phone", .linux);
        app.saveComputers();
        connectByUsb(app);
        app.focused(false);
        try directory.dir.writeFile(io, .{ .sub_path = "keyboard.conf", .data = "usb linux\ncomputer linux Phone\n" });
        app.focused(true);
        app.is_list_unsaved = end == .unsaved;
        app.selected = 3;
        if (end == .lost) app.loseConnection() else _ = hit(app, "esc");
        try std.testing.expectEqual(Screen.devices, app.screen);
        try std.testing.expectEqual(@as(usize, if (end == .unsaved) 2 else 1), app.computers.count);
        try std.testing.expectEqualStrings("Phone", app.computers.saved[app.selected - 2].name());
        _ = hit(app, "s");
        var text: [computers.max_file_size]u8 = undefined;
        const saved = try directory.dir.readFile(io, "keyboard.conf", &text);
        try std.testing.expectEqual(end == .unsaved, std.mem.indexOf(u8, saved, "Laptop") != null);
    }
}

test "D forgets a saved computer after a question" {
    const app = startApp(0);
    _ = app.computers.add(.parse("02:00:00:00:00:01"), "Laptop", .linux);
    _ = app.computers.add(null, "Studio PC", .linux);
    _ = hit(app, "d");
    try std.testing.expect(app.dialog == null);
    app.selected = 2;
    _ = hit(app, "d");
    _ = hit(app, "esc");
    try std.testing.expect(app.dialog == null and app.computers.count == 2 and app.screen == .devices);
    _ = hit(app, "d");
    _ = hit(app, "enter");
    try std.testing.expectEqualStrings("Forgotten", app.notice.?);
    try std.testing.expectEqualStrings("Studio PC", app.computers.saved[0].name());
    _ = hit(app, "d");
    _ = hit(app, "enter");
    try std.testing.expectEqual(0, app.computers.count);
    try std.testing.expectEqual(1, app.selected);
}

// Too large for the stack, and one for the whole app.
var fake_bluez: FakeBluez = undefined;

/// The app on a device whose BlueZ is the stand-in.
fn startOnBluez() !*Keyboard {
    fake_bluez = .{};
    try fake_bluez.begin();
    test_app = .{ .out = .{ .transport = .{ .device = .{ .usb = .{ .io = std.testing.io }, .bluetooth = fake_bluez.app } } } };
    return &test_app;
}

/// Lets BlueZ and the app work, as if so much time had passed.
fn passWithBluez(app: *Keyboard, elapsed_ms: u32) !void {
    app.tick(elapsed_ms);
    var quiet: usize = 0;
    while (quiet < 5) : (quiet += 1) {
        while (try fake_bluez.bus.next()) |message| {
            try fake_bluez.handle(&message);
            quiet = 0;
        }
        app.tick(0);
        std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    }
}

test "a session over Bluetooth LE leaves no key down, whatever ends it" {
    const app = try startOnBluez();
    defer fake_bluez.bus.deinit();
    const bluetooth = &app.out.transport.device.bluetooth;
    defer bluetooth.bus.close();
    const laptop = &fake_bluez.computers[0];
    laptop.is_there = true;
    laptop.is_paired = true;
    app.selected = 1;
    _ = hit(app, "enter");
    try passWithBluez(app, 0);
    // One that has paired for something else asks by reading.
    laptop.is_connected = true;
    try fake_bluez.request(laptop.path, "hid/map", "ReadValue");
    try passWithBluez(app, 0);
    try std.testing.expect(std.mem.indexOf(u8, app.dialog.?.box.message, "Sample Laptop") != null);
    try passWithBluez(app, unready_ms);
    _ = hit(app, "c");
    _ = hit(app, "enter");
    inline for (.{ .keyboard, .mouse, .media }) |channel| {
        try fake_bluez.request(laptop.path, "hid/" ++ @tagName(channel), "AcquireNotify");
        try passWithBluez(app, 0);
        fake_bluez.listen(channel);
    }
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqualStrings("Sample Laptop", app.computerName());
    try std.testing.expect(app.computers.saved[0].address.?.is(computers.Address.parse("02:00:00:00:00:01").?));

    // Out of the front, with a key down: it comes up, and the session stays.
    _ = send(app, "key down a");
    app.focused(false);
    app.focused(true);
    try expectLastKeys(&.{ 0, 4, 0 });
    try std.testing.expectEqual(Screen.session, app.screen);
    // A macro is typed when the app ends: the last thing that arrives is a release.
    _ = send(app, "key down b");
    app.close();
    try expectLastKeys(&.{ 5, 0 });
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expect(!bluetooth.isBusy());
}

test "a computer that can't come is said why, and a pairing is taken back in BlueZ" {
    const app = try startOnBluez();
    defer fake_bluez.bus.deinit();
    defer app.out.transport.device.bluetooth.bus.close();
    fake_bluez.is_powered = false;
    _ = app.computers.add(.parse("02:00:00:00:00:01"), "Sample Laptop", .linux);
    for ([_]usize{ 1, 2 }) |line| {
        app.selected = line;
        _ = hit(app, "enter");
        try passWithBluez(app, 0);
        try std.testing.expectEqual(Screen.devices, app.screen);
        try std.testing.expectEqualStrings("Bluetooth is off.", app.notice.?);
        try passWithBluez(app, 500);
        fake_bluez.bus.hangUp();
    }
    _ = hit(app, "d");
    _ = hit(app, "enter");
    try passWithBluez(app, 0);
    try std.testing.expectEqualStrings("Bluetooth is off.", app.notice.?);
    try std.testing.expectEqual(1, app.computers.count);
    try passWithBluez(app, 500);
    fake_bluez.bus.hangUp();
    fake_bluez.is_powered = true;
    fake_bluez.computers[0].is_there = true;
    _ = hit(app, "d");
    _ = hit(app, "enter");
    try std.testing.expectEqualStrings("Forgetting", app.notice.?);
    try passWithBluez(app, 0);
    try std.testing.expectEqualStrings("Forgotten", app.notice.?);
    try std.testing.expectEqual(1, fake_bluez.removed);
    try std.testing.expectEqual(0, app.computers.count);
}

test "the kit tells the app that it left the front, and a held key comes up" {
    // The kit looks for this name. Under another one the computer would keep the key down.
    try std.testing.expect(@hasDecl(Keyboard, "focused"));
    const app = startApp(0);
    connectByUsb(app);
    _ = send(app, "key down a");
    try std.testing.expect(!simulatedOf(app).computer.isIdle());
    app.focused(false);
    try expectIdle(app);
    app.focused(true);
    try std.testing.expectEqual(Screen.session, app.screen);
}

test "media keys go out in order, and only quieter and louder repeat" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "3");
    _ = hit(app, "e");
    _ = hit(app, "d");
    _ = hit(app, "q");
    const order = [_]hid.Media{ .next, .louder, .play_pause };
    for (order, 0..) |media, index| {
        try std.testing.expectEqual(@backingInt(media), simulatedOf(app).recent(5 - index * 2).?.report.consumer.usage);
    }
    const sent = simulatedOf(app).sent;
    _ = send(app, "key down q\nkey repeat q\nkey repeat q\nkey up q");
    try std.testing.expectEqual(sent + 2, simulatedOf(app).sent);
    _ = send(app, "key down s\nkey repeat s\nkey repeat s");
    try std.testing.expectEqual(sent + 8, simulatedOf(app).sent);
    // Modes stops the repeats.
    _ = send(app, "key down ctrl+alt+space\nkey repeat s\nkey repeat s");
    try std.testing.expectEqual(sent + 8, simulatedOf(app).sent);
    try expectIdle(app);
}

test "slides move with keys, and views and the timer send nothing" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "4");
    _ = hit(app, "c");
    _ = hit(app, "b");
    try std.testing.expectEqual(4, simulatedOf(app).sent);
    _ = send(app, "key down v\nkey repeat v\nkey up v");
    try std.testing.expectEqual(@import("slides.zig").View.elapsed, app.session.slides.view);
    _ = hit(app, "t");
    _ = send(app, "tick 480000");
    _ = hit(app, "v");
    _ = hit(app, "x");
    _ = hit(app, "r");
    _ = hit(app, "v");
    try std.testing.expectEqual(4, simulatedOf(app).sent);
    try std.testing.expectEqual(9, app.session.slides.minutes);
    try expectIdle(app);
}

test "browsing macros sends nothing, and Enter sends once" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "x");
    _ = hit(app, "c");
    _ = hit(app, "x");
    _ = hit(app, "z");
    try std.testing.expectEqual(1, app.session.selection[0]);
    try std.testing.expectEqual(1, app.session.selection[1]);
    try std.testing.expectEqual(0, simulatedOf(app).sent);
    // Select All, sent once however long Enter is held.
    _ = send(app, "key down enter\nkey repeat enter\nkey repeat enter\nkey up enter");
    try std.testing.expectEqual(2, simulatedOf(app).sent);
    try std.testing.expectEqual(hid.Modifiers{ .ctrl = true }, keyboardReport(app, 1).modifiers);
    try expectIdle(app);
}

test "Welcome is typed, then Start Show is sent" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "c");
    _ = hit(app, "enter");
    _ = send(app, "tick 1000");
    try std.testing.expectEqual(2 * "Welcome".len, simulatedOf(app).sent);
    try std.testing.expectEqual(null, app.session.typing);
    _ = hit(app, "z");
    _ = hit(app, "enter");
    try std.testing.expectEqual(hid.usage.f1 + 4, keyboardReport(app, 1).keys[0]);
    try expectIdle(app);
}

test "Esc, Modes and a lost connection stop a text, and reconnecting never sends the rest" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "c");
    _ = hit(app, "x");
    _ = hit(app, "enter");
    _ = send(app, "tick 50");
    _ = send(app, "key down esc");
    try std.testing.expectEqual(null, app.session.typing);
    try std.testing.expectEqual(4, simulatedOf(app).sent);
    _ = send(app, "tick 1000\nkey up esc");
    try std.testing.expectEqual(4, simulatedOf(app).sent);
    try std.testing.expectEqual(Screen.session, app.screen);

    _ = hit(app, "enter");
    _ = send(app, "tick 50");
    openMode(app, "5");
    _ = send(app, "tick 1000");
    try std.testing.expectEqual(8, simulatedOf(app).sent);

    _ = hit(app, "enter");
    _ = send(app, "tick 50");
    simulatedOf(app).drop();
    _ = send(app, "tick 25");
    try std.testing.expectEqual(Screen.devices, app.screen);
    const before = simulatedOf(app).sent;
    connectByUsb(app);
    _ = send(app, "tick 2000");
    try std.testing.expectEqual(before, simulatedOf(app).sent);
    try expectIdle(app);
}

test "the macro form saves to the file, and no editing key reaches the computer" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ buffer[0..length], macros.file_name });

    const app = startApp(0);
    app.macros_file = .{ .io = io, .path = path };
    connectByUsb(app);
    openMode(app, "5");
    // Break: Back at 3 becomes Back at 4.
    _ = hit(app, "c");
    _ = hit(app, "x");
    _ = hit(app, "x");
    _ = hit(app, "e");
    _ = hit(app, "tab");
    _ = hit(app, "backspace");
    _ = hit(app, "4");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqual(null, app.editor);
    try std.testing.expectEqualStrings("Back at 4", app.library.get(.text, 2).?.text());
    // A new shortcut: a literal Ctrl+S.
    _ = hit(app, "z");
    _ = hit(app, "n");
    for ("Save") |letter| _ = hit(app, &.{letter});
    _ = hit(app, "tab");
    _ = hit(app, "1");
    _ = hit(app, "s");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqual(4, app.session.selected());
    try std.testing.expectEqual(0, simulatedOf(app).sent);

    var read: [macros.max_file_size]u8 = undefined;
    const saved = macros.Library.parse((try storage.load(io, path, &read)).?);
    try std.testing.expectEqualStrings("Back at 4", saved.get(.text, 2).?.text());
    try std.testing.expectEqualStrings("Save", saved.get(.shortcut, 4).?.name());

    // Sent from the list, it is Ctrl+S on every system.
    app.session.profile = .macos;
    _ = hit(app, "enter");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .ctrl = true }, .keys = .{ 0x16, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
}

test "macros and computers that can't be read stay on the disk, and the screen says so" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var paths: [2][1100]u8 = undefined;
    const app = startApp(0);
    app.macros_file = .{ .io = io, .path = try std.fmt.bufPrint(&paths[0], "{s}/macros", .{buffer[0..length]}) };
    app.computers_file = .{ .io = io, .path = try std.fmt.bufPrint(&paths[1], "{s}/computers", .{buffer[0..length]}) };
    // On a first start there is no file, and the samples show.
    app.load();
    try std.testing.expect(!app.macrosAreUnread() and !app.computersAreUnread() and app.library.count == 8);
    const theme = kit.BuiltInTheme.default.load();
    // Too long to be read whole.
    var long: [macros.max_file_size + 1]u8 = @splat('#');
    for ([_][]const u8{ "macros", "computers" }) |name| try directory.dir.writeFile(io, .{ .sub_path = name, .data = &long });
    app.load();
    try std.testing.expect(app.macrosAreUnread() and app.computersAreUnread() and app.library.count == 0);
    app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    // A new system for the cable, and a new macro. Both count until Keyboard is closed.
    _ = hit(app, "s");
    try std.testing.expectEqual(profiles.Profile.linux.next(), app.computers.usb_profile);
    app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    connectByUsb(app);
    openMode(app, "5");
    app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    _ = hit(app, "n");
    _ = hit(app, "a");
    _ = hit(app, "tab");
    _ = hit(app, "f");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqual(1, app.library.count);
    app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    for ([_][]const u8{ "macros", "computers" }) |name| try std.testing.expectEqual(long.len, (try directory.dir.statFile(io, name, .{})).size);
    // Coming back while it still can't be read loses nothing.
    app.focused(false);
    app.focused(true);
    try std.testing.expectEqual(1, app.library.count);
    // Once they are repaired, Keyboard has them when it comes back, and saves again.
    try directory.dir.writeFile(io, .{ .sub_path = "macros", .data = "text\tHi\tHello\ntext\tBye\tSee you\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "computers", .data = "usb linux\ncomputer macos Laptop\n" });
    app.focused(false);
    app.focused(true);
    try std.testing.expect(!app.macrosAreUnread() and app.library.count == 2);
    app.backToDevices(null);
    app.focused(true);
    try std.testing.expect(!app.computersAreUnread() and app.computers.count == 1);
    app.selected = 0;
    _ = hit(app, "s");
    var text: [256]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "computers", &text), "\ncomputer macos Laptop\n"));
}

test "Esc discards a draft and the saved macro survives" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "c");
    _ = hit(app, "e");
    _ = hit(app, "backspace");
    _ = hit(app, "backspace");
    _ = hit(app, "esc");
    try std.testing.expectEqual(null, app.editor);
    try std.testing.expectEqual(Screen.session, app.screen);
    try std.testing.expectEqualStrings("Welcome", app.library.get(.text, 0).?.name());
    // An empty name can't be saved.
    _ = hit(app, "n");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqualStrings("It needs a name.", app.editor.?.problem.?);
    try std.testing.expectEqual(0, simulatedOf(app).sent);
}

/// Taps each character, as typing on the device does.
fn hitText(app: *Keyboard, text: []const u8) void {
    for (text) |character| _ = hit(app, if (character == ' ') "space" else &.{character});
}

test "the five modes work the same over USB and Bluetooth LE" {
    for ([_]usize{ 0, 1 }) |line| {
        const app = startApp(0);
        app.selected = line;
        _ = hit(app, "enter");
        _ = send(app, "tick 5000");
        try std.testing.expectEqual(Screen.session, app.screen);
        hitText(app, "fxzc");
        try std.testing.expectEqual(8, simulatedOf(app).sent);
        openMode(app, "2");
        _ = send(app, "key down space");
        try std.testing.expect(simulatedOf(app).computer.buttons.left);
        _ = send(app, "key up space");
        openMode(app, "3");
        _ = hit(app, "q");
        try std.testing.expectEqual(@backingInt(hid.Media.play_pause), simulatedOf(app).recent(1).?.report.consumer.usage);
        openMode(app, "4");
        _ = hit(app, "c");
        try std.testing.expectEqual(hid.usage.pgdn, keyboardReport(app, 1).keys[0]);
        openMode(app, "5");
        _ = hit(app, "x");
        _ = hit(app, "enter");
        try std.testing.expectEqual(hid.Modifiers{ .ctrl = true }, keyboardReport(app, 1).modifiers);
        // Every report went to the computer of this session.
        const connection = simulatedOf(app).connection;
        for (0..8) |back| try std.testing.expectEqual(connection, simulatedOf(app).recent(back).?.connection);
        try expectIdle(app);
    }
}

test "a saved phrase is edited with Ctrl+Space, and no key of the form reaches the computer" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "c");
    _ = hit(app, "e");
    _ = hit(app, "tab");
    _ = hit(app, "ctrl+space");
    hitText(app, "nihao");
    // While a word is spelled, Ctrl+S, Tab and Enter are the word's.
    _ = hit(app, "ctrl+s");
    _ = hit(app, "tab");
    try std.testing.expect(app.editor != null);
    try std.testing.expectEqual(@import("editor.zig").Field.value, app.editor.?.field);
    hitText(app, "1");
    _ = hit(app, "ctrl+space");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqual(null, app.editor);
    try std.testing.expectEqualStrings("Welcome\u{4f60}\u{597d}", app.library.get(.text, 0).?.text());

    // Esc drops a word being spelled first, then the draft; the saved phrase survives.
    _ = hit(app, "e");
    _ = hit(app, "tab");
    _ = hit(app, "backspace");
    _ = hit(app, "ctrl+space");
    hitText(app, "ni");
    _ = hit(app, "esc");
    try std.testing.expect(app.editor != null);
    try std.testing.expect(!app.editor.?.text_field.isComposing());
    _ = hit(app, "esc");
    try std.testing.expectEqual(null, app.editor);
    try std.testing.expectEqualStrings("Welcome\u{4f60}\u{597d}", app.library.get(.text, 0).?.text());
    try std.testing.expectEqual(0, simulatedOf(app).sent);

    // Sent from the list, the letters are typed and the characters a US layout lacks skipped. The
    // screen names them before and after, and counts only what the computer got.
    _ = hit(app, "enter");
    _ = send(app, "tick 25");
    try std.testing.expectEqual([2]usize{ 1, 7 }, app.session.typing.?.progress());
    _ = send(app, "tick 1000");
    try std.testing.expectEqual(2 * "Welcome".len, simulatedOf(app).sent);
    try std.testing.expectEqualStrings("Typed 7 of 9, without \u{4f60}\u{597d}.", app.session.status());
}

test "Ctrl+Shift+K is built, saved, reopened the same, and sent as Ctrl on a Mac" {
    const app = startApp(0);
    connectByUsb(app);
    openMode(app, "5");
    _ = hit(app, "n");
    hitText(app, "Cut");
    _ = hit(app, "tab");
    hitText(app, "12K");
    _ = hit(app, "ctrl+s");
    try std.testing.expectEqual(null, app.editor);
    const nth = app.session.selected();
    _ = hit(app, "e");
    const shortcut = app.editor.?.shortcut;
    try std.testing.expectEqual(hid.Modifiers{ .ctrl = true, .shift = true }, shortcut.modifiers);
    try std.testing.expectEqual(profiles.MainKey{ .character = 'k' }, shortcut.key);
    // Esc, Tab and F5 are main keys too, chosen with 5 or with Fn.
    _ = hit(app, "tab");
    for (0..14) |_| _ = hit(app, "5");
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Ctrl+Shift+Tab", app.editor.?.shortcut.label(.linux, &buffer));
    _ = hit(app, "5");
    try std.testing.expectEqualStrings("Ctrl+Shift+Enter", app.editor.?.shortcut.label(.linux, &buffer));
    _ = hit(app, "f5");
    try std.testing.expectEqualStrings("Ctrl+Shift+F5", app.editor.?.shortcut.label(.linux, &buffer));
    // A key typed with Shift records Shift: 1 and 2 take Ctrl and Shift off, Shift+L puts Shift back.
    hitText(app, "12");
    _ = hit(app, "shift+l");
    try std.testing.expectEqualStrings("Shift+L", app.editor.?.shortcut.label(.linux, &buffer));
    _ = hit(app, "esc");
    try std.testing.expectEqual(0, simulatedOf(app).sent);
    // On a Mac the label is the same and the keys are Ctrl and Shift, never Cmd.
    app.session.profile = .macos;
    try std.testing.expectEqual(nth, app.session.selected());
    _ = hit(app, "enter");
    try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .ctrl = true, .shift = true }, .keys = .{ 0x0e, 0, 0, 0, 0, 0 } }, keyboardReport(app, 1));
}

test "only the computer of the session gets input" {
    const app = startApp(0);
    connectByUsb(app);
    _ = hit(app, "a");
    const first = simulatedOf(app).connection;
    _ = hit(app, "esc");
    _ = hit(app, "x");
    _ = hit(app, "enter");
    _ = hit(app, "b");
    try std.testing.expect(simulatedOf(app).connection != first);
    try std.testing.expectEqual(simulatedOf(app).connection, simulatedOf(app).recent(0).?.connection);
    try std.testing.expectEqual(first, simulatedOf(app).recent(2).?.connection);
}

test "the system of a computer changes with S and is kept" {
    const app = startApp(0);
    _ = hit(app, "s");
    try std.testing.expectEqual(profiles.Profile.windows, app.computers.usb_profile);
    _ = hit(app, "x");
    _ = hit(app, "s");
    try std.testing.expectEqual(profiles.Profile.windows, app.computers.usb_profile);
    _ = hit(app, "f");
    _ = hit(app, "s");
    _ = hit(app, "s");
    try std.testing.expectEqual(profiles.Profile.linux, app.computers.usb_profile);
    try std.testing.expectEqual(kit.Action.quit, hit(app, "esc"));
}

/// Whether the screen only browses: nothing it does may reach the computer.
fn isBrowsing(app: *const Keyboard) bool {
    return app.screen != .session or app.editor != null or app.session.modes != null;
}

/// A key with its letter in lower case.
fn lowered(key: keys.Key) keys.Key {
    return if (key == .character) .{ .character = std.ascii.toLower(key.character) } else key;
}

fn isKeyDown(app: *Keyboard, key: keys.Key) bool {
    return app.held_keys.isDown(key);
}

/// What the computer holds must be what the keys of the device hold, in a mode that holds keys.
fn expectRules(app: *Keyboard) !void {
    const computer = simulatedOf(app).computer;
    // Media keys and taps never stay down between events.
    try std.testing.expectEqual(0, computer.consumer);
    const mode: ?sessions.Mode = if (isBrowsing(app)) null else app.session.mode;
    if (mode == .type) {
        var down: usize = 0;
        for (computer.keyboard.keys) |usage| down += @intFromBool(usage != 0);
        try std.testing.expectEqual(app.session.held_count, down);
        for (app.session.held[0..app.session.held_count]) |held| try std.testing.expect(isKeyDown(app, held.key));
    } else try std.testing.expect(computer.keyboard.isEmpty());
    if (mode == .mouse) {
        const state = &app.session.mouse;
        try std.testing.expectEqual(state.buttons(), computer.buttons);
        if (state.drag) |source| switch (source) {
            .space => try std.testing.expect(isKeyDown(app, .{ .named = .space })),
            .enter => try std.testing.expect(isKeyDown(app, .{ .named = .enter })),
            .d => {},
        };
        if (state.right) try std.testing.expect(isKeyDown(app, .{ .named = .backspace }));
    } else try std.testing.expect(computer.buttons.isEmpty());
    if (app.screen == .session and app.session.typing != null) try std.testing.expect(mode == .macros);
}

test "random keys keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x6b6579);
    const random = prng.random();
    const app = startApp(0);
    const characters = "fxzcqweasdrvbtpnemk12345KS!";
    const named = [_]kit.NamedKey{ .enter, .esc, .tab, .space, .backspace, .up, .down, .left, .right, .f5, .play, .quieter, .louder };
    const themes = [_]kit.Theme{ kit.BuiltInTheme.default.load(), kit.BuiltInTheme.orange.load() };
    // Keys that are down on the keyboard of the device, as many as the kit passes on.
    var held: [kit.HeldKeys.capacity]kit.KeyEvent = undefined;
    var held_count: usize = 0;
    var visits: [std.enums.values(sessions.Mode).len]usize = @splat(0);
    var editing: usize = 0;
    var typing: usize = 0;
    for (0..60_000) |step| {
        const sent_before = simulatedOf(app).sent;
        const was_browsing = isBrowsing(app);
        const mode_before = app.session.mode;
        const macros_before = !was_browsing and mode_before == .macros and app.session.typing == null;
        var pressed: ?kit.KeyEvent = null;
        const choice = random.uintLessThan(u32, 100);
        if (choice < 2) {
            simulatedOf(app).drop();
            app.tick(1);
        } else if (choice < 4) {
            app.focused(false);
        } else if (choice < 15) {
            if (app.tickInterval() != null) app.tick(random.uintLessThan(u32, 700));
        } else if (choice < 40 and held_count > 0) {
            // A key comes up, or repeats.
            const index = random.uintLessThan(usize, held_count);
            var event = held[index];
            if (random.boolean()) {
                event.repeat = true;
                pressed = event;
                _ = app.handleKey(event);
            } else {
                event.down = false;
                _ = app.handleKey(event);
                held[index] = held[held_count - 1];
                held_count -= 1;
            }
        } else if (held_count < held.len) {
            var event: kit.KeyEvent = .{ .key = undefined, .down = true };
            const kind = random.uintLessThan(u32, 100);
            if (kind < 10) {
                event = .{ .key = .{ .named = .space }, .down = true, .ctrl = true, .alt = true };
            } else if (kind < 13) {
                event = .{ .key = .{ .named = .esc }, .down = true, .ctrl = true, .alt = true };
            } else if (kind < 16) {
                event = .{ .key = .{ .character = 's' }, .down = true, .ctrl = true };
            } else if (kind < 30) {
                event.key = .{ .character = "12345"[random.uintLessThan(usize, 5)] };
            } else if (kind < 40 or app.screen == .devices) {
                event.key = .{ .named = .enter };
            } else if (kind < 90 and app.session.mode == .macros) {
                // Keys that send and edit macros, so that texts are typed and stopped too.
                const which = random.uintLessThan(usize, 7);
                event.key = if (which < 5) .{ .character = "cenxz"[which] } else .{ .named = .enter };
            } else if (kind < 60) {
                event.key = .{ .named = named[random.uintLessThan(usize, named.len)] };
            } else {
                event.key = .{ .character = characters[random.uintLessThan(usize, characters.len)] };
            }
            // Some keys come with Shift, as Shift+Enter or Shift+1 on the device. The step decides,
            // so that the random keys stay the same; capitals with Shift have tests of their own.
            if (step % 7 == 0 and !(event.key == .character and std.ascii.isAlphabetic(event.key.character))) event.shift = true;
            // A letter with Shift or without is the same key of the device.
            const is_held = for (held[0..held_count]) |other| {
                if (std.meta.eql(lowered(other.key), lowered(event.key))) break true;
            } else false;
            if (!is_held) {
                held[held_count] = event;
                held_count += 1;
                pressed = event;
                _ = app.handleKey(event);
            }
        }
        // Each new connection takes a random time, or none.
        if (app.screen == .devices) simulatedOf(app).delay_ms = random.uintLessThan(u32, 3) * 200;
        if (!isBrowsing(app)) visits[@backingInt(app.session.mode)] += 1;
        if (app.editor != null) editing += 1;
        if (app.session.typing != null) typing += 1;

        // Lists, menus and the form never send.
        if (was_browsing) try std.testing.expectEqual(sent_before, simulatedOf(app).sent);
        // Neither does browsing in Macros.
        if (macros_before) if (pressed) |event| if (event.key == .character and std.mem.indexOfScalar(u8, "fxzc", event.key.character) != null and !event.ctrl)
            try std.testing.expectEqual(sent_before, simulatedOf(app).sent);
        // After a change of mode, nothing is down until a key of the new mode goes down.
        if (!was_browsing and isBrowsing(app)) try expectIdle(app);
        try expectRules(app);
        if (step % 5 == 0) app.render(&test_canvas, .{ .theme = &themes[step / 5 % 2], .status = .{} });
    }
    // The keys reached every part of the app.
    for (visits) |count| try std.testing.expect(count > 200);
    try std.testing.expect(editing > 100 and typing > 10);
}

test "USB asks for the password, and a session starts after it" {
    if (!kit.helper.supported) return error.SkipZigTest;
    // As sudo does: without a password it refuses, until the right one was given.
    const script =
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\if [ "$1" = -S ]; then
        \\  read line; [ "$line" = sample ] && touch ticket && exit 0
        \\  echo 'Sorry, try again.' >&2; exit 1
        \\fi
        \\[ -e ticket ] || exit 1
        \\echo 'ready port 3 4'; read line
        \\
    ;
    var fake: transports.FakeUsb = undefined;
    test_app = .{ .out = .{ .transport = .{ .device = .{ .usb = try fake.init(script), .bluetooth = .{ .io = std.testing.io } } } } };
    defer fake.directory.cleanup();
    const app = &test_app;
    defer app.close();
    const until = struct {
        /// Lets time pass until the prompt is open or closed and sudo has answered.
        fn until(asked: bool) !void {
            for (0..2000) |_| {
                test_app.tick(20);
                if (test_app.password.isOpen() == asked and test_app.password.tickInterval() == null) return;
                try std.testing.io.sleep(.fromMilliseconds(5), .awake);
            }
            return error.TestTimedOut;
        }
    }.until;
    _ = send(app, "key down enter");
    try until(true);
    try std.testing.expectEqual(Screen.usb, app.screen);
    // The Enter from the list gives nothing, and no key of the prompt does anything else.
    _ = send(app, "key repeat enter\nkey up enter\nkey down x\nkey up x\nkey down tab\nkey up tab");
    try std.testing.expectEqual(1, app.password.count);
    test_app.render(&test_canvas, .{ .theme = &kit.BuiltInTheme.default.load(), .status = .{} });
    app.focused(false);
    try std.testing.expectEqual(0, app.password.count);
    try std.testing.expect(std.mem.allEqual(u8, &app.password.typed, 0));
    _ = send(app, "key down esc\nkey up esc");
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqualStrings("Password Needed", app.notice.?);

    _ = send(app, "key down enter\nkey up enter");
    try until(true);
    _ = send(app, "key down x\nkey up x\nkey down enter\nkey up enter");
    try until(true);
    for ("sample") |letter| for ([_]bool{ true, false }) |down| {
        _ = app.handleKey(.{ .key = .{ .character = letter }, .down = down });
    };
    _ = send(app, "key down enter\nkey up enter");
    try until(false);
    for (0..2000) |_| {
        app.tick(250);
        if (app.screen == .session) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    // Leaving takes USB away again.
    _ = send(app, "key down esc\nkey up esc");
    try std.testing.expectEqual(Screen.devices, app.screen);
}

test "every screen renders in both themes" {
    const states = [_]Example{
        .{},
        .{ .screen = .usb },
        .{ .screen = .pairing },
        .{ .screen = .pairing, .asks = true },
        .{ .screen = .pairing, .is_classic = true },
        .{ .screen = .connecting, .saved_computer = "Laptop" },
        .{ .screen = .session, .saved_computer = "Laptop" },
        .{ .screen = .session, .modes_open = true, .mode = .slides },
        .{ .screen = .session, .mode = .mouse },
        .{ .screen = .session, .mode = .media },
        .{ .screen = .session, .mode = .slides, .slides_view = .elapsed, .slides_elapsed_ms = 480_000 },
        .{ .screen = .session, .mode = .slides, .slides_view = .countdown, .slides_elapsed_ms = 660_000 },
        .{ .screen = .session, .mode = .macros },
        .{ .screen = .session, .mode = .macros, .tab = .text },
    };
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        for (states) |state| {
            test_app.showing(state);
            test_app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        }
    }
}

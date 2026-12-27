//! The password prompt: a sheet that asks for the user's password when a step of an app needs
//! root and sudo doesn't give it without one. Every app that needs root uses this one.
//!
//!     password: kit.Password = .{},
//!
//!     self.password.open(io, .{}, "Installing {s} needs your password.", .{title});
//!
//!     if (self.password.isOpen()) {                       // in handleKey: it has every key
//!         if (self.password.handleKey(event) == .cancelled) show(self.password.reason());
//!         return .none;
//!     }
//!     if (self.password.tick(ms) == .allowed) again();    // in tick: run the step again
//!     if (self.password.isOpen()) self.password.show(ui, body);      // in view
//!
//! An app first runs its step with "sudo -n", which never asks. Only when that is refused does it
//! open the prompt. The prompt gives the password to "sudo -S -v", which checks it and runs
//! nothing; then the app runs its step with "sudo -n" again. sudo remembers for some minutes that
//! this app's parent process, or its terminal, gave the password, so the step itself never sees
//! it, and a second step soon after doesn't ask. The device's sudo remembers it for the user, so
//! there it counts for every program.
//!
//! The password goes to sudo's standard input and nowhere else: not to an argument, the
//! environment, a file, the log or the clipboard. The screen shows a dot for each character, until
//! Ctrl+P shows what was typed. The dots come back with Ctrl+P, and whenever the text is
//! overwritten. The switcher keeps no picture of an app that holds a password (see child.zig). The
//! buffer is overwritten once sudo has it, when the user cancels, and when the app
//! calls leave (it goes to the back) or close (it ends). The input method is off: the prompt has
//! its own keys and not a kit.TextField.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const Command = @import("command.zig").Command;
const events = @import("event.zig");
const mono = @import("font.zig").mono;
const HeldKeys = @import("held_keys.zig").HeldKeys;
const isShowKey = @import("text_field.zig").isShowKey;
const themes = @import("theme.zig");
const bindings = @import("ui/bindings.zig");
const ui_module = @import("ui/ui.zig");
const utf8 = @import("utf8.zig");

const Canvas = canvases.Canvas;
const Element = ui_module.Element;
const Hint = @import("widgets.zig").Hint;
const KeyEvent = events.KeyEvent;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Ui = ui_module.Ui;

/// The longest password in bytes. PAM, which checks it for sudo, takes 512 with their end.
pub const max_bytes = 511;
/// Wrong passwords before the prompt gives up, as many as sudo itself allows.
const max_tries = 3;
/// How often to look whether sudo has answered. The point of "Checking" moves as often.
const check_ms = 100;

/// What a sheet over the whole body has inside its padding and the line along its top.
const content_height = ui_module.body_height - ui_module.row_height - 2 * 8 - 1;

/// How sudo answered.
const Answer = enum { allowed, wrong, locked, not_allowed, no_sudo, failed };

fn hasAny(text: []const u8, wanted: []const []const u8) bool {
    for (wanted) |each| if (std.mem.indexOf(u8, text, each) != null) return true;
    return false;
}

/// Reads sudo's answer from its exit code and what it said, which is in English (see check).
fn answerOf(code: u8, said: []const u8) Answer {
    if (code == 0) return .allowed;
    // From env, which found no program of that name.
    if (code == 127) return .no_sudo;
    if (hasAny(said, &.{ "account is locked", "account is temporarily locked" })) return .locked;
    if (hasAny(said, &.{ "not in the sudoers", "may not run sudo", "is not allowed to" })) return .not_allowed;
    if (hasAny(said, &.{ "try again", "incorrect password" })) return .wrong;
    return .failed;
}

/// The name of a user, from the text of /etc/passwd: "name:password:id:...".
fn nameOf(passwd: []const u8, id: u32) ?[]const u8 {
    var lines = std.mem.tokenizeScalar(u8, passwd, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, ':');
        const name = fields.first();
        _ = fields.next();
        if ((std.fmt.parseInt(u32, fields.next() orelse continue, 10) catch continue) == id) return name;
    }
    return null;
}

/// Keeps this process out of core dumps, which are files, while it holds a password.
fn keepOutOfDumps(on: bool) void {
    if (builtin.os.tag != .linux) return;
    _ = std.os.linux.prctl(@backingInt(std.os.linux.PR.SET_DUMPABLE), @intFromBool(!on), 0, 0, 0);
}

/// Text that the prompt keeps, cut between characters where it is too long.
fn Text(comptime size: usize) type {
    return struct {
        bytes: [size]u8 = undefined,
        length: usize = 0,

        fn set(self: *@This(), value: []const u8) void {
            const kept = utf8.cut(value, size);
            @memcpy(self.bytes[0..kept.len], kept);
            self.length = kept.len;
        }

        fn print(self: *@This(), comptime format: []const u8, arguments: anytype) void {
            var out: std.Io.Writer = .fixed(&self.bytes);
            // A text that is too long keeps its start.
            out.print(format, arguments) catch {};
            self.length = utf8.cut(out.buffered(), size).len;
        }

        fn get(self: *const @This()) []const u8 {
            return self.bytes[0..self.length];
        }
    };
}

/// What the field shows: the text itself, or a dot for each of its characters.
const Shown = struct { count: usize, active: bool, text: ?[]const u8 = null };

/// The field, with its cursor. When there is no room for all, a number says how many more
/// characters there are before the last ones.
fn drawField(dots: Shown, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    canvas.fill(rect, theme.background);
    canvas.strokeCorners(rect, 4, if (dots.active) theme.main else theme.disabled);
    const color = if (dots.active) theme.name else theme.text;
    const middle = rect.y + @divTrunc(rect.h, 2);
    var x = rect.x + 8;
    // The cursor needs a cell of its own.
    const room: usize = @intCast(@max(1, @divTrunc(rect.w - 16, mono.advance) - 1));
    var shown = dots.count;
    if (shown > room) {
        shown = room - 5;
        var buffer: [8]u8 = undefined;
        const more = std.fmt.bufPrint(&buffer, "+{d}", .{dots.count - shown}) catch unreachable;
        mono.draw(canvas, x, middle - @divTrunc(mono.cap_height, 2), more, theme.text);
        x += 5 * mono.advance;
    }
    if (dots.text) |text| {
        var start = text.len;
        for (0..shown) |_| start = utf8.previous(text, start);
        mono.draw(canvas, x, middle - @divTrunc(mono.cap_height, 2), text[start..], color);
        x += mono.measure(text[start..]);
    } else for (0..shown) |_| {
        canvas.fill(.{ .x = x + 2, .y = middle - 2, .w = 4, .h = 4 }, color);
        x += mono.advance;
    }
    if (dots.active) canvas.fill(.{ .x = x + 1, .y = middle - @divTrunc(mono.cap_height, 2) - 2, .w = mono.advance - 1, .h = mono.cap_height + 4 }, theme.highlight);
}

/// The hint of that key.
pub fn showHint(is_shown: bool) Hint {
    return .{ .key = "Ctrl+P", .action = if (is_shown) "Hide" else "Show" };
}

pub const Password = struct {
    /// What a key did: the prompt stays open, or the user closed it. reason says why.
    pub const Outcome = enum { pending, cancelled };
    /// What time brought: nothing yet, or sudo took the password and the prompt has closed.
    pub const Progress = enum { pending, allowed };

    pub const Options = struct {
        /// The program that checks the password. The tests put one of their own here.
        sudo: []const u8 = "sudo",
        /// The account that is shown, instead of the one that runs the app. For a picture.
        user: ?[]const u8 = null,
    };

    const Phase = enum {
        closed,
        typing,
        /// sudo has the password and hasn't answered yet.
        checking,
        /// Another password wouldn't help. The prompt says why until it is closed.
        refused,
    };

    const Keys = bindings.Bindings(enum { go_on, close });
    const keys: Keys = .init(.{ .go_on = .press(.enter, "Go On"), .close = .press(.esc, "Cancel") });

    io: std.Io = undefined,
    sudo: []const u8 = "sudo",
    phase: Phase = .closed,
    purpose: Text(120) = .{},
    user: Text(64) = .{},
    /// What was typed, with room for the line end that sudo waits for. All zero but while it is
    /// needed.
    typed: [max_bytes + 1]u8 = @splat(0),
    length: usize = 0,
    /// The dots, which stay while sudo checks what is no longer in typed.
    count: usize = 0,
    tries: u8 = 0,
    /// Ctrl+P shows the text instead of the dots.
    is_shown: bool = false,
    /// What went wrong, under the field.
    problem: Text(80) = .{},
    /// The same in a few words, for the app once the prompt has closed.
    short: []const u8 = "",
    command: ?Command = null,
    said: [2048]u8 = undefined,
    said_length: usize = 0,
    checked_ms: u32 = 0,
    /// Only a key pressed while the prompt is open counts, so the Enter that led here gives
    /// nothing.
    held: HeldKeys = .{},

    /// Overwrites what was typed.
    fn wipe(self: *Password) void {
        std.crypto.secureZero(u8, &self.typed);
        self.length = 0;
        self.is_shown = false;
        keepOutOfDumps(false);
    }

    fn findUser(self: *Password) void {
        self.user.length = 0;
        if (builtin.os.tag != .linux) return;
        // sudo asks for the password of the user who started the app.
        const id = std.os.linux.getuid();
        var buffer: [16 * 1024]u8 = undefined;
        const passwd = std.Io.Dir.cwd().readFile(self.io, "/etc/passwd", &buffer) catch "";
        if (nameOf(passwd, id)) |name| self.user.set(name) else self.user.print("user {d}", .{id});
    }

    /// Asks for the password. The text says what is about to happen, such as "Installing Dice
    /// needs your password.", and is copied. The names in options must last while it is open.
    pub fn open(self: *Password, io: std.Io, options: Options, comptime purpose: []const u8, arguments: anytype) void {
        self.close();
        self.* = .{ .io = io, .sudo = options.sudo, .phase = .typing, .short = "Password Needed" };
        self.purpose.print(purpose, arguments);
        if (options.user) |name| self.user.set(name) else self.findUser();
    }

    pub fn isOpen(self: *const Password) bool {
        return self.phase != .closed;
    }

    /// Whether a password was given to sudo, which hasn't answered yet.
    pub fn isChecking(self: *const Password) bool {
        return self.phase == .checking;
    }

    /// Why the step has no root, in a few words, after the prompt was cancelled.
    pub fn reason(self: *const Password) []const u8 {
        return self.short;
    }

    /// Whether the user closed the prompt without a password, rather than sudo refusing it.
    pub fn wasLeft(self: *const Password) bool {
        return self.tries == 0;
    }

    /// Closes the prompt and overwrites what was typed: when the app ends, or no longer needs
    /// the password. Doing it twice is harmless.
    pub fn close(self: *Password) void {
        if (self.command) |*command| command.stop();
        self.command = null;
        self.wipe();
        self.count = 0;
        self.phase = .closed;
    }

    /// The app leaves the front: what was typed so far is gone, and the prompt stays.
    pub fn leave(self: *Password) void {
        self.held.forget();
        if (self.phase != .typing or self.count == 0) return;
        self.wipe();
        self.count = 0;
        self.problem.set("Type it again.");
    }

    fn refuse(self: *Password, short: []const u8, comptime problem: []const u8, arguments: anytype) void {
        self.phase = .refused;
        self.short = short;
        self.problem.print(problem, arguments);
    }

    /// Adds text to what was typed, whole or not at all.
    fn put(self: *Password, value: []const u8) void {
        self.problem.length = 0;
        if (value.len > max_bytes - self.length) return self.problem.set("No more fits here.");
        if (self.length == 0) keepOutOfDumps(true);
        @memcpy(self.typed[self.length..][0..value.len], value);
        self.length += value.len;
        self.count = std.unicode.utf8CountCodepoints(self.typed[0..self.length]) catch self.length;
    }

    fn removeLast(self: *Password) void {
        if (self.length == 0) return;
        const start = utf8.previous(self.typed[0..self.length], self.length);
        std.crypto.secureZero(u8, self.typed[start..self.length]);
        self.length = start;
        self.count -= 1;
        self.problem.length = 0;
    }

    /// Gives the password to sudo, which only checks it: -S reads it from the standard input,
    /// the prompt is empty, and -v runs nothing.
    fn check(self: *Password) void {
        defer self.wipe();
        self.problem.length = 0;
        self.said_length = 0;
        self.checked_ms = 0;
        // With LC_ALL=C sudo answers in the words that answerOf knows.
        self.command = Command.start(self.io, &.{ "env", "LC_ALL=C", self.sudo, "-S", "-p", "", "-v" }, .{ .input = true, .output = false, .errors = true }) catch |err| {
            std.log.info("can't start sudo: {t}", .{err});
            return self.refuse("sudo Didn't Start", "sudo can't be started.", .{});
        };
        self.typed[self.length] = '\n';
        // One that has ended already reads nothing, and its answer says why.
        self.command.?.write(self.typed[0 .. self.length + 1]) catch {};
        // The end of the input, so that sudo doesn't wait for a second try.
        self.command.?.closeInput();
        self.phase = .checking;
    }

    fn countWrong(self: *Password) void {
        self.tries += 1;
        const left = max_tries - self.tries;
        if (left == 0) return self.refuse("Too Many Tries", "Too many wrong passwords.", .{});
        self.problem.print("Wrong password. {d} {s} left.", .{ left, if (left == 1) "try" else "tries" });
    }

    fn finish(self: *Password, code: u8) Progress {
        const said = self.said[0..self.said_length];
        const answer = answerOf(code, said);
        std.log.info("sudo: {t}, exit code {d}", .{ answer, code });
        self.phase = .typing;
        self.count = 0;
        switch (answer) {
            .allowed => {
                self.close();
                return .allowed;
            },
            .wrong => self.countWrong(),
            .locked => self.refuse("Too Many Tries", "Too many wrong passwords. The account is locked for a while.", .{}),
            .not_allowed => self.refuse("No Right to Use sudo", "This user may not use sudo.", .{}),
            .no_sudo => self.refuse("No sudo Here", "This system has no sudo.", .{}),
            .failed => {
                // Something else, such as a broken sudoers file. It says what in its first line.
                const line = said[0 .. std.mem.indexOfScalar(u8, said, '\n') orelse said.len];
                self.refuse("sudo Doesn't Work", "{s}", .{if (line.len > 0) line else "sudo couldn't check the password."});
            },
        }
        // Not left by the user, also when sudo refused the first password.
        if (self.phase == .refused) self.tries = @max(self.tries, 1);
        return .pending;
    }

    /// As with some of a password typed, as dots or shown, for a picture.
    pub fn showTyped(self: *Password, is_shown: bool) void {
        self.put("sample-1");
        self.is_shown = is_shown;
    }

    /// As after a wrong password, for a picture.
    pub fn showWrong(self: *Password) void {
        self.countWrong();
    }

    /// Takes every key while the prompt is open.
    pub fn handleKey(self: *Password, event: KeyEvent) Outcome {
        const own = self.held.filter(event) orelse return .pending;
        if (keys.match(own)) |pressed| switch (pressed) {
            .close => {
                self.close();
                return .cancelled;
            },
            .go_on => if (self.phase == .typing and self.length > 0) self.check(),
        };
        if (self.phase != .typing or !own.down) return .pending;
        if (isShowKey(own)) self.is_shown = !self.is_shown;
        if (own.ctrl or own.alt) return .pending;
        switch (own.key) {
            .character => |character| if (character >= ' ' and character <= '~') self.put(&.{character}),
            .named => |named| switch (named) {
                .space => self.put(" "),
                .backspace => self.removeLast(),
                else => {},
            },
        }
        return .pending;
    }

    /// The prompt needs time only while sudo checks.
    pub fn tickInterval(self: *const Password) ?u32 {
        return if (self.phase == .checking) check_ms else null;
    }

    /// Looks whether sudo has answered, without waiting. sudo itself waits about two seconds
    /// after a wrong password.
    pub fn tick(self: *Password, elapsed_ms: u32) Progress {
        self.checked_ms +%= elapsed_ms;
        const command = if (self.command) |*running| running else return .pending;
        while (true) {
            // The end of a long answer is dropped: the first lines say it.
            var spill: [256]u8 = undefined;
            const room = if (self.said_length < self.said.len) self.said[self.said_length..] else &spill;
            const count = command.readErrors(room) catch break;
            if (count == 0) return .pending;
            if (room.ptr != &spill) self.said_length += count;
        }
        // Esc still works while sudo has said all and hasn't ended.
        const code = command.ended() orelse return .pending;
        self.command = null;
        return self.finish(code);
    }

    /// The hints while the prompt is open.
    pub fn hints(self: *const Password) bindings.Hints {
        const stop: Hint = .{ .key = "Esc", .action = if (self.phase == .refused) "Close" else "Cancel" };
        if (self.phase != .typing) return .of(&.{stop});
        const show_text = showHint(self.is_shown);
        return if (self.length == 0) .of(&.{ show_text, stop }) else .of(&.{ .{ .key = "Ent", .action = "Go On" }, show_text, stop });
    }

    /// What the sheet holds: what is about to happen, the account, the field, and what went
    /// wrong. A view that returns a Screen gives it as its sheet. It takes all the room that a
    /// sheet has over the whole body, so that it never cuts a line behind it in half.
    pub fn content(self: *const Password, ui: *Ui) *Element {
        const note = switch (self.phase) {
            .checking => ui.print("Checking{s}", .{"..."[0 .. self.checked_ms / 400 % 4]}),
            else => ui.keepBytes(self.problem.get()),
        };
        return ui.column().gap(.small).children(.{
            ui.text(ui.keepBytes(self.purpose.get())).wrap(),
            if (self.user.length > 0) ui.pair("Account", ui.keepBytes(self.user.get()), .{}) else null,
            if (self.phase == .refused) null else ui.paint(Shown{ .count = self.count, .active = self.phase == .typing, .text = if (self.is_shown) self.typed[0..self.length] else null }, drawField).height(ui_module.field_height).fillWidth(),
            // Its line stays, so that the sheet keeps its height.
            if (self.phase == .refused) ui.text(note).wrap().color(.highlight) else ui.text(note).height(mono.lineHeight()).color(if (self.phase == .checking) .text else .highlight),
        }).height(content_height);
    }

    /// Shows the prompt over the bottom of an element, with its hints. The app gives no hints
    /// of its own then.
    pub fn show(self: *const Password, ui: *Ui, over: *const Element) void {
        ui.addHints(self.hints());
        ui.sheet(over, self.content(ui));
    }
};

const testing = std.testing;

/// What the stand-in for sudo takes as the password: spaces and letters beyond ASCII.
const right = "two words Müß 你好";

/// A script that stands in for sudo. It notes its arguments, its environment and the line it
/// read, and answers as sudo 1.9 does.
const FakeSudo = struct {
    directory: testing.TmpDir,
    path: [1024]u8 = undefined,
    length: usize = 0,

    const checks = "IFS= read -r line; printf '%s' \"$line\" > line; if [ \"$line\" = '" ++ right ++ "' ]; then exit 0; fi; " ++ says_wrong;
    // Like sudo, it waits for a second try until its input ends.
    const says_wrong = "printf 'Sorry, try again.\\n' >&2; cat > /dev/null; printf '\\nsudo: no password was provided\\nsudo: 1 incorrect password attempt\\n' >&2; exit 1";

    fn init(self: *FakeSudo, script: []const u8) !void {
        self.* = .{ .directory = testing.tmpDir(.{}) };
        var buffer: [2048]u8 = undefined;
        const text = try std.fmt.bufPrint(&buffer, "#!/bin/sh\ncd \"$(dirname \"$0\")\"\nprintf '%s|' \"$@\" > arguments\nenv > environment\n{s}\n", .{script});
        try self.directory.dir.writeFile(testing.io, .{ .sub_path = "sudo", .data = text, .flags = .{ .permissions = .fromMode(0o755) } });
        self.length = try self.directory.dir.realPathFile(testing.io, "sudo", &self.path);
    }

    fn open(self: *const FakeSudo, prompt: *Password) void {
        prompt.open(testing.io, .{ .sudo = self.path[0..self.length], .user = "sample" }, "Installing {s} needs your password.", .{"Pocket Dice"});
    }

    fn read(self: *FakeSudo, name: []const u8, buffer: []u8) []const u8 {
        return self.directory.dir.readFile(testing.io, name, buffer) catch "";
    }
};

const supported = builtin.os.tag != .windows;
var test_canvases: [2]Canvas = .{ .{}, .{} };
var fake: FakeSudo = undefined;

fn press(prompt: *Password, named: events.NamedKey) Password.Outcome {
    defer _ = prompt.handleKey(.{ .key = .{ .named = named }, .down = false });
    return prompt.handleKey(.{ .key = .{ .named = named }, .down = true });
}

fn typeText(prompt: *Password, text: []const u8) void {
    for (text) |character| for ([_]bool{ true, false }) |down| {
        _ = prompt.handleKey(.{ .key = if (character == ' ') .{ .named = .space } else .{ .character = character }, .down = down });
    };
}

fn expectWiped(prompt: *const Password) !void {
    try testing.expect(std.mem.allEqual(u8, &prompt.typed, 0));
    try testing.expectEqual(0, prompt.length);
}

/// Lets time pass until sudo has answered.
fn answered(prompt: *Password) !Password.Progress {
    for (0..2000) |_| {
        if (prompt.tick(5) == .allowed) return .allowed;
        if (prompt.phase != .checking) return .pending;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestTimedOut;
}

fn draw(prompt: *const Password, canvas: *Canvas, name: themes.BuiltIn) void {
    const theme = name.load();
    canvas.clear(theme.background);
    var ui: Ui = .begin(canvas, .{ .theme = &theme, .status = .{} });
    const list = ui.column().grow();
    ui.add(list);
    prompt.show(&ui, list);
    ui.end();
}

test "the right password goes to sudo's input only, and is overwritten at once" {
    if (!supported) return error.SkipZigTest;
    try fake.init(FakeSudo.checks);
    defer fake.directory.cleanup();
    var prompt: Password = .{};
    fake.open(&prompt);
    defer prompt.close();
    // The keyboard gives ASCII only; the other letters come in the way that keys do.
    typeText(&prompt, "two words ");
    prompt.put("Mü");
    prompt.put("ß 你好");
    try testing.expectEqual(16, prompt.count);
    try testing.expectEqual(Password.Outcome.pending, press(&prompt, .enter));
    try expectWiped(&prompt);
    try testing.expectEqual(16, prompt.count);
    try testing.expectEqual(check_ms, prompt.tickInterval().?);
    try testing.expectEqual(Password.Progress.allowed, try answered(&prompt));
    try testing.expect(!prompt.isOpen());
    try testing.expectEqual(null, prompt.tickInterval());
    var buffer: [16 * 1024]u8 = undefined;
    try testing.expectEqualStrings(right, fake.read("line", &buffer));
    try testing.expectEqualStrings("-S|-p||-v|", fake.read("arguments", &buffer));
    const environment = fake.read("environment", &buffer);
    try testing.expect(std.mem.indexOf(u8, environment, "LC_ALL=C\n") != null);
    try testing.expect(std.mem.indexOf(u8, environment, "words") == null);
}

test "a wrong password can be typed again, and the third wrong one is the last" {
    if (!supported) return error.SkipZigTest;
    try fake.init(FakeSudo.checks);
    defer fake.directory.cleanup();
    var prompt: Password = .{};
    fake.open(&prompt);
    typeText(&prompt, "wrong");
    _ = press(&prompt, .enter);
    // A second Enter meanwhile starts nothing.
    _ = press(&prompt, .enter);
    typeText(&prompt, "more");
    try expectWiped(&prompt);
    try testing.expectEqual(Password.Progress.pending, try answered(&prompt));
    try testing.expectEqualStrings("Wrong password. 2 tries left.", prompt.problem.get());
    try testing.expectEqual(0, prompt.count);
    prompt.put(right);
    try testing.expectEqualStrings("", prompt.problem.get());
    _ = press(&prompt, .enter);
    try testing.expectEqual(Password.Progress.allowed, try answered(&prompt));

    fake.open(&prompt);
    for ([_][]const u8{ "Wrong password. 2 tries left.", "Wrong password. 1 try left.", "Too many wrong passwords." }) |says| {
        typeText(&prompt, "wrong");
        _ = press(&prompt, .enter);
        try testing.expectEqual(Password.Progress.pending, try answered(&prompt));
        try testing.expectEqualStrings(says, prompt.problem.get());
    }
    // It takes no more, and only closes.
    typeText(&prompt, "more");
    try expectWiped(&prompt);
    draw(&prompt, &test_canvases[0], .default);
    try testing.expectEqual(1, prompt.hints().slice().len);
    try testing.expectEqual(Password.Outcome.cancelled, press(&prompt, .esc));
    try testing.expectEqualStrings("Too Many Tries", prompt.reason());
    try testing.expect(!prompt.wasLeft());
}

test "what sudo refuses is told apart" {
    if (!supported) return error.SkipZigTest;
    for ([_][2][]const u8{
        .{ "read line; echo 'other is not in the sudoers file.' >&2; exit 1", "This user may not use sudo." },
        .{ "read line; echo 'Sorry, user other may not run sudo on sample.' >&2; exit 1", "This user may not use sudo." },
        .{ "read line; printf 'The account is locked due to 3 failed logins.\\nSorry, try again.\\n' >&2; exit 1", "Too many wrong passwords. The account is locked for a while." },
        .{ "echo '/etc/sudoers:3:1: syntax error' >&2; exit 1", "/etc/sudoers:3:1: syntax error" },
        .{ "exit 1", "sudo couldn't check the password." },
        .{ FakeSudo.says_wrong, "Wrong password. 2 tries left." },
    }) |case| {
        try fake.init(case[0]);
        defer fake.directory.cleanup();
        var prompt: Password = .{};
        fake.open(&prompt);
        defer prompt.close();
        typeText(&prompt, "some");
        _ = press(&prompt, .enter);
        try testing.expectEqual(Password.Progress.pending, try answered(&prompt));
        try testing.expectEqualStrings(case[1], prompt.problem.get());
        try testing.expect(prompt.isOpen() and !prompt.wasLeft());
        try expectWiped(&prompt);
    }
    var prompt: Password = .{};
    prompt.open(testing.io, .{ .sudo = "qubix-no-such-sudo" }, "This needs your password.", .{});
    defer prompt.close();
    typeText(&prompt, "some");
    _ = press(&prompt, .enter);
    try testing.expectEqual(Password.Progress.pending, try answered(&prompt));
    try testing.expectEqualStrings("This system has no sudo.", prompt.problem.get());
}

test "cancelling, leaving the front and closing overwrite what was typed" {
    if (!supported) return error.SkipZigTest;
    try fake.init("read line; touch started; sleep 5");
    defer fake.directory.cleanup();
    var prompt: Password = .{};
    fake.open(&prompt);
    typeText(&prompt, "some");
    try testing.expectEqual(Password.Outcome.cancelled, press(&prompt, .esc));
    try expectWiped(&prompt);
    try testing.expectEqualStrings("Password Needed", prompt.reason());
    try testing.expect(prompt.wasLeft());

    fake.open(&prompt);
    typeText(&prompt, "some");
    _ = press(&prompt, .backspace);
    try testing.expect(std.mem.allEqual(u8, prompt.typed[3..], 0));
    prompt.leave();
    try expectWiped(&prompt);
    try testing.expect(prompt.isOpen());
    try testing.expectEqualStrings("Type it again.", prompt.problem.get());
    typeText(&prompt, "some");
    prompt.close();
    try expectWiped(&prompt);

    // The app ends while sudo waits: the check is stopped, and nobody waits for it.
    fake.open(&prompt);
    typeText(&prompt, "some");
    _ = press(&prompt, .enter);
    for (0..2000) |_| {
        try testing.expectEqual(Password.Progress.pending, prompt.tick(5));
        if (fake.directory.dir.access(testing.io, "started", .{})) |_| break else |_| try testing.io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    const start = std.Io.Clock.awake.now(testing.io).toMilliseconds();
    prompt.close();
    try testing.expect(std.Io.Clock.awake.now(testing.io).toMilliseconds() - start < 3000);
    try expectWiped(&prompt);
    try testing.expectEqual(null, prompt.command);
}

test "sudo that has said all and doesn't end holds up neither a frame nor the end of the app" {
    if (!supported) return error.SkipZigTest;
    try fake.init("read line; exec 2>&-; touch started; exec sleep 9");
    defer fake.directory.cleanup();
    var prompt: Password = .{};
    fake.open(&prompt);
    typeText(&prompt, "some");
    _ = press(&prompt, .enter);
    const start = std.Io.Clock.awake.now(testing.io).toMilliseconds();
    for (0..2000) |_| {
        try testing.expectEqual(Password.Progress.pending, prompt.tick(5));
        if (fake.directory.dir.access(testing.io, "started", .{})) |_| break else |_| try testing.io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    for (0..10) |_| {
        try testing.expectEqual(Password.Progress.pending, prompt.tick(5));
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try testing.expect(prompt.isChecking());
    try testing.expectEqual(Password.Outcome.cancelled, press(&prompt, .esc));
    try testing.expect(std.Io.Clock.awake.now(testing.io).toMilliseconds() - start < 5000);
}

test "a password as long as PAM takes goes through whole, and a longer one doesn't fit" {
    if (!supported) return error.SkipZigTest;
    try fake.init("IFS= read -r line; printf '%s' \"$line\" > line");
    defer fake.directory.cleanup();
    var prompt: Password = .{};
    fake.open(&prompt);
    defer prompt.close();
    const long: [max_bytes]u8 = @splat('x');
    typeText(&prompt, &long);
    try testing.expectEqual(max_bytes, prompt.count);
    // The end shows where there is no room for all.
    _ = prompt.handleKey(.{ .key = .{ .character = 'p' }, .down = true, .ctrl = true });
    draw(&prompt, &test_canvases[1], .default);
    typeText(&prompt, "y");
    try testing.expectEqual(max_bytes, prompt.count);
    try testing.expectEqualStrings("No more fits here.", prompt.problem.get());
    draw(&prompt, &test_canvases[0], .default);
    _ = press(&prompt, .enter);
    try testing.expectEqual(Password.Progress.allowed, try answered(&prompt));
    var buffer: [1024]u8 = undefined;
    try testing.expectEqualStrings(&long, fake.read("line", &buffer));
}

test "the frame shows how many characters were typed, and which only after Ctrl+P" {
    // Pinyin and paste are off here, so those keys type nothing.
    var prompts: [2]Password = .{ .{}, .{} };
    for (&prompts, [_][]const u8{ "nihao 1", "M@x{0};" }) |*prompt, text| {
        prompt.open(testing.io, .{ .user = "sample" }, "Keyboard over USB needs your password.", .{});
        _ = prompt.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
        _ = prompt.handleKey(.{ .key = .{ .character = 'v' }, .down = true, .ctrl = true });
        try testing.expectEqual(0, prompt.count);
        typeText(prompt, text);
        try testing.expectEqual(7, prompt.count);
    }
    defer for (&prompts) |*prompt| prompt.close();
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        for (&prompts, &test_canvases) |*prompt, *canvas| draw(prompt, canvas, name);
        for (test_canvases[0].pixels, test_canvases[1].pixels) |a, b| try testing.expectEqual(a, b);
    }
    // Ctrl+P shows them, and hides them again.
    const show_key: KeyEvent = .{ .key = .{ .character = 'p' }, .down = true, .ctrl = true };
    const release: KeyEvent = .{ .key = .{ .character = 'p' }, .down = false, .ctrl = true };
    for (0..2) |round| {
        for (&prompts, &test_canvases) |*prompt, *canvas| {
            _ = prompt.handleKey(show_key);
            _ = prompt.handleKey(release);
            draw(prompt, canvas, .orange);
        }
        try testing.expectEqual(round == 1, std.mem.eql(u8, std.mem.asBytes(&test_canvases[0].pixels), std.mem.asBytes(&test_canvases[1].pixels)));
        try testing.expectEqual(7, prompts[1].count);
        try testing.expectEqualStrings(if (round == 0) "Hide" else "Show", prompts[1].hints().slice()[1].action);
    }
    // Leaving the app hides them too.
    _ = prompts[0].handleKey(show_key);
    prompts[0].leave();
    try testing.expect(!prompts[0].is_shown);
    typeText(&prompts[1], "x");
    draw(&prompts[1], &test_canvases[1], .orange);
    try testing.expect(!std.mem.eql(u8, std.mem.asBytes(&test_canvases[0].pixels), std.mem.asBytes(&test_canvases[1].pixels)));
}

test "the Enter that opened the prompt, and an Enter with nothing typed, do nothing" {
    var prompt: Password = .{};
    prompt.open(testing.io, .{ .sudo = "qubix-no-such-sudo" }, "This needs your password.", .{});
    defer prompt.close();
    _ = prompt.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    _ = prompt.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    _ = press(&prompt, .enter);
    try testing.expect(prompt.phase == .typing and prompt.command == null);
    try testing.expectEqual(2, prompt.hints().slice().len);
    typeText(&prompt, "a");
    try testing.expectEqual(3, prompt.hints().slice().len);
}

test "the account is found by its id" {
    const passwd = "root:x:0:0:root:/root:/bin/bash\nbroken\nsample:x:1000:1000:,,,:/home/sample:/bin/bash\n";
    try testing.expectEqualStrings("sample", nameOf(passwd, 1000).?);
    try testing.expectEqual(null, nameOf(passwd, 1001));
}

//! The Infrared screen: six buttons of a remote per page. Tab switches remotes, N turns the
//! page, Enter sends the selected command, L learns one from the original remote, R renames
//! the button and its remote, and M opens the menu that adds, clears and deletes. A made-up code of the
//! examples is sent only after a question.

const std = @import("std");
const kit = @import("kit");
const nec = @import("nec.zig");
const remotes = @import("remotes.zig");
const timings = @import("timings.zig");
const lirc = @import("lirc.zig");
const ports = @import("port.zig");
const Command = @import("command.zig").Command;

pub const Port = ports.Port;
pub const Simulated = ports.Simulated;
pub const Remotes = remotes.Remotes;
pub const sample_remotes = remotes.sample;
/// Recorded presses that the simulated receiver plays, for the tests and the pictures.
pub const sample_capture = @embedFile("remote.ir");

const columns = 3;
const rows = 2;
const per_page = remotes.per_page;
/// What the rename screen says under the two names.
const rename_rules = "A button's label is one word. Enter saves both names, and Esc keeps the old ones.";
/// How often the receiver is read while learning.
const listen_ms = 20;
/// A held button stops sending after this long, in case its release never arrives.
const max_hold_us = 30_000_000;

pub const Mode = enum {
    browse,
    /// Waiting for the original remote.
    listening,
    /// A command arrived. Enter saves it.
    captured,
    /// Changing the names of the selected button and its remote.
    renaming,
    /// The menu of M: adding remotes and pages, clearing a button, deleting.
    editing,
    /// The question before a button is cleared, or a page or a remote deleted.
    confirming,
    /// The question before the first code of an example is sent.
    allowing,
};

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "infrared-back";
/// The remotes and the button that the example is about, among the examples of remotes.zig.
const example_first = "Sound";
const example_second = "TV";
const example_button = "Back";

const Message = enum { none, sent, saved, not_saved, renamed, rename_not_saved, edited, edit_not_saved, refused, no_transmitter, no_receiver, send_failed, file_error, only_start, read_again, kept_both };

/// The items of the menu, in their order.
pub const MenuItem = enum {
    new_remote,
    new_page,
    clear_button,
    delete_page,
    delete_remote,

    fn label(self: MenuItem) []const u8 {
        return switch (self) {
            .new_remote => "New Remote",
            .new_page => "New Page",
            .clear_button => "Clear Button",
            .delete_page => "Delete Page",
            .delete_remote => "Delete Remote",
        };
    }
};

const menu_labels = labels: {
    var all: [std.enums.values(MenuItem).len][]const u8 = undefined;
    for (std.enums.values(MenuItem), &all) |item, *text| text.* = item.label();
    break :labels all;
};

/// The two names being changed, and the field that has the keys: the button's label first.
const Renaming = struct {
    label: kit.TextField = .init(remotes.max_label),
    name: kit.TextField = .init(remotes.max_name),
    field: kit.TabsState = .{ .vertical = true, .wrap = false },
    /// Why Enter didn't save, until the next change.
    problem: ?[]const u8 = null,

    fn focused(self: *const Renaming) *const kit.TextField {
        return if (self.field.selected == 0) &self.label else &self.name;
    }

    fn focusedField(self: *Renaming) *kit.TextField {
        return if (self.field.selected == 0) &self.label else &self.name;
    }
};

const Direction = enum { up, down, left, right };

/// The device has no separate arrow keys: they are printed on F, X, Z and C.
fn directionOf(event: kit.KeyEvent) ?Direction {
    return switch (event.key) {
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            else => null,
        },
        .character => |character| switch (character) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
            else => null,
        },
    };
}

fn isLetter(event: kit.KeyEvent, wanted: u8) bool {
    return event.key == .character and std.ascii.toLower(event.key.character) == wanted;
}

/// A button as a tile: its label, and below it what it holds, in the middle. The kit marks
/// the selected one as it marks a tile of Home.
fn buttonTile(ui: *kit.Ui, label: []const u8, detail: []const u8, is_selected: bool) *kit.ui.Element {
    // The two lines 18 pixels apart, so that a label and its detail read as one.
    const line_gap = 18 - kit.mono.lineHeight();
    const tile = ui.column().grow().fillHeight().alignment(.center).justify(.center).gap(.px(line_gap))
        .children(.{ ui.text(label), ui.text(detail).color(ui.selectedRole(is_selected, .text)) });
    return ui.selectableTile(tile, is_selected);
}

// For the pictures of the documents.
var example_port: Simulated = .{};

/// The longest file of remotes that is read, twice what the most remotes need. One byte more tells that there is more.
const longest_file = 1 << 20;
// Too large to read or write on the stack: the remotes' file, and the remotes in it.
var file_text: [longest_file + 1]u8 = undefined;
var file_remotes: Remotes = .{};

fn fingerprint(text: []const u8) u64 {
    return std.hash.Wyhash.hash(0, text);
}

/// The whole file, or null when there is none.
fn readFile(io: std.Io, path: []const u8) !?[]const u8 {
    const text = kit.paths.readFile(io, .cwd(), path, &file_text) catch |err| return if (err == error.FileNotFound) null else err;
    return if (text.len > longest_file) error.FileTooBig else text;
}

/// Writes a text beside a file, under the first free name such as infrared-2.conf, and gives that name.
fn writeBeside(io: std.Io, path: []const u8, text: []const u8, buffer: []u8) ![]const u8 {
    const dir = std.Io.Dir.cwd();
    const end = std.fs.path.extension(path);
    const permissions = (try dir.statFile(io, path, .{})).permissions;
    for (2..100) |number| {
        const beside = try std.fmt.bufPrint(buffer, "{s}-{d}{s}", .{ path[0 .. path.len - end.len], number, end });
        const copy = dir.createFile(io, beside, .{ .exclusive = true, .permissions = permissions }) catch |err| if (err == error.PathAlreadyExists) continue else return err;
        errdefer dir.deleteFile(io, beside) catch {};
        defer copy.close(io);
        try copy.writeStreamingAll(io, text);
        return std.fs.path.basename(beside);
    }
    return error.NoFreeName;
}

const Hold = struct {
    command: Command,
    elapsed_us: u64 = 0,
    next_us: u64,
};

pub const Infrared = struct {
    io: std.Io,
    port: Port = .none,
    /// What to do without a transmitter or a receiver, when that is known.
    transmitter_problem: ?[]const u8 = null,
    receiver_problem: ?[]const u8 = null,
    remotes: Remotes = .{},
    /// Where the remotes are kept. Null keeps changes in memory.
    path: ?[]const u8 = null,
    /// The file has a mistake or can't be read. It is left alone, and changes stay in memory.
    is_left_alone: bool = false,
    /// The file as it was read or written last. Another one is somebody's change.
    known: ?u64 = null,
    /// Something here isn't in the file.
    is_unsaved: bool = false,
    /// Where a change is that didn't go into a file that somebody had changed.
    beside: kit.Text(96) = .{},
    remote: usize = 0,
    /// The page shown of each remote.
    pages: [remotes.max_remotes]usize = @splat(0),
    /// The selected button on the page, 0 to 5. It stays when the page or remote changes.
    slot: usize = 0,
    mode: Mode = .browse,
    renaming: Renaming = .{},
    assembler: timings.Assembler = .{},
    captured: ?Command = null,
    hold: ?Hold = null,
    message: Message = .none,
    /// What was sent last, and the repeat codes after it.
    sent: [24]u8 = undefined,
    sent_len: usize = 0,
    repeats: usize = 0,
    /// The line of the file with a mistake.
    file_line: usize = 0,
    menu: kit.TabsState = .{ .vertical = true, .wrap = false },
    /// The question before a deletion, while confirming. Cancel starts selected, so that a quick
    /// Enter deletes nothing.
    question: kit.Confirmation = undefined,
    /// The user has said yes to sending the made-up codes of the examples. It holds until the app ends.
    may_send_examples: bool = false,
    /// The question's text, with the page and the remote: the question shows it from here.
    question_text: [64]u8 = undefined,
    /// What the last item of the menu did, or why it didn't.
    edit_note: []const u8 = "",
    /// The first remote of the tour's example was shown.
    has_seen_first: bool = false,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    fn current(self: *Infrared) *remotes.Remote {
        return self.remotes.remote(self.remote);
    }

    fn page(self: *const Infrared) usize {
        return self.pages[self.remote];
    }

    pub fn selected(self: *Infrared) *remotes.Button {
        return &self.current().buttons[self.page() * per_page + self.slot];
    }

    /// Takes the remotes from the file. One with a mistake is left alone, the screen names the line, and what is there stays.
    fn adopt(self: *Infrared, text: []const u8) void {
        self.known = fingerprint(text);
        file_remotes.parse(text, &self.file_line) catch |err| {
            std.log.info("line {d} of infrared.conf: {t}", .{ self.file_line, err });
            self.is_left_alone = true;
            self.message = .file_error;
            return;
        };
        const shown = self.current().name;
        self.remotes = file_remotes;
        self.is_left_alone = false;
        self.is_unsaved = false;
        // The same remote, if it is still there.
        for (self.remotes.list[0..self.remotes.count], 0..) |*other, index| {
            if (self.remote < self.remotes.count and std.mem.eql(u8, self.current().name.slice(), shown.slice())) break;
            if (std.mem.eql(u8, other.name.slice(), shown.slice())) self.remote = index;
        }
        self.remote = @min(self.remote, self.remotes.count - 1);
        for (self.pages[0..self.remotes.count], self.remotes.list[0..self.remotes.count]) |*number, *other| number.* = @min(number.*, other.pages() - 1);
    }

    /// Reads the remotes from the file, or starts with the examples.
    pub fn load(self: *Infrared) void {
        self.remotes.loadSample();
        const path = self.path orelse return;
        const text = readFile(self.io, path) catch |err| {
            std.log.info("can't read {s}: {t}", .{ path, err });
            self.is_left_alone = true;
            self.message = .file_error;
            return;
        };
        self.adopt(text orelse return);
    }

    /// Reads the file again when somebody changed it, such as in Editor. Not over a change that isn't saved: the next save
    /// keeps both. True when it did, so that a key doesn't act on a button that nobody has seen yet.
    fn refresh(self: *Infrared) bool {
        const path = self.path orelse return false;
        if (self.is_unsaved) return false;
        const text = (readFile(self.io, path) catch return false) orelse return false;
        if (self.known == fingerprint(text)) return false;
        self.hold = null;
        self.message = .read_again;
        self.adopt(text);
        return true;
    }

    /// Writes all remotes. The file is replaced in one step, so that a failed save leaves the old one whole. One that somebody
    /// changed since it was read is never written over: this change goes beside it, and theirs is read.
    fn save(self: *Infrared) !void {
        const path = self.path orelse return error.NoFile;
        self.is_unsaved = true;
        const now = try readFile(self.io, path);
        const is_theirs = if (now) |text| self.known != fingerprint(text) else false;
        if (now != null and !is_theirs and self.is_left_alone) return error.HasMistake;
        var writer: std.Io.Writer = .fixed(file_text[0..longest_file]);
        try self.remotes.write(&writer);
        if (is_theirs) {
            var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
            const name = try writeBeside(self.io, path, writer.buffered(), &buffer);
            self.beside.print("infrared.conf was changed elsewhere. Your change is in {s}.", .{name});
            self.is_unsaved = false;
            if (readFile(self.io, path) catch null) |text| self.adopt(text);
            return error.KeptBoth;
        }
        try kit.paths.replaceFile(self.io, path, writer.buffered());
        self.known = fingerprint(writer.buffered());
        self.is_left_alone = false;
        self.is_unsaved = false;
    }

    /// Saves, and says how that went.
    fn saveSaying(self: *Infrared, done: Message, not_saved: Message) void {
        self.message = done;
        self.save() catch |err| {
            if (self.path) |path| std.log.info("can't save {s}: {t}", .{ path, err });
            self.message = if (err == error.KeptBoth) .kept_both else not_saved;
        };
    }

    fn transmit(self: *Infrared, frame: []const u32, carrier_hz: u32) bool {
        self.port.send(self.io, frame, carrier_hz) catch |err| {
            std.log.info("can't send: {t}", .{err});
            self.message = .send_failed;
            self.hold = null;
            return false;
        };
        return true;
    }

    /// Whether Enter asks before it sends this command. Somebody's machine may know a made-up code.
    fn isHeldBack(self: *const Infrared, command: *const Command) bool {
        return !self.may_send_examples and remotes.isExample(command);
    }

    /// Enter: the frame now, then repeats while it is held. An empty button sends nothing.
    fn press(self: *Infrared) void {
        const command = self.selected().command orelse return;
        if (!self.port.canSend()) {
            self.message = .no_transmitter;
            return;
        }
        if (self.isHeldBack(&command)) {
            self.question = .init(.{ .message = "This code is only an example. A machine nearby may obey it. Send it?", .confirm_label = "Send", .cancel_label = "Cancel", .default_choice = .cancel });
            self.mode = .allowing;
            self.message = .none;
            return;
        }
        self.hold = .{ .command = command, .next_us = command.periodUs() };
        var buffer: [timings.max_timings]u32 = undefined;
        if (!self.transmit(command.frame(&buffer), command.carrierHz())) return;
        self.sent_len = command.describe(&self.sent).len;
        self.repeats = 0;
        self.message = .sent;
    }

    fn repeat(self: *Infrared, elapsed_ms: u32) void {
        const hold = &(self.hold orelse return);
        hold.elapsed_us += @as(u64, elapsed_ms) * 1000;
        if (hold.elapsed_us >= max_hold_us) {
            self.hold = null;
            return;
        }
        if (hold.elapsed_us < hold.next_us) return;
        const period = hold.command.periodUs();
        hold.next_us += period;
        // After a stall, one repeat and then the usual pace, rather than a burst.
        if (hold.next_us <= hold.elapsed_us) hold.next_us = hold.elapsed_us + period;
        var buffer: [timings.max_timings]u32 = undefined;
        if (self.transmit(hold.command.repeatFrame(&buffer), hold.command.carrierHz())) self.repeats += 1;
    }

    fn listen(self: *Infrared) void {
        self.hold = null;
        if (!self.port.canLearn()) {
            self.message = .no_receiver;
            return;
        }
        self.port.listen(&self.assembler);
        self.captured = null;
        self.mode = .listening;
        self.message = .none;
    }

    /// Takes frames that arrived until one teaches a command. Repeat codes and noise don't.
    fn receive(self: *Infrared, elapsed_ms: u32) void {
        var elapsed = elapsed_ms;
        for (0..Port.max_frames) |_| {
            if (!self.port.poll(elapsed, &self.assembler)) return;
            elapsed = 0;
            if (Command.learn(self.assembler.frame())) |command| {
                self.captured = command;
                self.mode = .captured;
                return;
            }
        }
    }

    fn keep(self: *Infrared) void {
        self.selected().command = self.captured.?;
        self.captured = null;
        self.mode = .browse;
        self.saveSaying(.saved, .not_saved);
    }

    /// Esc while learning: the button keeps what it had.
    fn cancel(self: *Infrared) void {
        self.captured = null;
        self.assembler.reset();
        self.mode = .browse;
        self.message = .none;
    }

    /// R: the label of the selected button and the name of its remote, ready to change.
    fn startRenaming(self: *Infrared) void {
        self.hold = null;
        self.renaming = .{};
        self.renaming.label.setText(self.selected().label.slice());
        self.renaming.name.setText(self.current().name.slice());
        self.mode = .renaming;
        self.message = .none;
    }

    /// Enter: both names change, or neither, and the file is saved. A label is one word in the
    /// file, so a space is refused; "-" stands for no label there.
    fn finishRenaming(self: *Infrared) void {
        const renaming = &self.renaming;
        const label = std.mem.trim(u8, renaming.label.text(), " ");
        const name = std.mem.trim(u8, renaming.name.text(), " ");
        if (std.mem.indexOfScalar(u8, label, ' ') != null) {
            renaming.problem = "A label is one word: take out the space.";
            renaming.field.selected = 0;
            return;
        }
        if (name.len == 0) {
            renaming.problem = "A remote needs a name.";
            renaming.field.selected = 1;
            return;
        }
        self.selected().label = remotes.Label.init(if (std.mem.eql(u8, label, "-")) "" else label) catch unreachable;
        self.current().name = remotes.Name.init(name) catch unreachable;
        renaming.label.leave();
        renaming.name.leave();
        self.mode = .browse;
        self.saveSaying(.renamed, .rename_not_saved);
    }

    /// The field gets every key first, its releases and Ctrl+Space too, so that a word being
    /// spelled keeps them. Fn+F and Fn+X move between the two names: the letters type.
    fn renamingKey(self: *Infrared, event: kit.KeyEvent) void {
        const renaming = &self.renaming;
        switch (renaming.focusedField().handleKey(event)) {
            .changed => {
                renaming.problem = null;
                return;
            },
            .used => return,
            .ignored => {},
        }
        if (!event.down or event.ctrl or event.alt) return;
        if (event.is(.esc)) {
            renaming.label.leave();
            renaming.name.leave();
            self.mode = .browse;
            return;
        }
        // Not the Enter that picked New Remote, still held.
        if (event.is(.enter)) return if (!event.repeat) self.finishRenaming();
        if (event.is(.up) or event.is(.down)) {
            renaming.focusedField().leave();
            _ = renaming.field.handleKey(event, 2);
        }
    }

    /// The focused item of the menu.
    fn item(self: *const Infrared) MenuItem {
        return @fromBackingInt(@intCast(self.menu.selected));
    }

    /// M: the menu, on its first item.
    fn openMenu(self: *Infrared) void {
        self.hold = null;
        self.menu.selected = 0;
        self.mode = .editing;
        self.message = .none;
    }

    /// Back to the buttons, saying what changed; the file is saved first.
    fn edited(self: *Infrared, note: []const u8) void {
        self.mode = .browse;
        self.edit_note = note;
        self.saveSaying(.edited, .edit_not_saved);
    }

    /// Back to the buttons, saying why nothing changed.
    fn refuse(self: *Infrared, reason: []const u8) void {
        self.mode = .browse;
        self.edit_note = reason;
        self.message = .refused;
    }

    /// Opens the question before what the menu has selected and can't be taken back.
    fn ask(self: *Infrared) void {
        const name = self.current().name.slice();
        // The text has room for the longest name.
        const message = switch (self.item()) {
            .clear_button => std.fmt.bufPrint(&self.question_text, "Clear {s}? You need its remote to learn it again.", .{if (self.selected().label.len > 0) self.selected().label.slice() else "it"}) catch unreachable,
            .delete_page => std.fmt.bufPrint(&self.question_text, "Delete page {d} of {s} and its buttons?", .{ self.page() + 1, name }) catch unreachable,
            else => std.fmt.bufPrint(&self.question_text, "Delete the remote {s} and all its buttons?", .{name}) catch unreachable,
        };
        self.question = .init(.{ .message = message, .confirm_label = if (self.item() == .clear_button) "Clear" else "Delete", .cancel_label = "Cancel", .default_choice = .cancel });
        self.mode = .confirming;
    }

    /// Enter in the menu. A new remote goes straight to naming it; a deletion asks first.
    fn pick(self: *Infrared, chosen: MenuItem) void {
        switch (chosen) {
            .new_remote => {
                const index = self.remotes.addRemote() catch return self.refuse("The limit is 6 remotes.");
                self.remote = index;
                self.pages[index] = 0;
                self.slot = 0;
                self.edited("Remote Added");
                // Then the remotes are those of somebody else, without the new one.
                if (self.message == .kept_both) return;
                // Its name field empty, so that typing names it; Esc keeps "Remote 3".
                self.startRenaming();
                self.renaming.field.selected = 1;
                self.renaming.name.setText("");
            },
            .new_page => {
                self.current().addPage() catch return self.refuse("The limit is 4 pages.");
                self.pages[self.remote] = self.current().pages() - 1;
                self.slot = 0;
                self.edited("Page Added");
            },
            .clear_button => {
                if (self.selected().command == null) return self.refuse("There is nothing to clear.");
                self.ask();
            },
            .delete_page, .delete_remote => {
                if (chosen == .delete_page and self.current().pages() == 1) return self.refuse("A remote keeps one page.");
                if (chosen == .delete_remote and self.remotes.count == 1) return self.refuse("One remote always stays.");
                self.ask();
            },
        }
    }

    /// Clear or delete, once the question is answered.
    fn delete(self: *Infrared) void {
        switch (self.item()) {
            .clear_button => {
                self.selected().command = null;
                self.edited("Button Cleared");
            },
            .delete_page => {
                const shown = self.current();
                shown.deletePage(self.page()) catch unreachable;
                self.pages[self.remote] = @min(self.page(), shown.pages() - 1);
                self.edited("Page Deleted");
            },
            .delete_remote => {
                const count = self.remotes.count;
                self.remotes.deleteRemote(self.remote) catch unreachable;
                // Each remote keeps the page it showed.
                std.mem.copyForwards(usize, self.pages[self.remote .. count - 1], self.pages[self.remote + 1 .. count]);
                self.remote = @min(self.remote, self.remotes.count - 1);
                self.edited("Remote Deleted");
            },
            else => unreachable,
        }
    }

    fn editingKey(self: *Infrared, event: kit.KeyEvent) void {
        if (event.is(.esc)) {
            self.mode = .browse;
            return;
        }
        if (event.is(.enter)) return self.pick(self.item());
        _ = self.menu.handleKey(event, menu_labels.len);
    }

    /// Cancel and Esc go back to the menu; Delete deletes.
    fn confirmingKey(self: *Infrared, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.mode = .editing,
            .confirmed => self.delete(),
        }
    }

    /// Send sends the example once: the Enter that says so isn't held for repeats.
    fn allowingKey(self: *Infrared, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.mode = .browse,
            .confirmed => {
                self.mode = .browse;
                self.may_send_examples = true;
                self.press();
                self.hold = null;
            },
        }
    }

    fn move(self: *Infrared, direction: Direction) void {
        const column = self.slot % columns;
        const pages = self.current().pages();
        switch (direction) {
            .up => if (self.slot >= columns) {
                self.slot -= columns;
            },
            .down => if (self.slot + columns < per_page) {
                self.slot += columns;
            },
            // At the edge the page turns, as on Home.
            .left => if (column > 0) {
                self.slot -= 1;
            } else if (self.page() > 0) {
                self.pages[self.remote] -= 1;
                self.slot += columns - 1;
            },
            .right => if (column < columns - 1) {
                self.slot += 1;
            } else if (self.page() + 1 < pages) {
                self.pages[self.remote] += 1;
                self.slot -= columns - 1;
            },
        }
    }

    /// After Sound, TV shows its page with Back. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Infrared) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// After a key that changes the remote or the page: how far the tour's example is.
    fn watchExample(self: *Infrared) void {
        const name = self.current().name.slice();
        if (std.mem.eql(u8, name, example_first)) self.has_seen_first = true;
        if (!self.has_seen_first or !std.mem.eql(u8, name, example_second)) return;
        for (self.current().buttons[self.page() * per_page ..][0..per_page]) |*button| {
            if (std.mem.eql(u8, button.label.slice(), example_button)) self.reachExample();
        }
    }

    pub fn handleKey(self: *Infrared, event: kit.KeyEvent) kit.Action {
        if (self.message == .kept_both) {
            if (event.down and !event.repeat) self.message = .none;
            return .none;
        }
        if (self.mode == .renaming) {
            self.renamingKey(event);
            return .none;
        }
        // The question has every key, its releases and repeats too.
        if (self.mode == .confirming) {
            self.confirmingKey(event);
            return .none;
        }
        if (self.mode == .allowing) {
            self.allowingKey(event);
            return .none;
        }
        if (!event.down) {
            if (event.is(.enter)) self.hold = null;
            return .none;
        }
        // A held Enter sends repeat codes of its own, and a held Tab switches once.
        if (event.repeat) return .none;
        if (event.ctrl or event.alt or event.function) return .none;
        switch (self.mode) {
            .listening => {
                if (event.is(.esc)) self.cancel();
                return .none;
            },
            .captured => {
                if (event.is(.esc)) self.cancel();
                if (event.is(.enter)) self.keep();
                if (isLetter(event, 'l')) self.listen();
                return .none;
            },
            .editing => {
                self.editingKey(event);
                return .none;
            },
            .renaming, .confirming, .allowing, .browse => {},
        }
        if (event.is(.esc)) return .quit;
        if (event.is(.enter)) return {
            self.press();
            return .none;
        };
        if (event.is(.tab)) {
            self.remote = (self.remote + 1) % self.remotes.count;
            self.message = .none;
            self.watchExample();
        } else if (isLetter(event, 'n')) {
            self.pages[self.remote] = (self.page() + 1) % self.current().pages();
            self.message = .none;
            self.watchExample();
        } else if (isLetter(event, 'l')) {
            if (!self.refresh()) self.listen();
        } else if (isLetter(event, 'r')) {
            if (!self.refresh()) self.startRenaming();
        } else if (isLetter(event, 'm')) {
            if (!self.refresh()) self.openMenu();
        } else if (directionOf(event)) |direction| {
            self.move(direction);
            self.message = .none;
            self.watchExample();
        }
        return .none;
    }

    /// The system says the app left the front or came back. The release of a held Enter goes to
    /// the next app, so its repeat codes end here.
    pub fn focused(self: *Infrared, on: bool) void {
        if (!on) self.hold = null;
        // Not under a name, a question or a code that is being learned.
        if (on and self.mode == .browse) _ = self.refresh();
    }

    pub fn tickInterval(self: *const Infrared) ?u32 {
        if (self.hold) |hold| return @intCast(@max(1, (hold.next_us -| hold.elapsed_us + 999) / 1000));
        if (self.mode == .listening) return listen_ms;
        return null;
    }

    pub fn tick(self: *Infrared, elapsed_ms: u32) void {
        if (self.mode == .listening) self.receive(elapsed_ms);
        self.repeat(elapsed_ms);
    }

    /// The line under the buttons.
    fn status(self: *const Infrared, buffer: []u8) []const u8 {
        const shown = &self.remotes.list[self.remote].buttons[self.page() * per_page + self.slot];
        var described: [24]u8 = undefined;
        return switch (self.mode) {
            .listening => if (shown.label.len > 0)
                std.fmt.bufPrint(buffer, "Press {s} on its remote.", .{shown.label.slice()}) catch "Press the button."
            else
                "Press the button on its remote.",
            .captured => std.fmt.bufPrint(buffer, "{s}: Enter saves it.", .{self.captured.?.describe(&described)}) catch "",
            .renaming, .browse, .editing, .confirming, .allowing => switch (self.message) {
                .sent => sent: {
                    const what = self.sent[0..self.sent_len];
                    const verb = if (self.hold != null) "Sending" else "Sent";
                    if (self.repeats == 0) break :sent std.fmt.bufPrint(buffer, "{s} {s}", .{ verb, what }) catch "";
                    // The long form only where it leaves room for the page number.
                    const long = std.fmt.bufPrint(buffer, "{s} {s} +{d} Repeats", .{ verb, what, self.repeats }) catch "";
                    if (long.len > 0 and long.len <= 32) break :sent long;
                    break :sent std.fmt.bufPrint(buffer, "{s} {s} +{d}", .{ verb, what, self.repeats }) catch "";
                },
                .saved => "It is saved and ready to send.",
                .not_saved => "It is learned, but not saved.",
                .renamed => "Renamed",
                .rename_not_saved => "It is renamed, but not saved.",
                .edited, .refused => self.edit_note,
                .edit_not_saved => std.fmt.bufPrint(buffer, "{s}, Not Saved", .{self.edit_note}) catch "",
                .no_transmitter => self.transmitter_problem orelse "No Infrared Transmitter",
                .no_receiver => self.receiver_problem orelse "No Infrared Receiver",
                .send_failed => "Sending failed.",
                // Line 0: the file itself couldn't be read, so no line has the mistake.
                .file_error => if (self.file_line == 0)
                    "infrared.conf can't be read."
                else
                    std.fmt.bufPrint(buffer, "Check line {d} of infrared.conf.", .{self.file_line}) catch "",
                .only_start => "Only the first 1 MiB is played.",
                .read_again => "infrared.conf was read again.",
                .none, .kept_both => if (shown.command == null)
                    (if (self.port.canLearn()) "It's empty. Press L to learn it." else "Empty, No Infrared Receiver")
                else
                    (if (!self.port.canSend()) "No Infrared Transmitter" else if (self.isHeldBack(&shown.command.?)) "It's an example. L learns yours." else "Ready to Send"),
            },
        };
    }

    /// The line has a command to type, which needs the room of the page's number too.
    fn showsCommand(self: *const Infrared) bool {
        return switch (self.message) {
            .no_transmitter => self.transmitter_problem != null,
            .no_receiver => self.receiver_problem != null,
            else => false,
        };
    }

    /// What the button in a slot of the page shows below its label.
    fn detail(self: *const Infrared, button: *const remotes.Button, is_selected: bool) []const u8 {
        if (is_selected and self.mode == .listening) return "...";
        if (is_selected and self.mode == .captured) return self.captured.?.tag();
        if (button.command) |*command| return if (remotes.isExample(command)) "Example" else command.tag();
        return if (is_selected) "New" else "---";
    }

    /// The buttons of the page as tiles, three to a row as on Home: each with its label, and
    /// below it what it holds.
    fn buttons(self: *const Infrared, ui: *kit.Ui) *kit.ui.Element {
        const shown = &self.remotes.list[self.remote];
        const first = self.page() * per_page;
        const grid = ui.column().grow().fillWidth().gap(.px(kit.ui.screen_gap));
        for (0..rows) |row| {
            const line = ui.row().grow().fillWidth().gap(.px(kit.ui.screen_gap));
            for (0..columns) |column| {
                const slot = row * columns + column;
                const button = &shown.buttons[first + slot];
                const is_selected = slot == self.slot;
                _ = line.child(buttonTile(ui, button.label.slice(), self.detail(button, is_selected), is_selected));
            }
            _ = grid.child(line);
        }
        return grid;
    }

    /// One of the two names while renaming: the focused one is a text field, the other looks
    /// like one without a cursor, with a quieter prompt.
    fn nameField(ui: *kit.Ui, field: *const kit.TextField, prompt: []const u8, is_focused: bool) *kit.ui.Element {
        if (is_focused) return ui.input(field, prompt);
        return ui.row().height(kit.ui.field_height).alignment(.center).paddingX(.medium).gap(.medium)
            .background(.tile).corners(.main).children(.{ ui.text(prompt).color(.text), ui.text(field.text()).color(.name) });
    }

    fn renameScreen(self: *const Infrared, ui: *kit.Ui) void {
        const renaming = &self.renaming;
        ui.title(ui.print("Infrared / Rename {s}", .{renaming.focused().language().label()}));
        ui.hint("Ent", "Save");
        ui.hint("Fn+F/X", "Field");
        ui.hint("Esc", "Cancel");
        ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
        ui.add(.{
            nameField(ui, &renaming.label, "Button", renaming.field.selected == 0),
            nameField(ui, &renaming.name, "Remote", renaming.field.selected == 1),
            ui.column().padding(.medium).children(.{
                if (renaming.problem) |problem| ui.text(problem).wrap().color(.highlight) else ui.text(rename_rules).wrap(),
            }),
        });
    }

    /// The menu, under what it acts on: the selected button, its remote and the page.
    fn editScreen(self: *const Infrared, ui: *kit.Ui) void {
        const shown = &self.remotes.list[self.remote];
        const button = &shown.buttons[self.page() * per_page + self.slot];
        ui.title("Infrared / Edit");
        if (self.mode != .confirming) ui.hints(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Pick" }, .{ .key = "Esc", .action = "Back" } });
        ui.add(.{
            ui.row().paddingX(.tiny).children(.{
                ui.text(if (button.label.len > 0) button.label.slice() else "No Label").color(.name).grow(),
                ui.textf("{s}, Page {d} / {d}", .{ shown.name.slice(), self.page() + 1, shown.pages() }),
            }),
            ui.menu(&self.menu, &menu_labels).fillWidth(),
        });
        if (self.mode == .confirming) ui.confirmation(&self.question);
    }

    pub fn view(self: *const Infrared, ui: *kit.Ui) void {
        if (self.mode == .renaming) return self.renameScreen(ui);
        if (self.mode == .editing or self.mode == .confirming) return self.editScreen(ui);
        const shown = &self.remotes.list[self.remote];
        ui.title(ui.print("Infrared / {s}", .{shown.name.slice()}));
        // The question has hints of its own.
        if (self.message == .kept_both) {
            ui.hint("Ent", "OK");
            ui.dialog(self.beside.get(), &.{"OK"}, &.{});
        } else if (self.mode != .allowing) ui.hints(switch (self.mode) {
            // An empty button sends nothing, so its hints teach renaming instead.
            // N for the next page has no room but is in the help: the line under the buttons
            // shows the page, and Z/C turn it at the edge.
            .browse => if (shown.buttons[self.page() * per_page + self.slot].command == null)
                &.{ .{ .key = "L", .action = "Learn" }, .{ .key = "R", .action = "Name" }, .{ .key = "M", .action = "Edit" }, .{ .key = "Tab", .action = "Next" } }
            else
                &.{ .{ .key = "Ent", .action = "Send" }, .{ .key = "L", .action = "Learn" }, .{ .key = "M", .action = "Edit" }, .{ .key = "Tab", .action = "Next" } },
            .listening => &.{.{ .key = "Esc", .action = "Cancel" }},
            .captured => &.{ .{ .key = "Ent", .action = "Save" }, .{ .key = "L", .action = "Again" }, .{ .key = "Esc", .action = "Cancel" } },
            .renaming, .editing, .confirming, .allowing => unreachable,
        });
        if (self.mode == .browse) {
            ui.help(&.{.{ .key = "FXZC", .action = "Select" }});
            if (shown.pages() > 1) ui.help(&.{.{ .key = "N", .action = "Next Page" }});
            // The hints have it for an empty button.
            if (shown.buttons[self.page() * per_page + self.slot].command != null) ui.help(&.{.{ .key = "R", .action = "Rename" }});
        }
        var status_buffer: [48]u8 = undefined;
        ui.add(.{
            self.buttons(ui),
            ui.row().paddingX(.tiny).children(.{
                ui.text(ui.keepBytes(self.status(&status_buffer))).color(.highlight).grow(),
                if (self.showsCommand()) null else ui.textf("{d} / {d}", .{ self.page() + 1, shown.pages() }).color(.name),
            }),
        });
        if (self.mode == .allowing) ui.confirmation(&self.question);
    }

    /// The whole frame, for the snapshots, which draw the app outside the runtime.
    pub fn render(self: *const Infrared, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    pub const Showing = struct {
        remote: usize = 0,
        page: usize = 0,
        slot: usize = 0,
        mode: Mode = .browse,
        /// The item of the menu, while editing or confirming.
        item: MenuItem = .new_remote,
    };

    /// Puts the app in a state for a picture of the documents: the example remotes, with a
    /// remote, page and button selected, while learning if asked. The receiver and transmitter
    /// are simulated, and nothing is sent.
    pub fn showing(self: *Infrared, io: std.Io, wanted: Showing) void {
        example_port = .{ .samples = &.{timings.sample(.timeout, 0)} };
        self.* = .{ .io = io, .port = .{ .simulated = &example_port } };
        self.remotes.loadSample();
        self.remote = @min(wanted.remote, self.remotes.count - 1);
        self.pages[self.remote] = @min(wanted.page, self.current().pages() - 1);
        self.slot = @min(wanted.slot, per_page - 1);
        self.mode = wanted.mode;
        if (wanted.mode == .captured) self.captured = .{ .nec = .standard(0x10, 0x04) };
        if (wanted.mode == .renaming) self.startRenaming();
        self.menu.selected = @backingInt(wanted.item);
        if (wanted.mode == .confirming) self.ask();
        if (wanted.mode == .allowing) self.press();
    }
};

// The tests: the example remotes, and the simulated receiver playing the sample capture.

var test_app: Infrared = undefined;
var test_copy: Infrared = undefined;
var test_simulated: Simulated = .{};
var test_samples: [4096]u32 = undefined;
var test_canvas: kit.Canvas = .{};
var test_before: [1 << 16]u8 = undefined;
var test_after: [1 << 16]u8 = undefined;

fn startSimulated(path: ?[]const u8) *Infrared {
    test_simulated = .{ .samples = timings.parse(sample_capture, &test_samples) catch unreachable };
    test_app = .{ .io = std.testing.io, .port = .{ .simulated = &test_simulated }, .path = path, .may_send_examples = true };
    test_app.load();
    return &test_app;
}

fn key(app: *Infrared, which: @FieldType(kit.KeyEvent, "key"), down: bool) kit.Action {
    return app.handleKey(.{ .key = which, .down = down });
}

/// The keyboard sending a held key again.
fn repeatKey(app: *Infrared, which: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return app.handleKey(.{ .key = which, .down = true, .repeat = true });
}

fn letter(app: *Infrared, character: u8) kit.Action {
    return key(app, .{ .character = character }, true);
}

fn play(app: *Infrared, ms: u32) void {
    var left = ms;
    while (left > 0) {
        const step = @min(left, app.tickInterval() orelse left);
        app.tick(step);
        left -= step;
    }
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, wanted: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, wanted)) found = true;
    };
    try std.testing.expect(found);
}

fn renderBoth(app: *const Infrared) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        app.render(&test_canvas, .{ .theme = &theme, .status = .{ .clock = .{ 14, 7 } } });
    }
}

fn written(app: *const Infrared, buffer: []u8) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    app.remotes.write(&writer) catch unreachable;
    return writer.buffered();
}

test "the tour: Tab switches to Sound and back, N turns to page two" {
    const app = startSimulated(null);
    _ = letter(app, 'x'); // Mute
    try std.testing.expectEqualStrings("Mute", app.selected().label.slice());
    _ = key(app, .{ .named = .tab }, true);
    // The keyboard repeating a held Tab doesn't switch again.
    _ = repeatKey(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("Sound", app.current().name.slice());
    _ = letter(app, 'n');
    try std.testing.expectEqual(0, app.page()); // Sound has one page
    _ = key(app, .{ .named = .tab }, false);
    _ = key(app, .{ .named = .tab }, true);
    _ = key(app, .{ .named = .tab }, false);
    try std.testing.expectEqual(0, app.remote);
    _ = letter(app, 'n');
    try std.testing.expectEqual(1, app.page());
    try std.testing.expectEqualStrings("Back", app.selected().label.slice());
    _ = letter(app, 'n');
    try std.testing.expectEqual(0, app.page());
    // At the right edge the page turns, as on Home.
    _ = letter(app, 'c');
    _ = letter(app, 'c');
    _ = letter(app, 'c');
    try std.testing.expectEqual(1, app.page());
    try std.testing.expectEqualStrings("Back", app.selected().label.slice());
    _ = letter(app, 'z');
    try std.testing.expectEqual(0, app.page());
    renderBoth(app);
}

test "the tour's example is done when TV shows Back after Sound, and only then" {
    defer setExample("") catch {};
    const tab: @FieldType(kit.KeyEvent, "key") = .{ .named = .tab };
    for ([_][]const u8{ example_name, "nfc-share", "" }) |example| {
        try setExample(example);
        const app = startSimulated(null);
        const is_wanted = std.mem.eql(u8, example, example_name);
        // Back alone isn't enough: Sound comes first.
        _ = letter(app, 'n');
        try std.testing.expectEqualStrings("Back", app.current().buttons[per_page + 3].label.slice());
        _ = letter(app, 'n');
        _ = key(app, tab, true);
        try std.testing.expectEqualStrings("Sound", app.current().name.slice());
        _ = key(app, tab, true);
        try std.testing.expectEqualStrings("TV", app.current().name.slice());
        try std.testing.expect(!app.example_reached);
        _ = letter(app, 'n');
        try std.testing.expectEqual(is_wanted, app.example_reached);
        // Across the edge, the page with Back shows too.
        const again = startSimulated(null);
        for (0..2) |_| _ = key(again, tab, true);
        for (0..2) |_| _ = letter(again, 'c');
        try std.testing.expect(!again.example_reached);
        _ = letter(again, 'c');
        try std.testing.expectEqual(is_wanted, again.example_reached);
    }
}

test "the help on Fn+H has the keys that the hints leave out" {
    const app = startSimulated(null);
    try expectHelp(app, "N");
    try expectHelp(app, "R");
    // Mute is empty, so its hints have R already.
    _ = letter(app, 'x');
    try expectHelp(app, "FXZC");
    _ = letter(app, 'r');
    try expectHelp(app, "Ctrl+Spc");
}

test "Mute is learned from the remote, saved to the file, and sent" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const folder = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var file_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&file_buffer, "{s}/qubix/infrared.conf", .{folder});
    const app = startSimulated(path);
    _ = letter(app, 'x');
    _ = letter(app, 'l');
    try std.testing.expectEqual(Mode.listening, app.mode);
    renderBoth(app);
    play(app, 200);
    try std.testing.expectEqual(Mode.listening, app.mode);
    play(app, 300);
    try std.testing.expectEqual(Mode.captured, app.mode);
    try std.testing.expectEqual(nec.Code.standard(0x10, 0x04), app.captured.?.nec);
    renderBoth(app);
    const sends = test_simulated.sends;
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Message.saved, app.message);
    // Enter still held after saving doesn't send what was learned.
    _ = repeatKey(app, .{ .named = .enter });
    try std.testing.expectEqual(sends, test_simulated.sends);
    try std.testing.expectEqual(null, app.hold);
    var text_buffer: [4096]u8 = undefined;
    const text = try std.Io.Dir.cwd().readFile(io, path, &text_buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "button Mute nec 10 04\n") != null);
    // Learning again takes the next press, a protocol that isn't NEC: kept raw.
    _ = letter(app, 'c');
    _ = letter(app, 'l');
    play(app, 500);
    // The two repeat codes still held from Mute are skipped.
    try std.testing.expectEqual(Mode.listening, app.mode);
    play(app, 300);
    try std.testing.expectEqual(Mode.captured, app.mode);
    try std.testing.expectEqual(51, app.captured.?.raw.len);
    _ = key(app, .{ .named = .esc }, true);
    try std.testing.expectEqual(nec.Code.standard(0x10, 0x05), app.selected().command.?.nec);
    // A new start reads the file.
    const again = startSimulated(path);
    try std.testing.expectEqual(nec.Code.standard(0x10, 0x04), again.remotes.remote(0).buttons[3].command.?.nec);
}

/// Types into the field that has the keys, each key pressed and let go.
fn typeText(app: *Infrared, text: []const u8) void {
    for (text) |character| {
        const which: @FieldType(kit.KeyEvent, "key") = if (character == ' ') .{ .named = .space } else .{ .character = character };
        _ = key(app, which, true);
        _ = key(app, which, false);
    }
}

fn erase(app: *Infrared, count: usize) void {
    for (0..count) |_| _ = key(app, .{ .named = .backspace }, true);
}

test "R renames the button and its remote, saved to the file, and Esc keeps the old names" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const folder = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var file_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&file_buffer, "{s}/infrared.conf", .{folder});
    const app = startSimulated(path);
    _ = letter(app, 'x'); // Mute
    _ = letter(app, 'r');
    try std.testing.expectEqual(Mode.renaming, app.mode);
    try std.testing.expectEqualStrings("Mute", app.renaming.label.text());
    try std.testing.expectEqualStrings("TV", app.renaming.name.text());
    renderBoth(app);
    // Letters type here, F and X too; Fn+X (down) moves to the remote's name.
    erase(app, 4);
    typeText(app, "Fix");
    try std.testing.expectEqualStrings("Fix", app.renaming.label.text());
    _ = key(app, .{ .named = .down }, true);
    erase(app, 2);
    typeText(app, "Living room");
    renderBoth(app);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqual(Message.renamed, app.message);
    try std.testing.expectEqualStrings("Fix", app.selected().label.slice());
    try std.testing.expectEqualStrings("Living room", app.current().name.slice());
    // The command it had stays, and a new start reads the names from the file.
    try std.testing.expectEqual(null, app.selected().command);
    const again = startSimulated(path);
    try std.testing.expectEqualStrings("Fix", again.remotes.remote(0).buttons[3].label.slice());
    try std.testing.expectEqualStrings("Living room", again.remotes.remote(0).name.slice());

    // Esc keeps the old names, and changes nothing in the file.
    const before = written(again, &test_before);
    _ = letter(again, 'r');
    typeText(again, "abc");
    _ = key(again, .{ .named = .esc }, true);
    try std.testing.expectEqual(Mode.browse, again.mode);
    try std.testing.expectEqualStrings(before, written(again, &test_after));
    try std.testing.expectEqual(kit.Action.quit, key(again, .{ .named = .esc }, true));
}

test "a label with a space or a remote without a name isn't saved, and Pinyin types a label" {
    const app = startSimulated(null);
    _ = letter(app, 'r'); // Power
    typeText(app, " on");
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.renaming, app.mode);
    try std.testing.expect(app.renaming.problem != null);
    renderBoth(app);
    try std.testing.expectEqualStrings("Power", app.selected().label.slice());
    // A change clears the problem.
    erase(app, 3);
    try std.testing.expectEqual(null, app.renaming.problem);
    _ = key(app, .{ .named = .down }, true);
    erase(app, 2);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(1, app.renaming.field.selected);
    try std.testing.expect(app.renaming.problem != null);
    typeText(app, "Box");
    // Ctrl+Space switches the label to Pinyin: nihao and 1 give two characters.
    _ = key(app, .{ .named = .up }, true);
    erase(app, 5);
    const switch_key: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    _ = app.handleKey(switch_key);
    _ = app.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.chinese, app.renaming.label.language());
    typeText(app, "nihao1");
    renderBoth(app);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqualSlices(u8, "\xe4\xbd\xa0\xe5\xa5\xbd", app.selected().label.slice());
    try std.testing.expectEqualStrings("Box", app.current().name.slice());
    // Without a file the names change in memory, and the line says so.
    try std.testing.expectEqual(Message.rename_not_saved, app.message);
    renderBoth(app);
}

test "Enter held on New remote doesn't try to save its empty name" {
    const app = startSimulated(null);
    _ = letter(app, 'm');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.renaming, app.mode);
    _ = repeatKey(app, .{ .named = .enter });
    try std.testing.expectEqual(null, app.renaming.problem);
    typeText(app, "Fan");
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqualStrings("Fan", app.current().name.slice());
}

test "a held button stops sending when the app leaves the front" {
    const app = startSimulated(null);
    _ = key(app, .{ .named = .enter }, true); // Power
    play(app, 120);
    try std.testing.expectEqual(2, test_simulated.sends);
    app.focused(false);
    app.tick(1000);
    try std.testing.expectEqual(2, test_simulated.sends);
    try std.testing.expectEqual(null, app.tickInterval());
}

test "without a transmitter or receiver the line says so, not that it is ready" {
    test_app = .{ .io = std.testing.io };
    const app = &test_app;
    app.load();
    var buffer: [48]u8 = undefined;
    try std.testing.expectEqualStrings("No Infrared Transmitter", app.status(&buffer)); // Power
    _ = letter(app, 'x'); // Mute, which is empty
    try std.testing.expectEqualStrings("Empty, No Infrared Receiver", app.status(&buffer));
    renderBoth(app);
    const simulated = startSimulated(null);
    try std.testing.expectEqualStrings("Ready to Send", simulated.status(&buffer));
    _ = letter(simulated, 'x');
    try std.testing.expectEqualStrings("It's empty. Press L to learn it.", simulated.status(&buffer));
}

test "a file of remotes that can't be read says so, without a line" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    // A folder in the file's place.
    try home.dir.createDir(io, "infrared.conf", .default_dir);
    var path_buffer: [1024]u8 = undefined;
    const path = path_buffer[0..try home.dir.realPathFile(io, "infrared.conf", &path_buffer)];
    const app = startSimulated(path);
    try std.testing.expectEqual(Message.file_error, app.message);
    var buffer: [48]u8 = undefined;
    try std.testing.expectEqualStrings("infrared.conf can't be read.", app.status(&buffer));
}

test "an example is sent only after a yes, and what was learned at once" {
    const app = startSimulated(null);
    app.may_send_examples = false;
    var line: [48]u8 = undefined;
    try std.testing.expectEqualStrings("It's an example. L learns yours.", app.status(&line)); // Power
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.allowing, app.mode);
    // The Enter that asks, still held, and one on Cancel send nothing.
    _ = letter(app, 'c');
    _ = repeatKey(app, .{ .named = .enter });
    _ = key(app, .{ .named = .enter }, false);
    renderBoth(app);
    _ = letter(app, 'z');
    _ = key(app, .{ .named = .enter }, true);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqual(Mode.browse, app.mode);
    app.tick(1000);
    try std.testing.expectEqual(0, test_simulated.sends);
    // Mute is learned: no question.
    _ = letter(app, 'x');
    _ = letter(app, 'l');
    play(app, 500);
    _ = key(app, .{ .named = .enter }, true);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqualStrings("It is learned, but not saved.", app.status(&line));
    _ = key(app, .{ .named = .enter }, true);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqual(1, test_simulated.sends);
    // Send sends the example once, however long Enter is held, and the next one at once.
    _ = letter(app, 'f');
    _ = key(app, .{ .named = .enter }, true);
    _ = key(app, .{ .named = .enter }, false);
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    play(app, 500);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqual(2, test_simulated.sends);
    _ = key(app, .{ .named = .enter }, true);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqual(3, test_simulated.sends);
    // A new start asks again, also for examples that a rename has put into the file.
    try std.testing.expect(!(Infrared{ .io = std.testing.io }).may_send_examples);
}

test "a held button sends its frame, then repeat codes only while held" {
    const app = startSimulated(null);
    _ = key(app, .{ .named = .enter }, true); // Power
    try std.testing.expectEqual(1, test_simulated.sends);
    try std.testing.expectEqual(nec.frame_len, test_simulated.lastSent().len);
    try std.testing.expectEqual(108, app.tickInterval().?);
    play(app, 50);
    _ = repeatKey(app, .{ .named = .enter }); // the keyboard's own repeat
    try std.testing.expectEqual(1, test_simulated.sends);
    play(app, 300); // at 108, 216 and 324 ms
    try std.testing.expectEqual(4, test_simulated.sends);
    try std.testing.expectEqualSlices(u32, &nec.repeat_frame, test_simulated.lastSent());
    try std.testing.expectEqual(3, app.repeats);
    renderBoth(app);
    _ = key(app, .{ .named = .enter }, false);
    try std.testing.expectEqual(null, app.tickInterval());
    app.tick(1000);
    try std.testing.expectEqual(4, test_simulated.sends);
    // A raw command repeats whole, at 40 kHz.
    _ = key(app, .{ .named = .tab }, true);
    _ = letter(app, 'x');
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(40_000, test_simulated.last_carrier_hz);
    const first = test_simulated.lastSent().len;
    play(app, 100);
    try std.testing.expectEqual(6, test_simulated.sends);
    try std.testing.expectEqual(first, test_simulated.lastSent().len);
    _ = key(app, .{ .named = .enter }, false);
    // An empty button sends nothing.
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(6, test_simulated.sends);
    try std.testing.expectEqual(null, app.hold);
}

test "a missing driver is named with the command that loads it, in full" {
    test_app = .{ .io = std.testing.io, .transmitter_problem = lirc.transmitter_missing, .receiver_problem = lirc.receiver_missing };
    const app = &test_app;
    app.load();
    var buffer: [48]u8 = undefined;
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqualStrings("sudo dtoverlay gpio-ir-tx gpio_pin=12", app.status(&buffer));
    _ = letter(app, 'l');
    try std.testing.expectEqualStrings("sudo dtoverlay gpio-ir gpio_pin=13", app.status(&buffer));
    var device: lirc.Device = .{};
    try std.testing.expectEqualStrings(lirc.receiver_missing, device.problem(lirc.receiver_missing));
    device.found[1] = .{ .is_denied = true };
    try std.testing.expectEqualStrings("No Permission for /dev/lirc1", device.problem(lirc.receiver_missing));
}

test "without a device it says so, and a file with a mistake is left alone" {
    test_app = .{ .io = std.testing.io };
    const app = &test_app;
    app.load();
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Message.no_transmitter, app.message);
    _ = letter(app, 'l');
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqual(Message.no_receiver, app.message);
    renderBoth(app);
    try std.testing.expectEqual(kit.Action.quit, key(app, .{ .named = .esc }, true));

    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.writeFile(io, .{ .sub_path = "infrared.conf", .data = "remote TV\nbutton Power nec 10\n" });
    var path_buffer: [1024]u8 = undefined;
    const folder = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var file_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&file_buffer, "{s}/infrared.conf", .{folder});
    const broken = startSimulated(path);
    try std.testing.expectEqual(Message.file_error, broken.message);
    try std.testing.expectEqual(2, broken.file_line);
    renderBoth(broken);
    // It is left alone until it is right, and a change stays in memory.
    pickItem(broken, .new_page);
    try std.testing.expectEqual(Message.edit_not_saved, broken.message);
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("remote TV\nbutton Power nec 10\n", try home.dir.readFile(io, "infrared.conf", &text));
    // Without a change here it is read as soon as it is right.
    const again = startSimulated(path);
    try home.dir.writeFile(io, .{ .sub_path = "infrared.conf", .data = "remote Lamp\nbutton On nec 10 01\n" });
    again.focused(true);
    try std.testing.expectEqual(Message.read_again, again.message);
    try std.testing.expectEqualStrings("On", again.selected().label.slice());
}

/// A file for the remotes in a new temporary folder.
fn tempFile(home: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    var path_buffer: [1024]u8 = undefined;
    const folder = path_buffer[0..try home.dir.realPathFile(std.testing.io, ".", &path_buffer)];
    return std.fmt.bufPrint(buffer, "{s}/qubix/infrared.conf", .{folder});
}

/// M, then F/X to the item and Enter.
fn pickItem(app: *Infrared, wanted: MenuItem) void {
    _ = letter(app, 'm');
    for (0..@backingInt(wanted)) |_| _ = letter(app, 'x');
    _ = key(app, .{ .named = .enter }, true);
}

fn status(app: *const Infrared, buffer: []u8) []const u8 {
    return app.status(buffer);
}

test "what somebody else wrote into the file is read again, and never written over" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDir(io, "qubix", .default_dir);
    var file_buffer: [1100]u8 = undefined;
    const path = try tempFile(&home, &file_buffer);
    try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = "remote One\nbutton A nec 20 01\nremote Old\nbutton B nec 20 02\n" });
    var text: [4096]u8 = undefined;
    const app = startSimulated(path);
    _ = key(app, .{ .named = .tab }, true);
    // Changed in Editor: the same remote shows, now in another place, and a page that is gone is left.
    app.pages[1] = 3;
    const theirs = "# mine\nremote Old\nbutton New nec 20 03\nremote One\nbutton A nec 20 01\n";
    try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = theirs });
    app.focused(true);
    try std.testing.expectEqualStrings("Old", app.current().name.slice());
    try std.testing.expectEqualStrings("New", app.selected().label.slice());
    renderBoth(app);
    app.focused(false);
    try std.testing.expectEqualStrings(theirs, try home.dir.readFile(io, "qubix/infrared.conf", &text));
    // Changed while it is in front: R shows the new buttons first.
    try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = "remote Lamp\nbutton On nec 20 04\n" });
    _ = letter(app, 'r');
    try std.testing.expect(app.mode == .browse and app.message == .read_again);
    try std.testing.expectEqualStrings("On", app.selected().label.slice());
    // Changed under an open name, twice: both are kept.
    for (2..4) |number| {
        _ = letter(app, 'r');
        typeText(app, "X");
        var buffer: [64]u8 = undefined;
        const others = try std.fmt.bufPrint(&buffer, "remote Lamp\nbutton On nec 20 0{d}\n", .{number});
        try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = others });
        _ = key(app, .{ .named = .enter }, true);
        try std.testing.expectEqual(Message.kept_both, app.message);
        renderBoth(app);
        try std.testing.expectEqualStrings(others, try home.dir.readFile(io, "qubix/infrared.conf", &text));
        var name: [32]u8 = undefined;
        const copy = try home.dir.readFile(io, try std.fmt.bufPrint(&name, "qubix/infrared-{d}.conf", .{number}), &text);
        try std.testing.expect(std.mem.indexOf(u8, copy, "button OnX nec 20") != null);
        try std.testing.expectEqualStrings("On", app.selected().label.slice());
        // The key that closes it sends nothing and doesn't leave.
        _ = key(app, .{ .named = .enter }, true);
        try std.testing.expect(app.message == .none and test_simulated.sends == 0);
    }
    // A new remote isn't named in the place of one of theirs.
    _ = letter(app, 'm');
    try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = "remote Fan\nbutton On nec 20 05\n" });
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expect(app.mode == .browse and app.message == .kept_both and app.remotes.count == 1);
    _ = key(app, .{ .named = .esc }, true);
    // Without somebody else it is written as ever.
    pickItem(app, .new_page);
    try std.testing.expectEqual(Message.edited, app.message);
}

test "a file that is too long isn't read in part, nor written over" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDir(io, "qubix", .default_dir);
    var file_buffer: [1100]u8 = undefined;
    const path = try tempFile(&home, &file_buffer);
    const start = "remote One\n#";
    const end = "\nremote New\n";
    for ([_]usize{ longest_file, longest_file + 1 }) |length| {
        const long = try std.testing.allocator.alloc(u8, length);
        defer std.testing.allocator.free(long);
        @memset(long, 'x');
        @memcpy(long[0..start.len], start);
        @memcpy(long[length - end.len ..], end);
        try home.dir.writeFile(io, .{ .sub_path = "qubix/infrared.conf", .data = long });
        const app = startSimulated(path);
        if (length <= longest_file) {
            try std.testing.expectEqualStrings("New", app.remotes.remote(1).name.slice());
            continue;
        }
        try std.testing.expectEqual(Message.file_error, app.message);
        app.focused(false);
        app.focused(true);
        pickItem(app, .new_page);
        try std.testing.expectEqual(Message.edit_not_saved, app.message);
        try std.testing.expectEqual(length, (try home.dir.statFile(io, "qubix/infrared.conf", .{})).size);
    }
}

test "the menu adds a Fan remote and a third TV page and clears Mute, all kept in the file" {
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var file_buffer: [1100]u8 = undefined;
    const path = try tempFile(&home, &file_buffer);
    const app = startSimulated(path);
    var line: [48]u8 = undefined;
    // M opens the menu on New Remote; F/X move and Esc goes back.
    _ = letter(app, 'm');
    try std.testing.expectEqual(Mode.editing, app.mode);
    try std.testing.expectEqual(MenuItem.new_remote, app.item());
    renderBoth(app);
    _ = letter(app, 'x');
    _ = letter(app, 'f');
    _ = letter(app, 'f');
    try std.testing.expectEqual(MenuItem.new_remote, app.item());
    _ = key(app, .{ .named = .esc }, true);
    try std.testing.expectEqual(Mode.browse, app.mode);
    // New Remote: it is shown at once, with its name field empty for typing.
    pickItem(app, .new_remote);
    try std.testing.expectEqual(3, app.remotes.count);
    try std.testing.expectEqual(2, app.remote);
    try std.testing.expectEqual(Mode.renaming, app.mode);
    try std.testing.expectEqual(1, app.renaming.field.selected);
    try std.testing.expectEqualStrings("", app.renaming.name.text());
    typeText(app, "Fan");
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqualStrings("Fan", app.current().name.slice());
    try std.testing.expectEqual(null, app.selected().command);
    // Tab comes round to the TV; New Page adds a third and shows it.
    _ = key(app, .{ .named = .tab }, true);
    try std.testing.expectEqualStrings("TV", app.current().name.slice());
    pickItem(app, .new_page);
    try std.testing.expectEqual(3, app.current().pages());
    try std.testing.expectEqual(2, app.page());
    try std.testing.expectEqualStrings("Page Added", status(app, &line));
    renderBoth(app);
    // Mute is empty, so there is nothing to clear; once learned, Clear empties it.
    _ = letter(app, 'n');
    _ = letter(app, 'x');
    try std.testing.expectEqualStrings("Mute", app.selected().label.slice());
    pickItem(app, .clear_button);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqualStrings("There is nothing to clear.", status(app, &line));
    _ = letter(app, 'l');
    play(app, 500);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expect(app.selected().command != null);
    // It asks, with Cancel selected: a code that was learned can't be had back.
    pickItem(app, .clear_button);
    try std.testing.expectEqual(Mode.confirming, app.mode);
    renderBoth(app);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expect(app.mode == .editing and app.selected().command != null);
    _ = key(app, .{ .named = .enter }, true);
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(null, app.selected().command);
    try std.testing.expectEqualStrings("Mute", app.selected().label.slice());
    try std.testing.expectEqualStrings("Button Cleared", status(app, &line));
    // A new start reads all of it from the file.
    var text_buffer: [4096]u8 = undefined;
    const text = try std.Io.Dir.cwd().readFile(std.testing.io, path, &text_buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "remote Fan\nbutton -\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "button Mute\n") != null);
    const again = startSimulated(path);
    try std.testing.expectEqual(3, again.remotes.count);
    try std.testing.expectEqualStrings("Fan", again.remotes.remote(2).name.slice());
    try std.testing.expectEqual(3, again.remotes.remote(0).pages());
    try std.testing.expectEqual(null, again.remotes.remote(0).buttons[3].command);
}

test "a deletion asks first: Cancel and Esc keep everything, Delete takes the page or remote" {
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var file_buffer: [1100]u8 = undefined;
    const path = try tempFile(&home, &file_buffer);
    const app = startSimulated(path);
    var line: [48]u8 = undefined;
    const before = written(app, &test_before);
    // On page two, Delete Page asks, with Cancel focused: Enter keeps the page.
    _ = letter(app, 'n');
    pickItem(app, .delete_page);
    try std.testing.expectEqual(Mode.confirming, app.mode);
    try std.testing.expectEqual(.cancel, app.question.selected);
    renderBoth(app);
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.editing, app.mode);
    try std.testing.expectEqualStrings(before, written(app, &test_after));
    // Esc goes back to the menu too, even with Delete focused.
    _ = key(app, .{ .named = .enter }, true);
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .esc }, true);
    try std.testing.expectEqual(Mode.editing, app.mode);
    try std.testing.expectEqualStrings(before, written(app, &test_after));
    // C and Enter delete it; the first page shows.
    _ = key(app, .{ .named = .enter }, true);
    _ = letter(app, 'c');
    _ = letter(app, 'c');
    _ = letter(app, 'z');
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqual(1, app.current().pages());
    try std.testing.expectEqual(0, app.page());
    try std.testing.expectEqualStrings("Power", app.current().buttons[0].label.slice());
    try std.testing.expectEqualStrings("Page Deleted", status(app, &line));
    // The last page stays, and says why.
    pickItem(app, .delete_page);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqualStrings("A remote keeps one page.", status(app, &line));
    // Delete Remote takes the TV; Sound moves up.
    pickItem(app, .delete_remote);
    try std.testing.expectEqual(Mode.confirming, app.mode);
    renderBoth(app);
    _ = letter(app, 'c');
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(1, app.remotes.count);
    try std.testing.expectEqualStrings("Sound", app.current().name.slice());
    try std.testing.expectEqualStrings("Remote Deleted", status(app, &line));
    pickItem(app, .delete_remote);
    try std.testing.expectEqualStrings("One remote always stays.", status(app, &line));
    const again = startSimulated(path);
    try std.testing.expectEqual(1, again.remotes.count);
    try std.testing.expectEqualStrings("Sound", again.remotes.remote(0).name.slice());
}

test "six remotes and four pages at most, and without a file the changes stay in memory" {
    const app = startSimulated(null);
    var line: [48]u8 = undefined;
    for (3..7) |number| {
        pickItem(app, .new_remote);
        // Esc keeps the name it was given.
        _ = key(app, .{ .named = .esc }, true);
        var name: [12]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&name, "Remote {d}", .{number}), app.current().name.slice());
    }
    pickItem(app, .new_remote);
    try std.testing.expectEqual(Mode.browse, app.mode);
    try std.testing.expectEqual(6, app.remotes.count);
    try std.testing.expectEqualStrings("The limit is 6 remotes.", status(app, &line));
    pickItem(app, .new_page);
    try std.testing.expectEqualStrings("Page Added, Not Saved", status(app, &line));
    pickItem(app, .new_page);
    pickItem(app, .new_page);
    pickItem(app, .new_page);
    try std.testing.expectEqual(4, app.current().pages());
    try std.testing.expectEqualStrings("The limit is 4 pages.", status(app, &line));
    renderBoth(app);
}

test "the Enter that asks answers nothing, held or let go, and other keys stay with the question" {
    const app = startSimulated(null);
    _ = letter(app, 'n');
    pickItem(app, .delete_page);
    try std.testing.expectEqual(Mode.confirming, app.mode);
    // C moves to Delete; the Enter that opened the question, still held, deletes nothing.
    _ = letter(app, 'c');
    try std.testing.expectEqual(.confirm, app.question.selected);
    _ = repeatKey(app, .{ .named = .enter });
    _ = key(app, .{ .named = .enter }, false);
    _ = letter(app, 'm');
    _ = key(app, .{ .named = .tab }, true);
    try std.testing.expectEqual(Mode.confirming, app.mode);
    try std.testing.expectEqual(2, app.current().pages());
    _ = key(app, .{ .named = .enter }, true);
    try std.testing.expectEqual(1, app.current().pages());
}

test "every view renders for the pictures" {
    for ([_]Infrared.Showing{
        .{ .slot = 3 },
        .{ .page = 1, .slot = 3 },
        .{ .remote = 1, .slot = 3 },
        .{ .slot = 3, .mode = .listening },
        .{ .slot = 3, .mode = .renaming },
        .{ .slot = 3, .mode = .captured },
        .{ .slot = 3, .mode = .editing, .item = .clear_button },
        .{ .page = 1, .mode = .confirming, .item = .delete_page },
        .{ .remote = 1, .mode = .confirming, .item = .delete_remote },
        .{ .mode = .confirming, .item = .clear_button },
        .{ .mode = .allowing },
        .{ .remote = 9, .page = 9, .slot = 9 },
    }) |wanted| {
        test_app.showing(std.testing.io, wanted);
        renderBoth(&test_app);
    }
    try std.testing.expectEqualStrings("Mute", test_app.remotes.remote(1).buttons[3].label.slice());
}

test "random keys and time keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x1a2b);
    const random = prng.random();
    const app = startSimulated(null);
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'f' }, .{ .character = 'x' },    .{ .character = 'z' }, .{ .character = 'c' },
        .{ .character = 'n' }, .{ .character = 'l' },    .{ .character = 'L' }, .{ .character = 'r' },
        .{ .character = 'm' }, .{ .named = .backspace }, .{ .named = .down },   .{ .named = .up },
        .{ .named = .right },  .{ .named = .enter },     .{ .named = .tab },    .{ .named = .esc },
    };
    var enter_down = false;
    for (0..4000) |_| {
        const choice = random.uintLessThan(usize, keys.len + 3);
        if (choice < keys.len) {
            const pressed = keys[choice];
            const down = random.uintLessThan(u8, 4) != 0;
            const was_learning = app.mode != .browse;
            const before = if (pressed == .named and pressed.named == .esc and was_learning) written(app, &test_before) else "";
            // Enter pressed while it is down is the keyboard repeating it.
            const repeat = down and enter_down and pressed == .named and pressed.named == .enter;
            if (app.handleKey(.{ .key = pressed, .down = down, .repeat = repeat }) == .quit) {
                try std.testing.expect(!was_learning);
                continue;
            }
            if (pressed == .named and pressed.named == .enter) enter_down = down;
            // Cancelled learning changes nothing.
            if (was_learning and app.mode == .browse and before.len > 0) try std.testing.expectEqualStrings(before, written(app, &test_after));
        } else {
            const sends = test_simulated.sends;
            app.tick(random.uintAtMost(u32, 400));
            // Held keys send repeats only while held.
            if (!enter_down) try std.testing.expectEqual(sends, test_simulated.sends);
        }
        if (!enter_down) try std.testing.expectEqual(null, app.hold);
        try std.testing.expect(app.remote < app.remotes.count);
        try std.testing.expect(app.page() < app.current().pages());
        try std.testing.expect(app.slot < per_page);
        try std.testing.expect((app.mode == .captured) == (app.captured != null));
        if (app.mode == .confirming) try std.testing.expect(app.item() == .delete_page or app.item() == .delete_remote or app.item() == .clear_button);
        renderBoth(app);
        // Esc leads out from every view: from a question to the menu, from learning, the menu
        // or a name to the buttons, then out.
        test_copy = app.*;
        var presses: usize = 1;
        while (key(&test_copy, .{ .named = .esc }, true) != .quit) : (presses += 1) try std.testing.expect(presses < 3);
    }
}

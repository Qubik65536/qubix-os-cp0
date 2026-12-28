//! The screens that remove an app and bring one back: the question, the password, how far the work is
//! and why it failed. The menus of Home and All Apps lead here. The work itself is in removal.zig.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const desktop = @import("desktop.zig");
const installed = @import("installed.zig");
const removal = @import("removal.zig");

const App = apps.App;
const Text = kit.Text;

/// How often to look how far the work is.
const step_ms = 100;
const max_path = 1024;
/// The longest question: 3 names and its own words.
const max_question = 400;
/// The largest desktop entry and picture that a copy has.
const max_file = 256 * 1024;

/// The entries of the menu of a removed app.
const Entry = enum {
    bring_back,
    delete_copy,

    fn label(self: Entry) []const u8 {
        return switch (self) {
            .bring_back => "Bring Back",
            .delete_copy => "Delete the Copy",
        };
    }
};

const menu_hints = [_]kit.widgets.Hint{
    .{ .key = "F/X", .action = "Move" },
    .{ .key = "Ent", .action = "Choose" },
    .{ .key = "Esc", .action = "Back" },
};

/// Where the work happens. The tests and pictures give their own.
pub const Place = struct {
    io: std.Io,
    environment: *const std.process.Environ.Map,
    tools: removal.Tools = .{},
    /// The program that checks the password.
    sudo: []const u8 = "sudo",
    /// The folder of the apps that Qubix installed.
    apps_folder: ?[]const u8 = null,
};

/// Too large for the stack, and it must not move.
pub const Removing = struct {
    place: Place,
    folder_buffer: [max_path]u8 = undefined,
    folder_length: ?usize = null,
    look: removal.Look = .{},
    job: removal.Job = .{},
    copies: removal.Copies = .{},
    password: kit.Password = .{},
    /// What All Apps shows of the copies.
    list: [removal.max_copies]App = undefined,
    pictures: [removal.max_copies]kit.picture.Picture = undefined,
    stage: Stage = .closed,
    /// The app that is on the screen, by its name and its key.
    name: Text(apps.max_name) = .{},
    key: Text(apps.max_id) = .{},
    /// An app that Qubix installed: the path of its program. Empty for an official one.
    program: Text(max_path) = .{},
    /// Its version when the question came.
    program_version: ?installed.Version = null,
    /// It was there before Qubix.
    was_before: bool = false,
    keeps_copy: bool = false,
    /// The copy that the menu is open for.
    copy: usize = 0,
    menu: kit.TabsState = .{ .vertical = true },
    question: kit.Confirmation = undefined,
    /// What the question says.
    message: Text(max_question) = .{},

    const Stage = enum {
        closed,
        /// The menu of a removed app.
        menu,
        /// Whether to remove the app, or to delete its copy.
        asking,
        asking_delete,
        /// The app is open and has to end first.
        ending,
        /// The job runs, or waits for the password.
        working,
        /// The job failed, and the screen says why.
        failed,
    };

    /// What the owner has to do.
    pub const Outcome = union(enum) {
        none,
        /// End the app with this key if it is open, and then call go.
        end: []const u8,
        /// An app went. The names last until the next removal.
        removed: []const u8,
        /// An app is back, with this key.
        returned: []const u8,
        /// A copy went, and nothing else changed.
        deleted: []const u8,
        /// An app stayed, as it isn't what Home showed. The key is the one that it had.
        outdated: []const u8,
    };

    /// Finds the copies. Call it once, where it stays.
    pub fn start(self: *Removing) void {
        if (removal.folderPath(self.place.environment, &self.folder_buffer)) |path| self.folder_length = path.len;
        self.readCopies();
    }

    fn folder(self: *const Removing) ?[]const u8 {
        return self.folder_buffer[0 .. self.folder_length orelse return null];
    }

    /// The tile of a copy: its own picture, or the icon of its category.
    fn tileOf(self: *Removing, loader: ?*kit.picture.Loader, index: usize, buffer: []u8) App {
        const copy = &self.copies.all()[index];
        var app: App = .{ .id = copy.id.get(), .name = copy.name.get() };
        var path_buffer: [max_path]u8 = undefined;
        const cwd = std.Io.Dir.cwd();
        if (removal.Copies.partPath(self.folder().?, copy, .entry, &path_buffer)) |path| {
            if (kit.paths.readFile(self.place.io, cwd, path, buffer)) |text| app.icon = desktop.iconIn(text) else |_| {}
        }
        const made = loader orelse return app;
        const path = removal.Copies.partPath(self.folder().?, copy, .picture, &path_buffer) orelse return app;
        const bytes = kit.paths.readFile(self.place.io, cwd, path, buffer) catch return app;
        self.pictures[index] = made.parse(bytes) catch return app;
        app.picture = &self.pictures[index];
        return app;
    }

    /// Reads the copies again, and their tiles.
    fn readCopies(self: *Removing) void {
        self.copies.load(self.place.io, &self.place.tools, self.folder() orelse return);
        if (self.copies.count == 0) return;
        const memory = std.heap.page_allocator;
        // Only needed now, so the memory goes back.
        const buffer = memory.alloc(u8, max_file) catch return;
        defer memory.free(buffer);
        const loader = memory.create(kit.picture.Loader) catch null;
        defer if (loader) |made| memory.destroy(made);
        if (loader) |made| made.* = .{};
        for (self.list[0..self.copies.count], 0..) |*app, index| app.* = self.tileOf(loader, index, buffer);
    }

    /// The removed apps with a copy, for the end of All Apps.
    pub fn removed(self: *const Removing) []const App {
        return self.list[0..self.copies.count];
    }

    /// Starts to find out whether an app can be removed, for its menu. canRemove has the answer. An
    /// app that comes with the system can't be.
    pub fn consider(self: *Removing, app: *const App) void {
        self.look.stop();
        self.key.set(app.key());
        self.program.length = 0;
        if (!app.isOfficial()) {
            if (app.kind == null and self.place.apps_folder != null) self.program.set(app.program orelse return);
            return;
        }
        var buffer: [max_path]u8 = undefined;
        var list_buffer: [max_path]u8 = undefined;
        // The Store keeps it there each time it is opened.
        const store_list = kit.paths.state(self.place.environment, "store/registry.json", &list_buffer) orelse "";
        self.look.start(self.place.io, self.place.tools, removal.entryPath(self.place.environment, app.id, &buffer) orelse return, store_list);
    }

    /// The menu has closed, and nothing was chosen.
    pub fn forget(self: *Removing) void {
        if (self.stage == .closed) self.look.stop();
    }

    /// Whether the app that was considered last can be removed.
    pub fn canRemove(self: *const Removing) bool {
        return self.program.length > 0 or self.look.answer() != null;
    }

    pub fn isOpen(self: *const Removing) bool {
        return self.stage != .closed;
    }

    fn askWith(self: *Removing, stage: Stage, confirm: []const u8) void {
        self.stage = stage;
        self.question = .init(.{ .message = self.message.get(), .confirm_label = confirm, .cancel_label = "Keep", .default_choice = .cancel });
    }

    /// Asks with what goes now: the package of an official app, and the other apps that it has. The job compares both before
    /// anything goes. An app that has changed since the last question is asked about again.
    fn askToRemove(self: *Removing, has_changed: bool) void {
        const is_own = self.program.length > 0;
        const facts = &self.look.facts;
        self.keeps_copy = !is_own and (self.was_before or !self.look.is_offered);
        // With a long package and other apps the question fills the screen. The user has just chosen the app.
        var name: Text(40) = .{};
        name.setSentence(self.name.get());
        var also: [128]u8 = undefined;
        var package: [96]u8 = undefined;
        self.message.print("{s}Remove {s}?{s}{s}{s}{s}", .{
            if (has_changed) "It has changed. " else "",
            name.get(),
            if (is_own or facts.other_apps == 0) "" else std.fmt.bufPrint(&also, " {d} more {s} with it: {s}.", .{ facts.other_apps, if (facts.other_apps == 1) "app goes" else "apps go", facts.other_names.get() }) catch unreachable,
            if (is_own) "" else std.fmt.bufPrint(&package, " The package is {s}.", .{facts.package.get()}) catch unreachable,
            // The first question said this already.
            if (is_own or has_changed) "" else " It goes from the stock launcher too.",
            if (is_own) "" else if (self.keeps_copy) " All Apps keeps a copy." else " The Store has it.",
        });
        self.askWith(.asking, "Remove");
    }

    /// Asks whether to remove the app that was considered last. One from before Qubix gets a copy, and so
    /// does one that the Store doesn't have, such as one that came from a file.
    pub fn ask(self: *Removing, app: *const App, was_before: bool) void {
        if (!self.canRemove()) return;
        var buffer: [apps.max_name]u8 = undefined;
        self.name.set(app.title(&buffer));
        self.was_before = was_before;
        self.program_version = if (self.program.length > 0) (if (removal.ownAt(self.place.io, self.program.get())) |own| own.version else null) else null;
        self.askToRemove(false);
    }

    /// The job found another version of the app than the question was about, and has touched nothing. Asks about that one. False
    /// when there is none to ask about.
    fn askAgain(self: *Removing) bool {
        const failure = self.job.failure orelse return false;
        switch (failure) {
            error.ChangedApp => {
                const own = removal.ownAt(self.place.io, self.program.get()) orelse return false;
                self.program_version = own.version;
                var buffer: [apps.max_name]u8 = undefined;
                const now: App = .{ .name = self.key.get(), .own_title = own.title.get() };
                self.name.set(now.title(&buffer));
            },
            error.ChangedPackage => {
                const facts = &self.job.repacked.facts;
                // Whether the Store has another package isn't known, so that one gets a copy.
                if (!std.mem.eql(u8, facts.package.get(), self.look.facts.package.get())) self.look.is_offered = false;
                self.look.facts = facts.*;
            },
            else => return false,
        }
        self.askToRemove(true);
        return true;
    }

    fn askToDelete(self: *Removing) void {
        self.message.print("Delete the copy of {s}? Then it can't come back from here.", .{self.name.get()});
        self.askWith(.asking_delete, "Delete");
    }

    /// Opens the menu of a removed app, by its index in removed.
    pub fn openMenu(self: *Removing, index: usize) void {
        self.copy = index;
        self.name.set(self.list[index].name);
        self.key.set(self.list[index].key());
        self.menu.selected = 0;
        self.stage = .menu;
    }

    /// The entries that make sense for the copy. One of an app that is installed again can only go.
    fn entries(self: *const Removing) []const Entry {
        const copy = &self.copies.all()[self.copy];
        if (copy.is_busy) return &.{};
        return if (copy.is_installed) &.{.delete_copy} else &.{ .bring_back, .delete_copy };
    }

    fn close(self: *Removing) void {
        self.password.close();
        self.look.stop();
        self.stage = .closed;
    }

    /// Starts the work, once the app has ended.
    pub fn go(self: *Removing) void {
        const io = self.place.io;
        self.stage = .working;
        if (self.program.length > 0) return self.job.beginOwn(io, self.place.apps_folder.?, .{
            .program = self.program.get(),
            .name = self.key.get(),
            .title = self.name.get(),
            .version = self.program_version,
        });
        var buffer: [max_path]u8 = undefined;
        self.job.begin(io, self.place.tools, self.folder(), .{
            .entry = removal.entryPath(self.place.environment, self.key.get(), &buffer) orelse "",
            .name = self.name.get(),
            .id = self.key.get(),
            .keeps_copy = self.keeps_copy,
            .shown = self.look.facts,
        });
    }

    fn deleteCopy(self: *Removing) Outcome {
        const package = self.copies.all()[self.copy].package;
        removal.deleteCopy(self.place.io, self.folder().?, package.get()) catch |err| {
            const reason = removal.describe(err);
            self.job.message.set(reason.message);
            self.job.note.set(reason.note);
            self.stage = .failed;
            return .none;
        };
        self.close();
        self.readCopies();
        return .{ .deleted = self.name.get() };
    }

    /// Looks whether the job wants the password or has ended.
    fn follow(self: *Removing) Outcome {
        if (self.stage != .working) return .none;
        const is_return = self.job.kind == .bring_back;
        switch (self.job.phase) {
            .locked => if (!self.password.isOpen()) self.password.open(self.place.io, .{ .sudo = self.place.sudo }, "{s} {s} needs your password.", .{ if (is_return) "Installing" else "Removing", self.name.get() }),
            .done => {
                self.close();
                self.readCopies();
                return if (is_return) .{ .returned = self.key.get() } else .{ .removed = self.name.get() };
            },
            .failed => {
                self.stage = .failed;
                self.readCopies();
                if (is_return) return .none;
                _ = self.askAgain();
                return .{ .outdated = self.key.get() };
            },
            .cancelled => self.close(),
            else => {},
        }
        return .none;
    }

    /// Takes every key while it is open.
    pub fn handleKey(self: *Removing, event: kit.KeyEvent) Outcome {
        const is_press = event.phase() == .press;
        switch (self.stage) {
            .closed, .ending => {},
            .menu => {
                const shown = self.entries();
                if (is_press and event.is(.esc)) self.close() else if (is_press and event.is(.enter) and shown.len > 0) switch (shown[self.menu.selected]) {
                    .bring_back => {
                        self.stage = .working;
                        self.job.beginBringBack(self.place.io, self.place.tools, self.folder(), &self.copies.all()[self.copy]);
                        return self.follow();
                    },
                    .delete_copy => self.askToDelete(),
                } else _ = self.menu.handleKey(event, shown.len);
            },
            .asking => switch (self.question.handleKey(event)) {
                .pending => {},
                .cancelled => self.close(),
                .confirmed => {
                    self.look.stop();
                    self.stage = .ending;
                    return .{ .end = self.key.get() };
                },
            },
            .asking_delete => switch (self.question.handleKey(event)) {
                .pending => {},
                .cancelled => self.stage = .menu,
                .confirmed => return self.deleteCopy(),
            },
            .working => if (self.password.isOpen()) {
                if (self.password.handleKey(event) != .cancelled) return .none;
                if (self.password.wasLeft()) self.job.cancel() else self.job.refuse(self.password.reason());
                return self.follow();
            } else if (is_press and event.is(.esc)) {
                self.job.cancel();
                return self.follow();
            },
            .failed => if (is_press and (event.is(.esc) or event.is(.enter))) self.close(),
        }
        return .none;
    }

    /// Home, the lock screen or another program covers the screen: what was typed of the password goes.
    pub fn leave(self: *Removing) void {
        if (self.password.isOpen()) self.password.leave();
    }

    /// Power comes over it by itself, when the battery is empty. A password that was half typed goes, as behind the lock screen, and a
    /// question starts over: the keys that close Power must not say yes to what they uncover.
    pub fn cover(self: *Removing) void {
        self.leave();
        if (self.stage == .asking or self.stage == .asking_delete) self.question.selected = .cancel;
    }

    /// Goes back to the screen behind it, but for work that can't stop.
    pub fn dismiss(self: *Removing) void {
        if (self.stage == .working) {
            self.job.cancel();
            if (self.job.isBusy()) return;
        }
        if (self.stage != .ending) self.close();
    }

    /// Qubix quits. A running apt goes on by itself.
    pub fn stop(self: *Removing) void {
        self.close();
        self.job.leave();
    }

    /// The states that the pictures show.
    pub const Sample = enum { question, copying, password, failed, copy_menu, copy_question };

    /// Shows a state without any work, for a picture: for this app, and with these removed ones.
    pub fn showSample(self: *Removing, state: Sample, app: *const App, gone: []const App) void {
        for (gone, 0..) |removed_app, index| {
            self.list[index] = removed_app;
            self.copies.list[index] = .{ .size = 3 << 20 };
        }
        self.copies.count = gone.len;
        self.look.result = {};
        self.look.facts = .{ .package = .init("dice-cup") };
        self.name.set(app.name);
        self.job.kind = .remove;
        switch (state) {
            .question => self.ask(app, true),
            .copying => {
                self.stage = .working;
                self.job.phase = .copying;
                self.job.copied.store(45, .release);
            },
            .password => {
                self.stage = .working;
                self.job.phase = .locked;
                self.password.open(self.place.io, .{ .user = "sample" }, "Removing {s} needs your password.", .{app.name});
                self.password.showTyped(false);
            },
            .failed => {
                self.stage = .failed;
                self.job.message.set("Another app needs it.");
                self.job.note.set("Tide Alarm would go too. Remove that one first.");
            },
            .copy_menu => self.openMenu(0),
            .copy_question => {
                self.openMenu(0);
                self.menu.selected = 1;
                self.askToDelete();
            },
        }
    }

    pub fn tickInterval(self: *const Removing) ?u32 {
        if (self.look.isRunning()) return step_ms;
        if (self.stage != .working) return null;
        return if (self.password.isOpen()) self.password.tickInterval() else step_ms;
    }

    pub fn tick(self: *Removing, elapsed_ms: u32) Outcome {
        _ = self.look.step();
        if (self.stage != .working) return .none;
        if (self.password.isOpen()) {
            if (self.password.tick(elapsed_ms) == .allowed) self.job.unlock();
        } else if (self.job.isBusy()) self.job.step();
        return self.follow();
    }

    /// What the job does now.
    fn caption(self: *const Removing, b: kit.Builder) []const u8 {
        const percent = self.job.percent();
        return switch (self.job.phase) {
            .copying => b.format("Making a Copy {d}%", .{percent}),
            .running => if (self.job.kind == .remove_own) "Removing" else b.format("{d}% is done. It can't stop now.", .{percent}),
            // apt alone takes 18 seconds on the device.
            else => "The package check takes up to 30 s.",
        };
    }

    fn header(self: *const Removing, b: kit.Builder) kit.Element {
        const size = self.copies.all()[self.copy].size;
        return b.row(.{
            self.list[self.copy].iconOn(b, .background),
            b.column(.{
                b.text(self.name.get()).ellipsis().color(.name),
                b.text(if (size < 1 << 20) "Removed, with a Copy" else b.format("Removed, Copy {d} MB", .{size >> 20})),
            }).grow(),
        }).gap(.medium).alignment(.center).paddingX(.small).paddingBottom(.small);
    }

    fn body(self: *const Removing, b: kit.Builder) kit.Element {
        const content = switch (self.stage) {
            .menu, .asking_delete => content: {
                var labels: [2][]const u8 = undefined;
                const shown = self.entries();
                for (shown, labels[0..shown.len]) |entry, *label| label.* = entry.label();
                break :content if (shown.len > 0) b.menu(&self.menu, labels[0..shown.len]).fillWidth() else b.text("apt still works on this app. Look again later.").wrap();
            },
            .working => if (self.password.isOpen()) b.box() else b.progress(self.job.percent(), .{ .caption = self.caption(b) }),
            .failed => b.column(.{
                b.text(self.job.message.get()).wrap().color(.highlight),
                b.text(self.job.note.get()).wrap().color(.name),
            }).gap(.medium),
            .closed, .asking, .ending => b.box(),
        };
        return switch (self.stage) {
            // As the menu of an app that is there.
            .menu, .asking_delete => b.column(.{ self.header(b), content }),
            else => b.column(.{ b.text(self.name.get()).ellipsis().color(.name), content }).gap(.large).padding(.medium).grow(),
        };
    }

    pub fn view(self: *const Removing, b: kit.Builder) kit.Screen {
        const is_removal = switch (self.stage) {
            .menu, .asking_delete => false,
            .working, .failed => self.job.kind != .bring_back,
            .closed, .asking, .ending => true,
        };
        const shown = self.body(b);
        return .{
            .title = if (self.stage == .menu or self.stage == .asking_delete) b.format("All Apps / {s}", .{self.name.get()}) else if (is_removal) "Remove" else "Bring Back",
            .body = shown,
            .hints = switch (self.stage) {
                .menu => .of(&menu_hints),
                .working => if (self.password.isOpen()) self.password.hints() else if (self.job.canCancel()) .of(&.{.{ .key = "Esc", .action = "Cancel" }}) else .{},
                .failed => .of(&.{.{ .key = "Esc", .action = "Back" }}),
                else => .{},
            },
            .modal = if (self.stage == .asking or self.stage == .asking_delete) b.dialog(&self.question) else null,
            .sheet = if (self.stage == .working and self.password.isOpen()) .{ .over = shown, .content = self.password.content(b.frame) } else null,
        };
    }
};

const testing = std.testing;
const builtin = @import("builtin");
const Power = @import("power.zig").Power;
const System = @import("system.zig").System;

// Too large for the stack.
var fake: removal.Fake = .{};
var test_removing: Removing = undefined;
var test_environment: std.process.Environ.Map = undefined;

const tide: App = .{ .id = "official:tide-table", .name = "Tide Table", .program = "/opt/tide/tide", .foreign = true };
const with_tide = apps.bundled ++ [_]App{tide};

/// The apps of the stand-in system: the official one is there as long as its desktop entry is.
fn installedNow() []const App {
    return if (fake.has("root/usr/share/APPLaunch/applications/tide-table.desktop")) &with_tide else &apps.bundled;
}

fn send(system: *System, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    const action = system.handleKey(.{ .key = key, .down = true });
    _ = system.handleKey(.{ .key = key, .down = false });
    return action;
}

fn tap(system: *System, named: kit.NamedKey) void {
    _ = send(system, .{ .named = named });
}

/// Lets time pass until the screen waits for a key, or is closed.
fn wait(system: *System) !void {
    for (0..6000) |_| {
        const interval = system.removing.?.tickInterval() orelse return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
        system.tick(interval);
    }
    return error.TooSlow;
}

/// Opens the menu of an app in All Apps and chooses its last entry, which is Remove once the look has
/// ended.
fn chooseRemove(system: *System) !void {
    system.screen = .all;
    system.all.select(&system.home.layout, tide.id);
    tap(system, .tab);
    try wait(system);
    // Up from the first entry leads to the last.
    tap(system, .up);
    tap(system, .enter);
}

test "an official app goes after the question and the password, and its copy brings it back off Home" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    try test_environment.put("HOME", fake.path);
    try test_environment.put("QUBIX_DESKTOP_ENTRIES", "/usr/share/APPLaunch/applications");
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .tools = fake.tools, .sudo = try fake.program("sudo.sh", "cat > /dev/null; touch allowed") } };
    test_removing.start();
    defer test_removing.stop();
    var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .reload_apps = installedNow };
    const all_count = with_tide.len;

    // Keep is selected, so a fresh Enter keeps the app.
    try chooseRemove(&system);
    try testing.expect(test_removing.stage == .asking);
    try testing.expect(std.mem.indexOf(u8, test_removing.message.get(), "All Apps keeps a copy") != null);
    // One that came after Qubix goes without a copy only if the Store's list has it.
    test_removing.ask(&tide, false);
    try testing.expect(test_removing.keeps_copy);
    test_removing.look.is_offered = true;
    test_removing.ask(&tide, false);
    try testing.expect(!test_removing.keeps_copy);
    tap(&system, .enter);
    try testing.expect(!test_removing.isOpen() and system.screen == .all);
    try testing.expect(fake.has("root/opt/tide/tide"));

    // An open app ends first.
    system.left(.home, 5, &.{.{ .id = 5, .path = tide.program.?, .argument = null, .name = tide.id, .foreign = true, .preview = null, .memory_kib = null }});
    tap(&system, .esc);
    try chooseRemove(&system);
    tap(&system, .left);
    tap(&system, .right);
    try testing.expectEqual(5, send(&system, .{ .named = .enter }).end.program);
    try testing.expect(test_removing.stage == .ending);
    system.left(.quit, 5, &.{});
    try wait(&system);
    try testing.expect(test_removing.password.isOpen());
    try testing.expect(fake.has("root/opt/tide/tide"));
    for ("tide") |character| _ = send(&system, .{ .character = character });
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(!test_removing.isOpen());
    try testing.expect(!fake.has("root/opt/tide/tide"));
    try testing.expectEqual(null, system.home.find(tide.id));

    // It is the last one in All Apps now, and selected. Enter opens its menu.
    try testing.expectEqual(1, system.all.removed.len);
    try testing.expectEqual(all_count - 1, system.all.selected);
    try testing.expectEqualStrings("Tide Table", system.all.app(&system.home.layout).name);
    try testing.expect(send(&system, .{ .named = .enter }) == .none);
    try testing.expect(test_removing.stage == .menu);
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(!test_removing.isOpen());
    try testing.expect(fake.has("root/opt/tide/tide"));
    try testing.expectEqual(0, system.all.removed.len);
    const index = system.home.layout.find(tide.id).?;
    try testing.expect(system.home.layout.before.isSet(index) and system.home.layout.placeOf(index) == null);
}

/// The apps folder of a test, and the apps that Home finds in it.
const Own = struct {
    var found: installed.Installed = .{};
    var arena: std.heap.ArenaAllocator = undefined;

    fn list() []const App {
        found.load(arena.allocator(), testing.io, &test_environment);
        return found.all();
    }

    fn install(directory: std.Io.Dir, name: []const u8) !void {
        try directory.createDirPath(testing.io, "apps/wave-log");
        var buffer: [80]u8 = undefined;
        try directory.writeFile(testing.io, .{ .sub_path = "apps/wave-log/app.conf", .data = try std.fmt.bufPrint(&buffer, "name = {s}\n", .{name}) });
        try directory.writeFile(testing.io, .{ .sub_path = "apps/wave-log/" ++ installed.program_name, .data = "program", .flags = .{ .permissions = .executable_file } });
    }

    fn remove(system: *System, key: []const u8) !void {
        system.screen = .all;
        system.all.select(&system.home.layout, key);
        tap(system, .tab);
        tap(system, .up);
        tap(system, .enter);
        try testing.expect(system.removing.?.stage == .asking);
        tap(system, .right);
    }
};

test "a pipe in place of the entry or the picture of a copy holds nothing up, and the tile has a plain icon" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    try test_environment.put("HOME", fake.path);
    const dir = fake.directory.dir;
    const removed = ".local/share/qubix/removed/";
    for ([_][]const u8{ "both", "linked", "whole" }) |name| {
        var path: [128]u8 = undefined;
        try dir.createDirPath(testing.io, try std.fmt.bufPrint(&path, removed ++ "{s}", .{name}));
        var info: [256]u8 = undefined;
        const digest: [64]u8 = @splat('0');
        try dir.writeFile(testing.io, .{ .sub_path = try std.fmt.bufPrint(&path, removed ++ "{s}/info", .{name}), .data = try std.fmt.bufPrint(&info, "package = {0s}\nversion = 1.0\nname = {0s}\nid = official:{0s}\nsize = 1\nsha256 = {1s}\n", .{ name, &digest }) });
        try dir.writeFile(testing.io, .{ .sub_path = try std.fmt.bufPrint(&path, removed ++ "{s}/copy.deb", .{name}), .data = "x" });
    }
    const entry = "[Desktop Entry]\nName=Whole\nCategories=Game;\n";
    try dir.writeFile(testing.io, .{ .sub_path = removed ++ "whole/app.desktop", .data = entry });
    var paths: [2][std.fs.max_path_bytes]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(testing.io, &.{
        try std.fmt.bufPrint(&paths[0], "{s}/" ++ removed ++ "both/app.desktop", .{fake.path}),
        try std.fmt.bufPrint(&paths[1], "{s}/" ++ removed ++ "both/picture", .{fake.path}),
    });
    try dir.symLink(testing.io, "../both/app.desktop", removed ++ "linked/app.desktop", .{});
    try dir.symLink(testing.io, "../both/picture", removed ++ "linked/picture", .{});
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .tools = fake.tools } };
    test_removing.start();
    defer test_removing.stop();
    try pipes.expectNoWait();
    try testing.expectEqual(3, test_removing.removed().len);
    const plain: App = .{ .id = "", .name = "" };
    for (test_removing.removed()[0..2]) |app| try testing.expect(app.picture == null and app.icon == plain.icon);
    try testing.expectEqualStrings("whole", test_removing.removed()[2].name);
    try testing.expectEqual(desktop.iconIn(entry), test_removing.removed()[2].icon);
    try testing.expect(test_removing.removed()[2].icon != plain.icon);
}

test "an app that another one replaced during the question stays, and Home shows what is there now" {
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    Own.arena = .init(testing.allocator);
    defer Own.arena.deinit();
    const apps_folder = try std.fs.path.join(Own.arena.allocator(), &.{ try directory.dir.realPathFileAlloc(testing.io, ".", Own.arena.allocator()), "apps" });
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    try test_environment.put("QUBIX_APPS", apps_folder);
    Own.found = .{};
    Own.found.findBundled(Own.arena.allocator(), testing.io, null);
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .apps_folder = apps_folder } };
    defer test_removing.stop();
    try Own.install(directory.dir, "wave-log");
    var system: System = .{ .home = .init(Own.list()), .removing = &test_removing, .reload_apps = Own.list };

    try Own.remove(&system, "wave-log");
    try directory.dir.rename("apps/wave-log", directory.dir, "old", testing.io);
    try Own.install(directory.dir, "tide-log");
    tap(&system, .enter);
    try wait(&system);
    // It is no app of this name, and Home shows none in a folder of another name.
    try testing.expect(test_removing.stage == .failed);
    try testing.expectEqualStrings("The folder of the app was changed.", test_removing.job.message.get());
    tap(&system, .esc);
    try testing.expect(system.home.find("wave-log") == null and system.home.find("tide-log") == null);

    // Another version of the app came during the question. It stays, and there is a new question about it.
    try Own.install(directory.dir, "wave-log");
    _ = system.home.show(Own.list());
    try Own.remove(&system, "wave-log");
    try directory.dir.writeFile(testing.io, .{ .sub_path = "apps/wave-log/app.conf", .data = "name = wave-log\ntitle = Waves\n" });
    try directory.dir.writeFile(testing.io, .{ .sub_path = "apps/wave-log/notes", .data = "mine" });
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(test_removing.stage == .asking);
    try testing.expectEqualStrings("It has changed. Remove Waves?", test_removing.message.get());
    _ = try directory.dir.statFile(testing.io, "apps/wave-log/notes", .{});
    // Enter keeps it, as Keep is selected again.
    tap(&system, .enter);
    try testing.expect(!test_removing.isOpen() and system.home.find("wave-log") != null);

    // Asked about this one, it goes.
    try Own.remove(&system, "wave-log");
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(!test_removing.isOpen() and system.home.find("wave-log") == null);
    try testing.expectError(error.FileNotFound, directory.dir.statFile(testing.io, "apps/wave-log", .{}));
}

test "the question names the package and the other apps, and asks again when they change" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.directory.dir.writeFile(testing.io, .{ .sub_path = "allowed", .data = "" });
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    try test_environment.put("HOME", fake.path);
    try test_environment.put("QUBIX_DESKTOP_ENTRIES", "/usr/share/APPLaunch/applications");
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .tools = fake.tools, .sudo = "false" } };
    test_removing.start();
    defer test_removing.stop();
    var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .reload_apps = installedNow };
    try chooseRemove(&system);
    try testing.expectEqualStrings("Remove Tide Table? The package is tide-table. It goes from the stock launcher too. All Apps keeps a copy.", test_removing.message.get());

    // An update of the package brought another app during the question.
    try fake.addEntry("tide-alarm", "Tide Alarm");
    tap(&system, .right);
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(test_removing.stage == .asking);
    try testing.expectEqualStrings("It has changed. Remove Tide Table? 1 more app goes with it: Tide Alarm. The package is tide-table. All Apps keeps a copy.", test_removing.message.get());
    try testing.expect(fake.has("root/opt/tide/tide") and !fake.has("apt-commands"));
    // Another one, and this time the Store has the app.
    try fake.addEntry("tide-map", "Tide Map");
    test_removing.look.is_offered = true;
    tap(&system, .right);
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(std.mem.indexOf(u8, test_removing.message.get(), " 2 more apps go with it: Tide Alarm, Tide Map.") != null);
    // Asked about all of it, it goes.
    tap(&system, .right);
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(!test_removing.isOpen() and !fake.has("root/opt/tide/tide"));
}

/// What the system shows, or Power alone.
const Frame = struct {
    var canvas: kit.Canvas = .{};
    var bytes: [2][kit.max_frame_size]u8 = undefined;

    fn take(index: usize, system: *const System, alone: ?*const Power) []const u8 {
        const theme = kit.BuiltInTheme.default.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        canvas.clear(theme.background);
        if (alone) |power| kit.ui.draw(power, &canvas, context) else system.render(&canvas, context);
        const size = canvas.frameSize();
        canvas.encodeRgb565(bytes[index][0..size]);
        return bytes[index][0..size];
    }

    /// Whether the box of a question fills the last row of the screen, so that a part of it is cut off.
    fn boxReachesEdge(system: *const System) bool {
        const place = 2 * ((kit.height - 1) * kit.width + kit.width / 2);
        const last = take(0, system, null)[place..][0..2].*;
        canvas.clear(kit.BuiltInTheme.default.load().tile);
        canvas.encodeRgb565(bytes[1][0..canvas.frameSize()]);
        return std.mem.eql(u8, &last, bytes[1][0..2]);
    }

    fn showsPower(system: *const System, power: *const Power) bool {
        return std.mem.eql(u8, take(0, system, null), take(1, system, power));
    }
};

test "the longest question fits the screen" {
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    // As long as they can be.
    const long: App = .{ .id = "official:long", .name = "An App That Has the Longest Name That Any Official App Could Have", .program = "/opt/long", .foreign = true };
    const list = apps.bundled ++ [_]App{long};
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment } };
    test_removing.look.result = {};
    test_removing.look.facts = .{ .package = .init("a-package-that-has-the-longest-name-that-any-of-them-could-have-"), .other_apps = 12 };
    test_removing.look.facts.other_names.set("Another App With a Name, And One More App");
    const system: System = .{ .home = .init(&list), .removing = &test_removing };
    for ([_]bool{ false, true }) |is_offered| for ([_]bool{ false, true }) |has_changed| {
        test_removing.look.is_offered = is_offered;
        test_removing.ask(&long, false);
        test_removing.askToRemove(has_changed);
        try testing.expect(!Frame.boxReachesEdge(&system));
    };
    test_removing.message.set(std.mem.asBytes(&@as([max_question / 5][5]u8, @splat("word ".*))));
    test_removing.askWith(.asking, "Remove");
    try testing.expect(Frame.boxReachesEdge(&system));
}

test "behind the count and the reason of an empty battery no key says yes to removing an app" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    for ([_]bool{ false, true }) |is_remove_selected| {
        try fake.init();
        defer fake.deinit();
        try fake.directory.dir.writeFile(testing.io, .{ .sub_path = "allowed", .data = "" });
        test_environment = .init(testing.allocator);
        defer test_environment.deinit();
        try test_environment.put("HOME", fake.path);
        try test_environment.put("QUBIX_DESKTOP_ENTRIES", "/usr/share/APPLaunch/applications");
        test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .tools = fake.tools, .sudo = "false" } };
        test_removing.start();
        defer test_removing.stop();
        var power: Power = .{ .io = testing.io, .program = null };
        var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .power = &power, .reload_apps = installedNow };
        try chooseRemove(&system);
        if (is_remove_selected) tap(&system, .right);
        try testing.expect(system.batteryEmpty() and power.isNews());
        // Linux was asked, and its answer takes a while. No service has the display.
        power.stage = .leaving;
        try testing.expect(Frame.showsPower(&system, &power));
        for ([_]kit.NamedKey{ .enter, .right, .enter, .esc, .tab, .home, .space }) |named| tap(&system, named);
        for ("cap3") |character| _ = send(&system, .{ .character = character });
        try testing.expect(test_removing.stage == .asking and power.isEnding());
        // It refuses.
        power.stage = .failed;
        try testing.expect(Frame.showsPower(&system, &power));
        tap(&system, .right);
        try testing.expect(power.isNews());
        // Two presses of Enter that waited: one closes the reason, and the other keeps the app.
        tap(&system, .enter);
        try testing.expect(!power.isOpen() and test_removing.stage == .asking);
        tap(&system, .enter);
        try testing.expect(!test_removing.isOpen() and fake.has("root/opt/tide/tide") and !fake.has("apt-commands"));
        // Holding Esc leaves the question behind the count, and Home is there after it.
        try chooseRemove(&system);
        power.stage = .leaving;
        _ = system.handleKey(.{ .key = .{ .named = .esc }, .down = true });
        system.tick(3000);
        _ = system.handleKey(.{ .key = .{ .named = .esc }, .down = false });
        try testing.expect(!test_removing.isOpen() and system.screen == .home and power.isEnding());
    }
}

test "why an empty battery turned nothing off shows over each screen of Remove, which is there again after it" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    for (std.enums.values(Removing.Sample)) |sample| for ([_]kit.NamedKey{ .esc, .enter }) |key| {
        test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment } };
        var power: Power = .{ .io = testing.io, .program = null };
        var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .power = &power };
        test_removing.showSample(sample, &tide, &.{tide});
        defer test_removing.password.close();
        var before: [kit.max_frame_size]u8 = undefined;
        const shown = Frame.take(0, &system, null);
        @memcpy(before[0..shown.len], shown);
        try testing.expect(system.batteryEmpty());
        try testing.expect(Frame.showsPower(&system, &power));
        // A job that ends meanwhile says so afterwards.
        system.message = .say("Tide Table", " is removed.");
        system.tick(60_000);
        try testing.expect(Frame.showsPower(&system, &power));
        tap(&system, key);
        try testing.expect(!power.isOpen() and test_removing.isOpen());
        try testing.expect(system.message != null);
        system.message = null;
        // What was typed of a password is gone, which shows.
        if (sample != .password) try testing.expectEqualSlices(u8, before[0..shown.len], Frame.take(0, &system, null));
    };
}

test "a password that was half typed goes when an empty battery covers it" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment } };
    var power: Power = .{ .io = testing.io, .program = null };
    var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .power = &power };
    test_removing.showSample(.password, &tide, &.{});
    defer test_removing.password.close();
    // The sample has some letters already.
    const typed = test_removing.password.count;
    for ("tide") |character| _ = send(&system, .{ .character = character });
    try testing.expectEqual(typed + 4, test_removing.password.count);
    try testing.expect(system.batteryEmpty());
    try testing.expectEqual(0, test_removing.password.count);
    for ("tide") |character| _ = send(&system, .{ .character = character });
    tap(&system, .esc);
    try testing.expect(test_removing.password.isOpen() and test_removing.password.count == 0);
}

test "without the password nothing changes, and an app of the system offers no Remove" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    test_environment = .init(testing.allocator);
    defer test_environment.deinit();
    try test_environment.put("HOME", fake.path);
    try test_environment.put("QUBIX_DESKTOP_ENTRIES", "/usr/share/APPLaunch/applications");
    test_removing = .{ .place = .{ .io = testing.io, .environment = &test_environment, .tools = fake.tools, .sudo = "false" } };
    test_removing.start();
    defer test_removing.stop();
    var system: System = .{ .home = .init(&with_tide), .removing = &test_removing, .reload_apps = installedNow };
    tap(&system, .tab);
    try testing.expect(system.home.mode == .menu and !test_removing.canRemove());
    tap(&system, .esc);
    try chooseRemove(&system);
    tap(&system, .right);
    tap(&system, .enter);
    try wait(&system);
    try testing.expect(test_removing.password.isOpen());
    tap(&system, .esc);
    try testing.expect(!test_removing.isOpen());
    try testing.expect(fake.has("root/opt/tide/tide"));
    try testing.expectEqual(0, system.all.removed.len);
    try testing.expect(system.home.find(tide.id) != null);
}

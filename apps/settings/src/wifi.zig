//! The Wi-Fi networks: those in range and those that this device knows. Enter joins one, and Tab has the
//! rest: leave it, forget it, or join a hidden one. NetworkManager does the work, through nmcli.
//!
//! A new network is added without its password. nmcli gets that on its standard input when it joins, and
//! NetworkManager keeps it. So it is in no argument, which others could read. A network that can't be
//! joined is taken away again.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const changes = @import("change.zig");
const Change = changes.Change;

const max_networks = 48;
/// How many known networks are looked at, as each is an argument.
const max_known = 40;
const read_ms = 10_000;
/// A scan takes some seconds.
const scan_ms = 20_000;
/// nmcli waits this long for a network, and the change a little longer.
const join_seconds = "40";
const join_ms = 45_000;
const poll_ms = 100;
/// How long a message stays.
const message_ms = 5000;
const min_password = 8;
/// A WPA password has up to 63 characters, or 64 as a key in hex.
const max_password = 64;

const Security = enum {
    open,
    /// WPA with a password, and with WPA3 alone.
    wpa,
    wpa3,
    /// Open, but encrypted.
    enhanced,
    /// A name and a password for each person, as in offices.
    login,
    /// Too old: anyone can read it.
    wep,

    /// Reads nmcli's words, such as "WPA2 WPA3" or "WPA2 802.1X".
    fn parse(text: []const u8) Security {
        const has = struct {
            fn has(words: []const u8, word: []const u8) bool {
                return std.mem.indexOf(u8, words, word) != null;
            }
        }.has;
        if (has(text, "802.1X")) return .login;
        if (has(text, "WPA1") or has(text, "WPA2")) return .wpa;
        if (has(text, "WPA3")) return .wpa3;
        if (has(text, "OWE")) return .enhanced;
        if (has(text, "WEP")) return .wep;
        return .open;
    }

    /// Reads the protection that a saved network asks for. One without a line for it is open.
    fn ofSaved(management: []const u8) Security {
        const known = [_]struct { []const u8, Security }{ .{ "wpa-psk", .wpa }, .{ "sae", .wpa3 }, .{ "owe", .enhanced }, .{ "wpa-eap", .login }, .{ "wpa-eap-suite-b-192", .login }, .{ "none", .wep }, .{ "ieee8021x", .wep } };
        for (known) |pair| if (std.mem.eql(u8, management, pair[0])) return pair[1];
        return .open;
    }

    /// What tells two networks with the same name apart.
    fn label(self: Security) []const u8 {
        return switch (self) {
            .open, .enhanced => "Open ",
            .wpa => "WPA2 ",
            .wpa3 => "WPA3 ",
            .login => "Login ",
            .wep => "Old ",
        };
    }

    /// What nmcli calls it for a new network, or null for none.
    fn keyManagement(self: Security) ?[]const u8 {
        return switch (self) {
            .wpa => "wpa-psk",
            .wpa3 => "sae",
            .enhanced => "owe",
            .open, .login, .wep => null,
        };
    }

    fn needsPassword(self: Security) bool {
        return self == .wpa or self == .wpa3;
    }
};

pub const Network = struct {
    ssid: kit.Text(32) = .{},
    /// NetworkManager's name for it, once this device knows it.
    uuid: kit.Text(36) = .{},
    /// In percent, or null when it isn't in range.
    signal: ?u8 = null,
    security: Security = .open,
    is_active: bool = false,
    is_hidden: bool = false,

    fn isKnown(self: *const Network) bool {
        return self.uuid.length > 0;
    }

    /// Anyone can give a network the name of another one. So the protection belongs to it as well.
    fn isSame(self: *const Network, other: *const Network) bool {
        return self.security == other.security and std.mem.eql(u8, self.ssid.get(), other.ssid.get());
    }

    fn takeSignal(self: *Network, signal: ?u8) void {
        self.signal = @max(self.signal orelse 0, signal orelse 0);
    }

    /// The network that is in use first, then the known ones in range, the others by their signal, and
    /// the known ones that are away.
    fn comesBefore(_: void, a: Network, b: Network) bool {
        const rank = struct {
            fn rank(network: Network) u8 {
                if (network.is_active) return 0;
                if (network.signal == null) return 3;
                return if (network.isKnown()) 1 else 2;
            }
        }.rank;
        if (rank(a) != rank(b)) return rank(a) < rank(b);
        if (a.signal != b.signal) return (a.signal orelse 0) > (b.signal orelse 0);
        return std.ascii.lessThanIgnoreCase(a.ssid.get(), b.ssid.get());
    }
};

/// The fields of one line of nmcli's, with ':' between them. A backslash hides one inside a field.
const Fields = struct {
    line: []const u8,
    at: usize = 0,

    fn next(self: *Fields, buffer: []u8) ?[]const u8 {
        if (self.at > self.line.len) return null;
        var length: usize = 0;
        while (self.at < self.line.len and self.line[self.at] != ':') : (self.at += 1) {
            if (self.line[self.at] == '\\' and self.at + 1 < self.line.len) self.at += 1;
            if (length < buffer.len) {
                buffer[length] = self.line[self.at];
                length += 1;
            }
        }
        self.at += 1;
        return buffer[0..length];
    }
};

/// The access points in range that have a name. The menu joins a hidden one.
const Nearby = struct {
    text: []const u8,

    fn next(self: *Nearby) ?Network {
        while (self.text.len > 0) {
            const end = std.mem.indexOfScalar(u8, self.text, '\n') orelse self.text.len;
            var fields: Fields = .{ .line = self.text[0..end] };
            self.text = self.text[@min(end + 1, self.text.len)..];
            var buffer: [64]u8 = undefined;
            _ = fields.next(&buffer) orelse continue;
            const signal = std.fmt.parseInt(u8, fields.next(&buffer) orelse continue, 10) catch continue;
            const security: Security = .parse(fields.next(&buffer) orelse continue);
            const ssid = fields.next(&buffer) orelse continue;
            if (ssid.len == 0 or ssid.len > 32) continue;
            return .{ .ssid = .init(ssid), .security = security, .signal = @min(signal, 100) };
        }
        return null;
    }
};

pub const List = struct {
    networks: [max_networks]Network = undefined,
    count: usize = 0,

    pub fn all(self: *const List) []const Network {
        return self.networks[0..self.count];
    }

    fn find(self: *List, wanted: *const Network) ?*Network {
        for (self.networks[0..self.count]) |*network| if (network.isSame(wanted)) return network;
        return null;
    }

    /// Whether another network has the same name.
    fn hasTwin(self: *const List, wanted: *const Network) bool {
        for (self.all()) |*network| if (!network.isSame(wanted) and std.mem.eql(u8, network.ssid.get(), wanted.ssid.get())) return true;
        return false;
    }

    fn findOrAdd(self: *List, wanted: *const Network) ?*Network {
        if (self.find(wanted)) |network| return network;
        if (self.count == max_networks) return null;
        self.networks[self.count] = .{ .ssid = wanted.ssid, .security = wanted.security };
        self.count += 1;
        return &self.networks[self.count - 1];
    }

    /// Takes the known networks of "nmcli -t -f UUID,TYPE,ACTIVE connection show", still without names.
    fn takeKnown(self: *List, text: []const u8) void {
        self.count = 0;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            var fields: Fields = .{ .line = line };
            var buffer: [64]u8 = undefined;
            const uuid: kit.Text(36) = .init(fields.next(&buffer) orelse continue);
            if (!std.mem.eql(u8, fields.next(&buffer) orelse continue, "802-11-wireless")) continue;
            const is_active = std.mem.eql(u8, fields.next(&buffer) orelse continue, "yes");
            if (self.count == max_known) return;
            self.networks[self.count] = .{ .uuid = uuid, .is_active = is_active };
            self.count += 1;
        }
    }

    /// Takes the known networks of another list, for when Linux doesn't tell them.
    fn keepKnown(self: *List, last: *const List) void {
        self.count = 0;
        for (last.all()) |network| if (network.isKnown()) {
            self.networks[self.count] = network;
            self.count += 1;
        };
    }

    /// Takes what a change has led to, until Linux is asked again.
    fn assume(self: *List, changed: *const Network, state: enum { active, known, unknown }) void {
        if (state == .active) for (self.networks[0..self.count]) |*network| {
            network.is_active = false;
        };
        const network = self.findOrAdd(changed) orelse return;
        network.uuid.set(if (state == .unknown) "" else changed.uuid.get());
        network.is_active = state == .active;
    }

    /// Takes the names of the known ones, which nmcli prints as "setting.property:value" lines.
    fn takeNames(self: *List, text: []const u8) void {
        var current: ?*Network = null;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            const value = line[colon + 1 ..];
            if (std.mem.eql(u8, line[0..colon], "connection.uuid")) {
                current = for (self.networks[0..self.count]) |*network| {
                    if (std.mem.eql(u8, network.uuid.get(), value)) break network;
                } else null;
            } else if (std.mem.eql(u8, line[0..colon], "802-11-wireless.ssid")) {
                if (current) |network| network.ssid.set(value);
            } else if (std.mem.eql(u8, line[0..colon], "802-11-wireless-security.key-mgmt")) {
                if (current) |network| network.security = .ofSaved(value);
            }
        }
        // One without a name can't be shown, and of two that are the same the active one counts.
        var kept: usize = 0;
        for (self.networks[0..self.count]) |network| {
            if (network.ssid.length == 0) continue;
            const twin = for (self.networks[0..kept]) |*other| {
                if (other.isSame(&network)) break other;
            } else null;
            if (twin) |other| {
                if (network.is_active) other.* = network;
                continue;
            }
            self.networks[kept] = network;
            kept += 1;
        }
        self.count = kept;
    }

    /// Takes the lines of "nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID device wifi list". A network has a
    /// line for each of its access points, and the strongest one counts.
    fn takeNearby(self: *List, text: []const u8) void {
        for (self.networks[0..self.count]) |*network| network.signal = null;
        var lines: Nearby = .{ .text = text };
        while (lines.next()) |seen| if (self.find(&seen)) |network| network.takeSignal(seen.signal);
        // A saved WPA network joins one with WPA3 alone as well, unless its own kind is here.
        var takes_wpa3: [max_networks]bool = undefined;
        for (takes_wpa3[0..self.count], self.all()) |*takes, *network| takes.* = network.isKnown() and network.security == .wpa and network.signal == null;
        const known = self.count;
        lines = .{ .text = text };
        while (lines.next()) |seen| {
            if (self.find(&seen)) |network| {
                network.takeSignal(seen.signal);
                continue;
            }
            const joins = if (seen.security == .wpa3) for (self.networks[0..known], takes_wpa3[0..known]) |*network, takes| {
                if (takes and std.mem.eql(u8, network.ssid.get(), seen.ssid.get())) break network;
            } else null else null;
            const network = joins orelse self.findOrAdd(&seen) orelse continue;
            network.takeSignal(seen.signal);
        }
        std.mem.sort(Network, self.networks[0..self.count], {}, Network.comesBefore);
    }
};

/// Why a network couldn't be joined, from what nmcli says.
fn failure(said: []const u8) []const u8 {
    const known = [_][2][]const u8{
        .{ "Secrets were required", "The password doesn't fit." },
        .{ "could not be found", "It isn't in range." },
        .{ "no network with SSID", "It isn't in range." },
        .{ "IP configuration", "It gives this device no address." },
        .{ "Timeout", "It doesn't answer." },
        .{ "too long", "It doesn't answer." },
        .{ "No suitable device", "Wi-Fi is off." },
    };
    for (known) |pair| if (std.mem.indexOf(u8, said, pair[0]) != null) return pair[1];
    return said;
}

/// The new network's id in "Connection 'Cafe' (0f1c...) successfully added."
fn addedId(said: []const u8) ?[]const u8 {
    const end = std.mem.lastIndexOf(u8, said, ") successfully") orelse return null;
    const start = std.mem.lastIndexOfScalar(u8, said[0..end], '(') orelse return null;
    const id = said[start + 1 .. end];
    return if (id.len == 36) id else null;
}

const Hidden = kit.Form(.{
    .name = kit.field("Name", kit.TextField.init(32)),
    .password = kit.field("Password", kit.TextField.initPassword(max_password)),
});

const Entry = enum {
    join,
    leave,
    forget,
    hidden,
    look,

    fn label(self: Entry) []const u8 {
        return switch (self) {
            .join => "Join",
            .leave => "Disconnect",
            .forget => "Forget",
            .hidden => "Join a Hidden Network",
            .look => "Look Again",
        };
    }
};

pub const Wifi = struct {
    io: std.Io = undefined,
    nmcli: []const u8 = "nmcli",
    /// Invented networks, in the emulator and in pictures.
    is_sample: bool = false,
    list: List = .{},
    /// The list that is being read.
    fresh: List = .{},
    reading: enum { nothing, known, names, nearby, scan } = .nothing,
    has_read: bool = false,
    job: ?kit.Job = null,
    output: [32 * 1024]u8 = undefined,
    state: kit.ListState = .{ .rows = 6, .scroll = .as_needed },
    mode: enum { list, menu, password, hidden, question } = .list,
    menu: kit.TabsState = .{ .vertical = true, .wrap = false },
    secret: kit.TextField = .initPassword(max_password),
    hidden: Hidden = .{},
    question: kit.Confirmation = undefined,
    question_text: kit.Text(96) = .{},
    /// The network that the menu is about, a copy, as the list may change meanwhile. Null in an empty list.
    menu_network: ?Network = null,
    change: Change = .{},
    doing: enum { nothing, adding, joining, keeping, undoing, leaving, forgetting } = .nothing,
    /// The network that is being changed, a copy, as the list may change meanwhile.
    target: Network = .{},
    /// The target wasn't known when it was chosen, so its profile is one that this try adds. The list can't tell that later: it is
    /// read again meanwhile.
    is_new: bool = false,
    message: kit.Text(96) = .{},
    message_left_ms: u32 = 0,

    pub fn open(self: *Wifi, io: std.Io, is_sample: bool) void {
        self.io = io;
        self.is_sample = is_sample;
        self.mode = .list;
        self.state.reset();
        self.message.length = 0;
        if (is_sample) return self.showSample();
        self.read(.known);
    }

    /// The page goes away. What it is changing goes on with the ticks.
    pub fn close(self: *Wifi) void {
        if (self.job) |*job| job.cancel();
        self.job = null;
        self.reading = .nothing;
        if (self.doing == .nothing) self.forgetSecrets();
    }

    fn forgetSecrets(self: *Wifi) void {
        for ([_]*kit.TextField{ &self.secret, self.hidden.control(.password) }) |field| {
            std.crypto.secureZero(u8, &field.bytes);
            field.setText("");
            field.is_shown = false;
        }
    }

    /// Networks with invented names.
    pub fn showSample(self: *Wifi) void {
        const samples = [_]struct { []const u8, ?u8, Security, bool, bool }{
            .{ "Lighthouse", 88, .wpa, true, true },
            .{ "Harbour Cafe", 64, .open, true, false },
            .{ "Seagull", 71, .wpa, false, false },
            .{ "Quay 7", 52, .wpa3, false, false },
            .{ "Harbour Office", 47, .login, false, false },
            .{ "Ferry Guest", 33, .open, false, false },
            .{ "Workshop", null, .wpa, true, false },
        };
        for (samples, 0..) |sample, index| {
            self.list.networks[index] = .{ .ssid = .init(sample[0]), .signal = sample[1], .security = sample[2], .uuid = .init(if (sample[3]) "sample" else ""), .is_active = sample[4] };
        }
        self.list.count = samples.len;
        self.has_read = true;
    }

    fn say(self: *Wifi, comptime format: []const u8, arguments: anytype) void {
        self.message.print(format, arguments);
        self.message_left_ms = kit.readingMs(self.message.get(), message_ms);
    }

    fn start(self: *Wifi, arguments: []const []const u8, limit_ms: u32) void {
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(arguments, limit_ms);
    }

    fn read(self: *Wifi, step: @FieldType(Wifi, "reading")) void {
        self.reading = step;
        const before = [_][]const u8{ "env", changes.language, self.nmcli, "-t", "-f" };
        switch (step) {
            .nothing => {},
            .known => self.start(&(before ++ .{ "UUID,TYPE,ACTIVE", "connection", "show" }), read_ms),
            .names => {
                var arguments: [before.len + 3 + 2 * max_known][]const u8 = undefined;
                const all = before ++ [_][]const u8{ "connection.uuid,802-11-wireless.ssid,802-11-wireless-security.key-mgmt", "connection", "show" };
                @memcpy(arguments[0..all.len], &all);
                var count = all.len;
                for (self.fresh.networks[0..self.fresh.count]) |*network| {
                    arguments[count] = "uuid";
                    arguments[count + 1] = network.uuid.get();
                    count += 2;
                }
                if (self.fresh.count == 0) return self.read(.nearby);
                self.start(arguments[0..count], read_ms);
            },
            .nearby => self.start(&(before ++ .{ "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list", "--rescan", "no" }), read_ms),
            .scan => self.start(&(before ++ .{ "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list", "--rescan", "yes" }), scan_ms),
        }
    }

    /// Shows the list that was read, with the same network selected.
    fn show(self: *Wifi) void {
        const last: ?Network = if (self.selected()) |network| network.* else null;
        self.list = self.fresh;
        self.has_read = true;
        if (last) |*network| self.select(network);
        self.state.clamp(self.list.count);
    }

    /// Selects a network. One that has gone stays in the list as away: Enter would join the one that comes into its place, which can
    /// be an open one with the same name.
    fn select(self: *Wifi, wanted: *const Network) void {
        const has_gone = self.list.count > 0 and (wanted.signal != null or self.list.hasTwin(wanted));
        const network = self.list.find(wanted) orelse if (has_gone) self.list.findOrAdd(wanted) orelse return self.state.reset() else return;
        self.state.selected = network - &self.list.networks[0];
    }

    /// Takes what nmcli answered and asks for the next part.
    fn settle(self: *Wifi, job: *const kit.Job) void {
        const step = self.reading;
        self.reading = .nothing;
        if (job.outcome == .missing or job.outcome == .exited and job.code == 127) {
            self.has_read = true;
            return self.say("NetworkManager isn't here.", .{});
        }
        const succeeded = job.outcome == .exited and job.code == 0;
        if (!succeeded) std.log.info("nmcli couldn't list the networks: {t}, {s}", .{ job.outcome, job.reason() });
        const text = if (succeeded) job.output() else "";
        if (!succeeded and (step == .known or step == .names)) {
            // Without them each saved one would look new, and ask for its password again.
            self.fresh.keepKnown(&self.list);
            if (self.message.length == 0) self.say("Saved networks couldn't be read.", .{});
            return self.read(.nearby);
        }
        switch (step) {
            .nothing => {},
            .known => {
                self.fresh.takeKnown(text);
                self.read(.names);
            },
            .names => {
                self.fresh.takeNames(text);
                self.read(.nearby);
            },
            .nearby => {
                self.fresh.takeNearby(text);
                self.show();
                self.read(.scan);
            },
            // A scan that fails, as when Wi-Fi is off, leaves what was there.
            .scan => if (succeeded) {
                self.fresh.takeNearby(text);
                self.show();
            },
        }
    }

    fn selected(self: *const Wifi) ?*const Network {
        return if (self.state.selected < self.list.count) &self.list.networks[self.state.selected] else null;
    }

    fn run(self: *Wifi, doing: @FieldType(Wifi, "doing"), arguments: []const []const u8, options: Change.Options) void {
        self.doing = doing;
        self.change.start(self.io, arguments, options);
    }

    fn join(self: *Wifi, password: []const u8) void {
        const purpose = self.purposeText("Joining");
        var input: [96]u8 = undefined;
        defer std.crypto.secureZero(u8, &input);
        const line = if (password.len == 0) "" else std.fmt.bufPrint(&input, "802-11-wireless-security.psk:{s}\n", .{password}) catch unreachable;
        const words = [_][]const u8{ self.nmcli, "--wait", join_seconds, "connection", "up", "uuid", self.target.uuid.get(), "passwd-file", "/dev/stdin" };
        self.run(.joining, words[0 .. words.len - @as(usize, if (line.len == 0) 2 else 0)], .{ .purpose = purpose, .input = line, .limit_ms = join_ms });
    }

    /// Adds a network that this device doesn't know. The password follows when it joins.
    fn add(self: *Wifi) void {
        var arguments: [16][]const u8 = undefined;
        const ssid = self.target.ssid.get();
        const first = [_][]const u8{ self.nmcli, "connection", "add", "type", "wifi", "con-name", ssid, "ssid", ssid, "connection.autoconnect", "no" };
        @memcpy(arguments[0..first.len], &first);
        var count = first.len;
        if (self.target.is_hidden) {
            arguments[count..][0..2].* = .{ "802-11-wireless.hidden", "yes" };
            count += 2;
        }
        if (self.target.security.keyManagement()) |management| {
            arguments[count..][0..2].* = .{ "802-11-wireless-security.key-mgmt", management };
            count += 2;
        }
        self.run(.adding, arguments[0..count], .{ .purpose = self.purposeText("Joining") });
    }

    fn purposeText(self: *Wifi, comptime word: []const u8) []const u8 {
        self.question_text.print(word ++ " {s}", .{self.target.ssid.get()});
        return self.question_text.get();
    }

    fn typedPassword(self: *const Wifi) []const u8 {
        return if (self.target.is_hidden) self.hidden.value(.password) else self.secret.text();
    }

    /// Starts to join the target: at once when it is known or open, else after its password.
    fn begin(self: *Wifi) void {
        if (self.is_sample) {
            for (self.list.networks[0..self.list.count]) |*network| {
                network.is_active = network.isSame(&self.target);
                if (network.is_active) network.uuid.set("sample");
            }
            std.mem.sort(Network, self.list.networks[0..self.list.count], {}, Network.comesBefore);
            self.state.selected = 0;
            self.forgetSecrets();
            return self.say("Joined {s}.", .{self.target.ssid.get()});
        }
        self.is_new = !self.target.isKnown();
        if (self.is_new) self.add() else self.join("");
    }

    fn ask(self: *Wifi) void {
        self.question_text.print("Forget {s}? {s}", .{
            self.target.ssid.get(),
            if (self.target.is_active) "This device goes offline, and the password is gone." else "Its password is gone then.",
        });
        self.question = .init(.{ .message = self.question_text.get(), .confirm_label = "Forget", .cancel_label = "Keep", .default_choice = .cancel });
        self.mode = .question;
    }

    fn forget(self: *Wifi) void {
        if (self.is_sample) {
            if (self.list.find(&self.target)) |network| {
                network.uuid.length = 0;
                network.is_active = false;
            }
            return self.say("Forgot {s}.", .{self.target.ssid.get()});
        }
        self.run(.forgetting, &.{ self.nmcli, "connection", "delete", "uuid", self.target.uuid.get() }, .{ .purpose = self.purposeText("Forgetting") });
    }

    fn entries(self: *const Wifi, buffer: *[5]Entry) []const Entry {
        var count: usize = 0;
        const network: ?*const Network = if (self.menu_network) |*network| network else null;
        const offered = [_]struct { Entry, bool }{
            .{ .leave, if (network) |each| each.is_active else false },
            .{ .join, if (network) |each| !each.is_active and each.signal != null else false },
            .{ .forget, if (network) |each| each.isKnown() else false },
            .{ .hidden, true },
            .{ .look, true },
        };
        for (offered) |entry| if (entry[1]) {
            buffer[count] = entry[0];
            count += 1;
        };
        return buffer[0..count];
    }

    /// Enter on a network.
    fn choose(self: *Wifi) void {
        const network = self.selected() orelse return;
        if (network.is_active) return self.openMenu();
        if (network.signal == null) return self.say("{s} isn't in range.", .{network.ssid.get()});
        self.target = network.*;
        if (!network.isKnown()) switch (network.security) {
            .login => return self.say("It needs a user name: use nmcli in Terminal.", .{}),
            .wep => return self.say("Its protection, WEP, is too old.", .{}),
            .wpa, .wpa3 => {
                self.forgetSecrets();
                self.mode = .password;
                return;
            },
            .open, .enhanced => {},
        };
        self.begin();
    }

    fn openMenu(self: *Wifi) void {
        self.menu.selected = 0;
        self.menu_network = if (self.selected()) |network| network.* else null;
        self.mode = .menu;
    }

    fn act(self: *Wifi, entry: Entry) void {
        self.mode = .list;
        if (self.menu_network) |network| self.target = network;
        switch (entry) {
            .join => {
                if (self.list.find(&self.target) == null) return self.say("{s} isn't in range.", .{self.target.ssid.get()});
                self.select(&self.target);
                self.choose();
            },
            .leave => if (self.is_sample) {
                if (self.list.find(&self.target)) |network| network.is_active = false;
            } else self.run(.leaving, &.{ self.nmcli, "connection", "down", "uuid", self.target.uuid.get() }, .{ .purpose = self.purposeText("Disconnecting") }),
            .forget => self.ask(),
            .hidden => {
                self.hidden = .{};
                self.mode = .hidden;
            },
            .look => if (!self.is_sample and self.reading == .nothing) self.read(.known),
        }
    }

    /// Whether a WPA password can be right.
    fn isPassword(text: []const u8) bool {
        return text.len >= min_password;
    }

    fn handleHidden(self: *Wifi, event: kit.KeyEvent) void {
        if (self.hidden.handleKey(event) != .ignored or !event.down) return;
        if (event.is(.esc)) {
            self.mode = .list;
            return self.forgetSecrets();
        }
        if (!event.is(.enter) or event.repeat) return;
        const password = self.hidden.value(.password);
        if (self.hidden.value(.name).len == 0) return self.hidden.reject(.name);
        if (password.len > 0 and !isPassword(password)) return self.hidden.reject(.password);
        self.target = .{ .ssid = .init(self.hidden.value(.name)), .security = if (password.len == 0) .open else .wpa, .is_hidden = true };
        self.mode = .list;
        self.begin();
    }

    fn handlePassword(self: *Wifi, event: kit.KeyEvent) void {
        if (self.secret.handleKey(event) != .ignored or !event.down) return;
        if (event.is(.esc)) {
            self.mode = .list;
            return self.forgetSecrets();
        }
        if (!event.is(.enter) or event.repeat or !isPassword(self.secret.text())) return;
        self.mode = .list;
        self.begin();
    }

    pub fn handleKey(self: *Wifi, event: kit.KeyEvent) kit.Action {
        if (self.change.handleKey(event)) return .none;
        switch (self.mode) {
            .password => self.handlePassword(event),
            .hidden => self.handleHidden(event),
            .question => switch (self.question.handleKey(event)) {
                .pending => {},
                .cancelled => self.mode = .list,
                .confirmed => {
                    self.mode = .list;
                    self.forget();
                },
            },
            .menu => {
                if (!event.down) return .none;
                if (event.is(.esc) or event.is(.tab)) {
                    self.mode = .list;
                    return .none;
                }
                var buffer: [5]Entry = undefined;
                const offered = self.entries(&buffer);
                if (event.is(.enter)) {
                    if (!event.repeat) self.act(offered[@min(self.menu.selected, offered.len - 1)]);
                } else _ = self.menu.handleKey(event, offered.len);
            },
            .list => {
                if (!event.down) return .none;
                // What is being changed can't be left alone halfway.
                if (self.doing != .nothing) return if (event.is(.esc)) .back else .none;
                if (event.is(.tab)) {
                    if (!event.repeat) self.openMenu();
                    return .none;
                }
                switch (self.state.handleKey(event, self.list.count) orelse return .none) {
                    .select => {},
                    .confirm => self.choose(),
                    .cancel => return .back,
                }
            },
        }
        return .none;
    }

    /// Goes on after a part of a change has ended.
    fn follow(self: *Wifi, result: Change.Result) void {
        const done = self.doing;
        self.doing = .nothing;
        const name = self.target.ssid.get();
        switch (result) {
            .pending => {
                self.doing = done;
                return;
            },
            .done => switch (done) {
                .adding => {
                    self.target.uuid.set(addedId(self.change.said()) orelse "");
                    if (!self.target.isKnown()) return self.say("{s} couldn't be added.", .{name});
                    return self.join(self.typedPassword());
                },
                .joining => {
                    self.say("Joined {s}.", .{name});
                    self.list.assume(&self.target, .active);
                    self.forgetSecrets();
                    // From now on by itself.
                    return self.run(.keeping, &.{ self.nmcli, "connection", "modify", "uuid", self.target.uuid.get(), "connection.autoconnect", "yes" }, .{ .purpose = self.purposeText("Keeping") });
                },
                .leaving => {
                    self.say("Left {s}.", .{name});
                    self.list.assume(&self.target, .known);
                },
                .forgetting => {
                    self.say("Forgot {s}.", .{name});
                    self.list.assume(&self.target, .unknown);
                },
                .undoing => self.list.assume(&self.target, .unknown),
                .keeping, .nothing => {},
            },
            .failed, .cancelled => switch (done) {
                .joining => {
                    if (result == .failed) self.say("{s}", .{failure(self.change.reason())});
                    self.forgetSecrets();
                    // A new one that can't be joined would only be in the way. One that was saved before keeps its password.
                    if (self.is_new) return self.run(.undoing, &.{ self.nmcli, "connection", "delete", "uuid", self.target.uuid.get() }, .{ .purpose = self.purposeText("Forgetting") });
                },
                .undoing, .keeping, .nothing => {},
                .adding, .leaving, .forgetting => {
                    if (result == .failed) self.say("{s}", .{self.change.reason()});
                    self.forgetSecrets();
                },
            },
        }
        // What is being read can be from before the change, and a scan would take long.
        if (self.job) |*job| job.cancel();
        self.job = null;
        self.read(.known);
    }

    pub fn tickInterval(self: *const Wifi) ?u32 {
        var interval: ?u32 = self.change.tickInterval();
        if (self.job != null) interval = @min(interval orelse poll_ms, poll_ms);
        if (self.message.length > 0) interval = @min(interval orelse self.message_left_ms, @max(1, self.message_left_ms));
        return interval;
    }

    pub fn tick(self: *Wifi, elapsed_ms: u32) void {
        if (self.message.length > 0) {
            self.message_left_ms -|= elapsed_ms;
            if (self.message_left_ms == 0) self.message.length = 0;
        }
        self.follow(self.change.tick(elapsed_ms));
        const job = if (self.job) |*running| running else return;
        if (!job.finished()) return;
        const ended = job.*;
        self.job = null;
        self.settle(&ended);
    }

    /// The page leaves the front.
    pub fn leave(self: *Wifi) void {
        self.change.leave();
    }

    /// The protection shows where it matters: for one that anybody can read, and where two networks have the same name.
    fn valueOf(self: *const Wifi, b: kit.Builder, network: *const Network) []const u8 {
        const has_twin = self.list.hasTwin(network);
        const protection = if (has_twin) network.security.label() else "";
        if (network.is_active) return b.format("{s}Connected", .{protection});
        const signal = network.signal orelse return b.format("{s}Away", .{protection});
        const kind = if (has_twin or (!network.isKnown() and !network.security.needsPassword())) network.security.label() else "";
        return b.format("{s}{s}{d}%", .{ if (network.isKnown()) "Saved " else "", kind, signal });
    }

    fn rows(self: *const Wifi, b: kit.Builder) kit.Element {
        if (self.list.count == 0) return b.emptyState(if (self.has_read) "No networks were found." else "Looking for Networks", .{ .detail = if (self.has_read) "Tab looks again. Wi-Fi must be on." else "" });
        const first = self.state.first(self.list.count);
        var items: [6]kit.ui.ListItem = undefined;
        const shown = self.list.all()[first..@min(first + items.len, self.list.count)];
        for (items[0..shown.len], shown, first..) |*item, *network, row| item.* = .{
            .label = b.format("{s}", .{network.ssid.get()}),
            .value = self.valueOf(b, network),
            .value_color = if (network.is_active) b.selectedRole(row == self.state.selected, .highlight) else null,
        };
        return b.listWindow(&self.state, items[0..shown.len], self.list.count, .{ .density = .compact, .scroll_bar = true });
    }

    fn status(self: *const Wifi) ?[]const u8 {
        return switch (self.doing) {
            .nothing => if (self.message.length > 0) self.message.get() else null,
            .adding, .joining => "Joining...",
            .keeping => self.message.get(),
            .undoing => if (self.message.length > 0) self.message.get() else "Taking It Away Again...",
            .leaving => "Disconnecting...",
            .forgetting => "Forgetting...",
        };
    }

    pub fn view(self: *const Wifi, b: kit.Builder) kit.Screen {
        return self.change.over(b, switch (self.mode) {
            .password => .{
                .title = "Networks / Join",
                .body = b.column(.{
                    b.textf("Password of {s}", .{self.target.ssid.get()}).ellipsis(),
                    b.input(&self.secret, ""),
                    b.text("It has at least 8 characters.").color(if (isPassword(self.secret.text())) .disabled else .text),
                }).gap(.medium).padding(.medium),
                .hints = .of(if (isPassword(self.secret.text())) &.{ .{ .key = "Ent", .action = "Join" }, kit.showHint(self.secret.is_shown), .{ .key = "Esc", .action = "Cancel" } } else &.{ kit.showHint(self.secret.is_shown), .{ .key = "Esc", .action = "Cancel" } }),
                .focus = &self.secret,
            },
            .hidden => .{
                .title = "Networks / Hidden",
                .body = b.column(.{ self.hidden.view(b), b.text("An open network has no password.") }).gap(.medium).padding(.medium),
                // On the password the hint for it takes the place of the one for Esc.
                .hints = .of(&.{
                    .{ .key = "Tab", .action = "Field" },
                    .{ .key = "Ent", .action = "Join" },
                    if (self.hidden.focus == .password) kit.showHint(self.hidden.controlConst(.password).is_shown) else .{ .key = "Esc", .action = "Cancel" },
                }),
                .focus = self.hidden.textFocus(),
            },
            .menu => menu: {
                var buffer: [5]Entry = undefined;
                var labels: [5][]const u8 = undefined;
                const offered = self.entries(&buffer);
                for (labels[0..offered.len], offered) |*label, entry| label.* = entry.label();
                break :menu .{
                    .title = if (self.menu_network) |*network| b.format("Networks / {s}", .{network.ssid.get()}) else "Networks",
                    .body = b.menu(&self.menu, labels[0..offered.len]),
                    .hints = .of(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Back" } }),
                };
            },
            .list, .question => .{
                .title = if (self.reading == .scan or self.reading == .nearby) "Settings / Looking" else "Settings / Networks",
                .body = self.rows(b),
                .notification = self.status(),
                .modal = if (self.mode == .question) b.dialog(&self.question) else null,
                .hints = .of(&.{
                    .{ .key = "F/X", .action = "Move" },
                    .{ .key = "Ent", .action = if (self.selected()) |network| (if (network.is_active) "Open" else "Join") else "Join" },
                    .{ .key = "Tab", .action = "More" },
                    .{ .key = "Esc", .action = "Back" },
                }),
            },
        });
    }
};

test "nmcli's lines become one list" {
    var list: List = .{};
    list.takeKnown("aaaaaaaa-0000-0000-0000-000000000001:802-11-wireless:yes\nbbbb:loopback:no\naaaaaaaa-0000-0000-0000-000000000002:802-11-wireless:no\n");
    list.takeNames("connection.uuid:aaaaaaaa-0000-0000-0000-000000000001\n802-11-wireless.ssid:My: Cafe\\2\n802-11-wireless-security.key-mgmt:wpa-psk\n\nconnection.uuid:aaaaaaaa-0000-0000-0000-000000000002\n802-11-wireless.ssid:Away\n");
    // Two access points of one network, one without a name, and a broken line.
    list.takeNearby("*:60:WPA2:My\\: Cafe\\\\2\n :80:WPA2:My\\: Cafe\\\\2\n :90:WPA2:\n :70:WPA3:New\n :99:WPA2 802.1X:Office\nnonsense\n :20::Free\n");
    try std.testing.expectEqual(5, list.count);
    const names = [_][]const u8{ "My: Cafe\\2", "Office", "New", "Free", "Away" };
    for (names, list.all()) |name, *network| try std.testing.expectEqualStrings(name, network.ssid.get());
    try std.testing.expect(list.networks[0].is_active and list.networks[0].signal.? == 80 and list.networks[0].isKnown());
    try std.testing.expectEqual(Security.login, list.networks[1].security);
    try std.testing.expectEqual(Security.wpa3, list.networks[2].security);
    try std.testing.expectEqual(Security.open, list.networks[3].security);
    try std.testing.expectEqual(null, list.networks[4].signal);
}

test "two networks with one name stay apart, whichever comes first" {
    for ([_][]const u8{ " :92:WPA2:Cafe\n :18::Cafe\n :94:WPA3:Dock\n :27:WPA2:Dock\n", " :27:WPA2:Dock\n :94:WPA3:Dock\n :18::Cafe\n :60:WPA1 WPA2:Cafe\n :92:WPA2:Cafe\n" }) |text| {
        var list: List = .{};
        list.takeNearby(text);
        try std.testing.expectEqual(4, list.count);
        for ([_][]const u8{ "Dock", "Cafe", "Dock", "Cafe" }, [_]Security{ .wpa3, .wpa, .wpa, .open }, [_]u8{ 94, 92, 27, 18 }, list.all()) |name, security, signal, *network| {
            try std.testing.expectEqualStrings(name, network.ssid.get());
            try std.testing.expect(network.security == security and network.signal.? == signal and list.hasTwin(network));
        }
    }
}

test "a saved network is only the one with its protection" {
    const uuid = "aaaaaaaa-0000-0000-0000-000000000001";
    var list: List = .{};
    list.takeKnown(uuid ++ ":802-11-wireless:no\n");
    list.takeNames("connection.uuid:" ++ uuid ++ "\n802-11-wireless.ssid:Cafe\n802-11-wireless-security.key-mgmt:wpa-psk\n");
    list.takeNearby(" :90::Cafe\n");
    try std.testing.expectEqual(2, list.count);
    try std.testing.expect(list.networks[0].security == .open and !list.networks[0].isKnown());
    try std.testing.expect(list.networks[1].isKnown() and list.networks[1].signal == null);
    // It joins one with WPA3 alone as well, unless its own kind is there.
    list.takeNearby(" :70:WPA3:Cafe\n :80:WPA3:Cafe\n");
    try std.testing.expect(list.networks[0].isKnown() and list.networks[0].signal.? == 80);
    list.takeNearby(" :70:WPA3:Cafe\n :40:WPA2:Cafe\n");
    try std.testing.expect(list.networks[0].isKnown() and list.networks[0].signal.? == 40);
    try std.testing.expect(!list.networks[1].isKnown() and list.networks[1].security == .wpa3);
}

test "Enter never joins an open network in place of the protected one that was selected" {
    test_wifi = .{};
    test_wifi.open(std.testing.io, true);
    const wifi = &test_wifi;
    wifi.list.count = 0;
    wifi.list.takeNearby(" :92:WPA2:Cafe\n :18::Cafe\n");
    try std.testing.expectEqual(0, wifi.state.selected);
    // The list is read again, and the protected one has gone.
    wifi.fresh = .{};
    wifi.fresh.takeNearby(" :95::Cafe\n");
    wifi.show();
    press(wifi, "\n");
    try std.testing.expectEqualStrings("Cafe isn't in range.", wifi.message.get());
    try std.testing.expectEqual(.list, wifi.mode);
    for (wifi.list.all()) |*network| try std.testing.expect(!network.is_active);
    // The menu is about the network that it was opened for.
    wifi.state.selected = 0;
    press(wifi, "\t");
    wifi.fresh = .{};
    wifi.fresh.takeNearby(" :95:WPA2:Cafe\n :20::Dock\n");
    wifi.show();
    press(wifi, "\n");
    try std.testing.expect(wifi.list.networks[wifi.state.selected].security == .open);
    try std.testing.expectEqualStrings("Cafe isn't in range.", wifi.message.get());
    const theme = kit.BuiltInTheme.default.load();
    kit.ui.draw(wifi, &test_canvas, .{ .theme = &theme, .status = .{} });
}

test "the id of a new network is found in nmcli's words" {
    try std.testing.expectEqualStrings("874f91d7-396c-4d8f-a470-7be2514095e2", addedId("Connection 'My (old) Cafe' (874f91d7-396c-4d8f-a470-7be2514095e2) successfully added.\n").?);
    try std.testing.expectEqual(null, addedId("Error"));
}

/// A stand-in for nmcli. It knows Home, sees Home and Cafe, and Cafe's password is "open sesame".
const fake_nmcli =
    \\#!/bin/sh
    \\cd "$(dirname "$0")"
    \\case "$*" in
    \\  *"connection show uuid"*) [ -e nameless ] && exit 10; echo connection.uuid:00000000-0000-0000-0000-000000000001; echo 802-11-wireless.ssid:Home; echo 802-11-wireless-security.key-mgmt:wpa-psk
    \\      [ -e cafe ] && echo connection.uuid:00000000-0000-0000-0000-000000000002 && echo 802-11-wireless.ssid:Cafe && echo 802-11-wireless-security.key-mgmt:wpa-psk; exit 0;;
    \\  *"connection show"*) [ -e lost ] && exit 8; echo "00000000-0000-0000-0000-000000000001:802-11-wireless:$([ -e joined ] || [ -e away ] && echo no || echo yes)"
    \\      [ -e cafe ] && echo "00000000-0000-0000-0000-000000000002:802-11-wireless:$([ -e joined ] && echo yes || echo no)"; exit 0;;
    \\  *"rescan yes"*) [ -e slow ] && exec sleep 20; echo '*:90:WPA2:Home'; echo ' :50:WPA2:Cafe'; exit 0;;
    \\  *"wifi list"*) echo '*:90:WPA2:Home'; echo ' :50:WPA2:Cafe'; exit 0;;
    \\esac
    \\echo "$*" >> asked
    \\[ -n "$QUBIX_ROOT" ] || [ -e free ] || { echo 'Error: Insufficient privileges' >&2; exit 4; }
    \\case "$*" in
    \\  *"connection add"*) touch cafe; echo "Connection 'Cafe' (00000000-0000-0000-0000-000000000002) successfully added.";;
    \\  *"connection up"*) while [ -e slow ]; do sleep .01; done; [ -n "$QUBIX_ROOT" ] || [ -e free ] || { echo 'Error: Insufficient privileges' >&2; exit 4; }; read -r line; [ "$line" = "802-11-wireless-security.psk:open sesame" ] || { echo 'Error: Connection activation failed: Secrets were required, but not provided.' >&2; exit 4; }; touch joined;;
    \\  *"connection delete"*) rm -f cafe joined;;
    \\esac
    \\
;

fn press(wifi: *Wifi, text: []const u8) void {
    for (text) |character| _ = wifi.handleKey(.{ .key = switch (character) {
        '\n' => .{ .named = .enter },
        '\t' => .{ .named = .tab },
        ' ' => .{ .named = .space },
        '\x1b' => .{ .named = .esc },
        else => .{ .character = character },
    }, .down = true });
}

/// The network with this name and WPA, as the stand-in has them.
fn savedAs(wifi: *Wifi, ssid: []const u8) ?*Network {
    return wifi.list.find(&.{ .ssid = .init(ssid), .security = .wpa });
}

/// Goes on until what is done or read is this.
fn passTo(wifi: *Wifi, doing: ?@FieldType(Wifi, "doing"), reading: ?@FieldType(Wifi, "reading")) !void {
    for (0..5000) |_| {
        if (wifi.doing == doing orelse wifi.doing and wifi.reading == reading orelse wifi.reading) return;
        wifi.tick(0);
        try wifi.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.StillBusy;
}

fn pass(wifi: *Wifi) !void {
    for (0..5000) |_| {
        if (wifi.doing == .nothing and wifi.reading == .nothing and wifi.job == null) return;
        if (wifi.change.password.isOpen() and wifi.change.password.tickInterval() == null) return;
        wifi.tick(0);
        try wifi.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.StillBusy;
}

// Too large for the stack.
var test_wifi: Wifi = .{};
var test_canvas: kit.Canvas = .{};

test "a new network is joined with its password, which is in no argument, and forgotten after asking" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    for ([_][]const u8{ "nmcli", "sudo" }, [_][]const u8{ fake_nmcli, changes.fake_sudo }) |name, script|
        try directory.dir.writeFile(io, .{ .sub_path = name, .data = script, .flags = .{ .permissions = .executable_file } });
    test_wifi = .{ .nmcli = buffers[0][0..try directory.dir.realPathFile(io, "nmcli", &buffers[0])] };
    const wifi = &test_wifi;
    wifi.change.sudo = buffers[1][0..try directory.dir.realPathFile(io, "sudo", &buffers[1])];
    wifi.open(io, false);
    defer wifi.close();
    try pass(wifi);
    try std.testing.expectEqual(2, wifi.list.count);
    try std.testing.expectEqualStrings("Home", wifi.list.networks[0].ssid.get());

    // A wrong password: Cafe is added, can't be joined, and goes again.
    press(wifi, "x\nshort\n");
    try std.testing.expectEqual(.password, wifi.mode);
    press(wifi, "word\n");
    try pass(wifi);
    try std.testing.expect(wifi.change.password.isOpen());
    changes.typePassword(&wifi.change, "open");
    try pass(wifi);
    try std.testing.expectEqualStrings("The password doesn't fit.", wifi.message.get());
    try std.testing.expect(!savedAs(wifi, "Cafe").?.isKnown());
    try std.testing.expect(std.mem.allEqual(u8, &wifi.secret.bytes, 0) and wifi.secret.length == 0);

    press(wifi, "\nopen sesame\n");
    try pass(wifi);
    try std.testing.expectEqualStrings("Joined Cafe.", wifi.message.get());
    try std.testing.expectEqualStrings("Cafe", wifi.list.networks[0].ssid.get());
    try std.testing.expect(wifi.list.networks[0].is_active and wifi.list.networks[0].isKnown());

    // From now on a scan never ends, and what is forgotten shows all the same.
    try directory.dir.writeFile(io, .{ .sub_path = "slow", .data = "" });
    wifi.read(.known);
    try passTo(wifi, null, .scan);
    // Enter on the active one opens its menu: Disconnect, Forget and the rest.
    try std.testing.expectEqual(0, wifi.state.selected);
    press(wifi, "\nx\n");
    try std.testing.expectEqual(.question, wifi.mode);
    press(wifi, "c\n");
    try passTo(wifi, .nothing, null);
    // The list is read again at once. On a busy computer the first of its steps may be over already.
    try std.testing.expect(wifi.reading == .known or wifi.reading == .names);
    try std.testing.expect(!savedAs(wifi, "Cafe").?.isKnown());
    try std.testing.expectEqualStrings("Forgot Cafe.", wifi.message.get());

    var text: [4096]u8 = undefined;
    const asked = try directory.dir.readFile(io, "asked", &text);
    try std.testing.expect(std.mem.indexOf(u8, asked, "sesame") == null and std.mem.indexOf(u8, asked, "psk:") == null);
    try std.testing.expect(std.mem.indexOf(u8, asked, "connection modify uuid 00000000-0000-0000-0000-000000000002 connection.autoconnect yes") != null);
}

test "a join that fails deletes the network that it added, and never a saved one, whatever the list says by then" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const home = "00000000-0000-0000-0000-000000000001";
    const cafe = "00000000-0000-0000-0000-000000000002";
    // What Linux doesn't tell when the page is opened again: nothing, the saved networks, or their names.
    for ([_]?[]const u8{ null, "lost", "nameless" }) |fault| for ([_]bool{ false, true }) |is_new| for ([_]bool{ false, true }) |is_cancelled| {
        errdefer std.debug.print("{?s}, new {}, cancelled {}\n", .{ fault, is_new, is_cancelled });
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const folder = &directory.dir;
        var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
        for ([_][]const u8{ "nmcli", "sudo" }, [_][]const u8{ fake_nmcli, changes.fake_sudo }) |name, script|
            try folder.writeFile(io, .{ .sub_path = name, .data = script, .flags = .{ .permissions = .executable_file } });
        for ([_][]const u8{ "away", "free" }) |name| try folder.writeFile(io, .{ .sub_path = name, .data = "" });
        test_wifi = .{ .nmcli = buffers[0][0..try folder.realPathFile(io, "nmcli", &buffers[0])] };
        const wifi = &test_wifi;
        wifi.change.sudo = buffers[1][0..try folder.realPathFile(io, "sudo", &buffers[1])];
        wifi.open(io, false);
        defer wifi.close();
        try pass(wifi);

        try folder.writeFile(io, .{ .sub_path = "slow", .data = "" });
        press(wifi, if (is_new) "x\nwrong word\n" else "\n");
        try passTo(wifi, .joining, null);
        // Adding needs no password then, and joining does.
        if (is_cancelled) try folder.deleteFile(io, "free");
        try std.testing.expectEqual(kit.Action.back, wifi.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
        wifi.close();
        if (fault) |name| try folder.writeFile(io, .{ .sub_path = name, .data = "" });
        wifi.open(io, false);
        try passTo(wifi, null, .scan);
        try std.testing.expect(savedAs(wifi, "Home").?.isKnown());
        // Without a fault the new one is seen as saved, for as long as it is tried.
        try std.testing.expectEqual(is_new and fault == null, savedAs(wifi, "Cafe").?.isKnown());
        try std.testing.expectEqual(fault != null, std.mem.eql(u8, "Saved networks couldn't be read.", wifi.message.get()));
        try folder.deleteFile(io, "slow");
        if (is_cancelled) {
            for (0..5000) |_| {
                if (wifi.change.password.isOpen() and wifi.change.password.tickInterval() == null) break;
                wifi.tick(0);
                try io.sleep(.fromMilliseconds(1), .awake);
            } else return error.StillBusy;
            try folder.writeFile(io, .{ .sub_path = "free", .data = "" });
            press(wifi, "\x1b");
        }
        try pass(wifi);
        try std.testing.expect(savedAs(wifi, "Home").?.isKnown());
        try std.testing.expect(!savedAs(wifi, "Cafe").?.isKnown());

        var text: [4096]u8 = undefined;
        const asked = try folder.readFile(io, "asked", &text);
        try std.testing.expect(std.mem.indexOf(u8, asked, "delete uuid " ++ home) == null);
        try std.testing.expectEqual(@intFromBool(is_new), std.mem.count(u8, asked, "delete uuid " ++ cafe));
    };
}

test "random keys on the invented networks keep the page in order" {
    var prng: std.Random.DefaultPrng = .init(0x31f1);
    const random = prng.random();
    const theme = kit.BuiltInTheme.default.load();
    const keys = "fxzc\n\tab 1\n\t";
    test_wifi = .{};
    test_wifi.open(std.testing.io, true);
    for (0..3000) |step| {
        const key: kit.KeyEvent = if (random.uintLessThan(u8, 9) == 0) .{ .key = .{ .named = .esc }, .down = true } else .{ .key = switch (keys[random.uintLessThan(usize, keys.len)]) {
            '\n' => .{ .named = .enter },
            '\t' => .{ .named = .tab },
            ' ' => .{ .named = .space },
            else => |character| .{ .character = character },
        }, .down = true };
        _ = test_wifi.handleKey(key);
        test_wifi.tick(50);
        try std.testing.expect(test_wifi.list.count == 0 or test_wifi.state.selected < test_wifi.list.count);
        if (step % 5 == 0) kit.ui.draw(&test_wifi, &test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

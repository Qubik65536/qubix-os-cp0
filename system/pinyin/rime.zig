//! librime through its C interface, opened while the program runs.
//!
//! Qubix is built without librime, and has a small dictionary of its own. When librime and its
//! data are installed, this file opens them. The program asks for the words of a whole spelling
//! each time, so librime keeps nothing between two questions but what it learned.

const builtin = @import("builtin");
const std = @import("std");
const protocol = @import("kit").pinyin_protocol;

const c = std.c;
const Bool = c_int;
const SessionId = usize;
const Unused = ?*const anyopaque;

// The structures of rime_api.h, version 1.8.5 and later. librime adds new members at the end, and
// data_size says how many a structure has.

const Traits = extern struct {
    data_size: c_int = @sizeOf(Traits) - @sizeOf(c_int),
    shared_data_dir: ?[*:0]const u8 = null,
    user_data_dir: ?[*:0]const u8 = null,
    distribution_name: ?[*:0]const u8 = "Qubix OS",
    distribution_code_name: ?[*:0]const u8 = "qubix",
    distribution_version: ?[*:0]const u8 = "1",
    app_name: ?[*:0]const u8 = "rime.qubix",
    modules: ?[*:null]const ?[*:0]const u8 = null,
    /// 0 for everything, 3 for nothing but the last words before a crash.
    min_log_level: c_int = 2,
    /// Empty: to standard error, never into files.
    log_dir: ?[*:0]const u8 = "",
    prebuilt_data_dir: ?[*:0]const u8 = null,
    staging_dir: ?[*:0]const u8 = null,
};

const Composition = extern struct { length: c_int, cursor_pos: c_int, sel_start: c_int, sel_end: c_int, preedit: ?[*:0]u8 };
const RimeCandidate = extern struct { text: ?[*:0]u8, comment: ?[*:0]u8, reserved: Unused };
const Menu = extern struct { page_size: c_int, page_no: c_int, is_last_page: Bool, highlighted: c_int, count: c_int, candidates: ?[*]RimeCandidate, select_keys: ?[*:0]u8 };
const Context = extern struct {
    data_size: c_int = @sizeOf(Context) - @sizeOf(c_int),
    composition: Composition = std.mem.zeroes(Composition),
    menu: Menu = std.mem.zeroes(Menu),
    commit_text_preview: ?[*:0]u8 = null,
    select_labels: Unused = null,
};
const Commit = extern struct { data_size: c_int = @sizeOf(Commit) - @sizeOf(c_int), text: ?[*:0]u8 = null };
const Iterator = extern struct { ptr: ?*anyopaque = null, index: c_int = 0, candidate: RimeCandidate = std.mem.zeroes(RimeCandidate) };

/// The functions of librime that Qubix calls.
const Functions = struct {
    setup: *const fn (*Traits) callconv(.c) void,
    initialize: *const fn (?*Traits) callconv(.c) void,
    finalize: *const fn () callconv(.c) void,
    create_session: *const fn () callconv(.c) SessionId,
    destroy_session: *const fn (SessionId) callconv(.c) Bool,
    commit_composition: *const fn (SessionId) callconv(.c) Bool,
    clear_composition: *const fn (SessionId) callconv(.c) void,
    get_commit: *const fn (SessionId, *Commit) callconv(.c) Bool,
    free_commit: *const fn (*Commit) callconv(.c) Bool,
    get_context: *const fn (SessionId, *Context) callconv(.c) Bool,
    free_context: *const fn (*Context) callconv(.c) Bool,
    select_schema: *const fn (SessionId, [*:0]const u8) callconv(.c) Bool,
    get_input: *const fn (SessionId) callconv(.c) ?[*:0]const u8,
    select_candidate: *const fn (SessionId, usize) callconv(.c) Bool,
    get_version: *const fn () callconv(.c) ?[*:0]const u8,
    candidate_list_begin: *const fn (SessionId, *Iterator) callconv(.c) Bool,
    candidate_list_next: *const fn (*Iterator) callconv(.c) Bool,
    candidate_list_end: *const fn (*Iterator) callconv(.c) void,
    set_input: *const fn (SessionId, [*:0]const u8) callconv(.c) Bool,
    highlight_candidate: *const fn (SessionId, usize) callconv(.c) Bool,

    /// Their places among the function pointers of RimeApi, which start after data_size.
    const places = .{
        .setup = 0,
        .initialize = 2,
        .finalize = 3,
        .create_session = 13,
        .destroy_session = 15,
        .commit_composition = 19,
        .clear_composition = 20,
        .get_commit = 21,
        .free_commit = 22,
        .get_context = 23,
        .free_context = 24,
        .select_schema = 34,
        .get_input = 69,
        .select_candidate = 71,
        .get_version = 72,
        .candidate_list_begin = 75,
        .candidate_list_next = 76,
        .candidate_list_end = 77,
        .set_input = 89,
        .highlight_candidate = 95,
    };

    /// Reads them from the structure of librime. Null when this librime is too old for one.
    fn read(api: *const Api) ?Functions {
        const size = @as(usize, @intCast(@max(0, api.data_size))) + @sizeOf(c_int);
        var functions: Functions = undefined;
        inline for (comptime std.meta.fieldNames(Functions)) |name| {
            const place = @field(places, name);
            if (size < @offsetOf(Api, "functions") + (place + 1) * @sizeOf(Unused)) return null;
            @field(functions, name) = @ptrCast(@alignCast(api.functions[place] orelse return null));
        }
        return functions;
    }
};

const Api = extern struct { data_size: c_int, functions: [96]Unused };

/// Where librime can be: by its name where the system looks for libraries, or by its path.
const library_names: []const [*:0]const u8 = if (builtin.os.tag == .macos) &.{
    "librime.1.dylib",
    "/opt/homebrew/lib/librime.1.dylib",
    "/usr/local/lib/librime.1.dylib",
    "/Library/Input Methods/Squirrel.app/Contents/Frameworks/librime.1.dylib",
} else &.{"librime.so.1"};

/// Where its data can be.
const data_folders: []const [:0]const u8 = if (builtin.os.tag == .macos) &.{
    "/opt/homebrew/share/rime-data",
    "/usr/local/share/rime-data",
    "/Library/Input Methods/Squirrel.app/Contents/SharedSupport",
} else &.{"/usr/share/rime-data"};

/// Luna Pinyin with simplified characters. Debian's package holds it ready to use.
const debian_schema = "luna_pinyin_simp";
/// The larger dictionary that a user can put into the folder of learned words.
const own_schema = "rime_ice";

/// The file that is there once a schema is prepared. Preparing makes tables of the dictionaries
/// and takes many times the memory of using them: 800 MB for rime_ice, more than the device has.
/// So the program never prepares anything, and a schema that isn't ready counts as missing.
fn prepared(comptime schema: []const u8) []const u8 {
    return "build/" ++ schema ++ ".schema.yaml";
}

/// The most candidates that learn looks through for a word that the user chose.
const max_search = 400;

fn exists(folder: []const u8, name: []const u8) bool {
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buffer, "{s}/{s}", .{ folder, name }, 0) catch return false;
    return c.access(path, c.F_OK) == 0;
}

/// How many letters a part of the preedit has. The preedit is the spelling as librime shows it:
/// with a space between syllables, and with ü for v.
fn countLetters(preedit: []const u8) usize {
    var count: usize = 0;
    for (preedit) |byte| {
        const continues = byte & 0xC0 == 0x80;
        if (byte != ' ' and !continues) count += 1;
    }
    return count;
}

/// librime, found and not yet started.
pub const Library = struct {
    functions: Functions,
    data: [:0]const u8,
    schema: [:0]const u8,

    /// Opens librime and finds its data. `user` is the folder of the learned words.
    pub fn open(user: []const u8) error{Missing}!Library {
        const handle = for (library_names) |name| {
            if (c.dlopen(name, .{ .NOW = true })) |found| break found;
        } else return error.Missing;
        const get_api: *const fn () callconv(.c) ?*const Api = @ptrCast(@alignCast(c.dlsym(handle, "rime_get_api") orelse return error.Missing));
        const functions = Functions.read(get_api() orelse return error.Missing) orelse return error.Missing;
        const has_own = exists(user, prepared(own_schema));
        const data = for (data_folders) |folder| {
            if (exists(folder, prepared(debian_schema))) break folder;
        } else if (has_own) data_folders[0] else return error.Missing;
        return .{ .functions = functions, .data = data, .schema = if (has_own) own_schema else debian_schema };
    }

    pub fn version(self: *const Library) []const u8 {
        return std.mem.span(self.functions.get_version() orelse return "");
    }
};

/// The engine of the Pinyin program. See server.zig for what its functions are for.
pub const Rime = struct {
    library: Library,
    /// The folder of the learned words. It exists and stays named while librime runs.
    user: [:0]const u8,
    /// 0 until librime is ready.
    session: SessionId = 0,

    pub fn open(user: [:0]const u8) error{Missing}!Rime {
        return .{ .library = try .open(user), .user = user };
    }

    pub fn start(self: *Rime) void {
        const rime = &self.library.functions;
        var traits: Traits = .{ .shared_data_dir = self.library.data, .user_data_dir = self.user };
        rime.setup(&traits);
        rime.initialize(&traits);
    }

    /// Writes what librime learned to its files.
    pub fn stop(self: *Rime) void {
        const rime = &self.library.functions;
        if (self.session != 0) _ = rime.destroy_session(self.session);
        self.session = 0;
        rime.finalize();
    }

    /// Whether librime can answer. The first call opens the schema.
    pub fn isReady(self: *Rime) bool {
        const rime = &self.library.functions;
        if (self.session != 0) return true;
        const session = rime.create_session();
        if (session == 0) return false;
        if (rime.select_schema(session, self.library.schema) == 0) {
            _ = rime.destroy_session(session);
            return false;
        }
        self.session = session;
        return true;
    }

    /// Gives librime a whole spelling, in place of the last one.
    fn setInput(self: *Rime, letters: []const u8) bool {
        const rime = &self.library.functions;
        var buffer: [protocol.max_letters + 1]u8 = undefined;
        const input = std.fmt.bufPrintSentinel(&buffer, "{s}", .{letters}, 0) catch return false;
        rime.clear_composition(self.session);
        return rime.set_input(self.session, input) != 0;
    }

    /// How many letters the candidate at `index` uses. The interface doesn't say it, but the
    /// spelling it shows for the chosen candidate does.
    fn lettersOf(self: *Rime, index: usize) usize {
        const rime = &self.library.functions;
        // It says false for the one that is highlighted already, as the first is.
        _ = rime.highlight_candidate(self.session, index);
        var context: Context = .{};
        if (rime.get_context(self.session, &context) == 0) return 0;
        defer _ = rime.free_context(&context);
        const shown = context.composition;
        const preedit = std.mem.span(shown.preedit orelse return 0);
        const from: usize = @intCast(@max(0, shown.sel_start));
        const to: usize = @intCast(@max(0, shown.sel_end));
        return if (from <= to and to <= preedit.len) countLetters(preedit[from..to]) else 0;
    }

    /// Adds the words of a spelling to an answer, the best first.
    pub fn words(self: *Rime, letters: []const u8, answer: *protocol.AnswerWriter) void {
        const rime = &self.library.functions;
        if (!self.setInput(letters)) return;
        defer rime.clear_composition(self.session);
        var iterator: Iterator = .{};
        if (rime.candidate_list_begin(self.session, &iterator) == 0) return;
        defer rime.candidate_list_end(&iterator);
        var index: usize = 0;
        while (rime.candidate_list_next(&iterator) != 0) : (index += 1) {
            const used = self.lettersOf(index);
            if (used == 0 or used > letters.len) continue;
            if (!answer.add(used, std.mem.span(iterator.candidate.text orelse continue))) return;
        }
    }

    fn select(self: *Rime, word: []const u8) bool {
        const rime = &self.library.functions;
        const index = found: {
            var iterator: Iterator = .{};
            if (rime.candidate_list_begin(self.session, &iterator) == 0) return false;
            defer rime.candidate_list_end(&iterator);
            for (0..max_search) |index| {
                if (rime.candidate_list_next(&iterator) == 0) return false;
                if (std.mem.eql(u8, std.mem.span(iterator.candidate.text orelse continue), word)) break :found index;
            }
            return false;
        };
        return rime.select_candidate(self.session, index) != 0;
    }

    /// Chooses the words again in librime, one after the other, so that it learns them and what
    /// they make together. Words that librime doesn't know there teach it nothing.
    pub fn learn(self: *Rime, parts: protocol.Parts) void {
        const rime = &self.library.functions;
        var letters: [protocol.max_letters]u8 = undefined;
        var length: usize = 0;
        var each = parts;
        while (each.next() catch return) |part| {
            if (part.letters.len > letters.len - length) return;
            @memcpy(letters[length..][0..part.letters.len], part.letters);
            length += part.letters.len;
        }
        if (!protocol.isSpelling(letters[0..length]) or !self.setInput(letters[0..length])) return;
        defer rime.clear_composition(self.session);
        each = parts;
        while (each.next() catch return) |part| if (!self.select(part.word)) return;
        // The last choice commits already, unless the schema waits for a key.
        _ = rime.commit_composition(self.session);
        var commit: Commit = .{};
        if (rime.get_commit(self.session, &commit) != 0) _ = rime.free_commit(&commit);
    }
};

test "letters are counted without the spaces between syllables" {
    try std.testing.expectEqual(5, countLetters("ni hao"));
    try std.testing.expectEqual(5, countLetters("l\u{fc} you"));
    try std.testing.expectEqual(5, countLetters("xi'an"));
}

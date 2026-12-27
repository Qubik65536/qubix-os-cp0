//! Where the catalogue and the packages come from: a folder, or a web server over HTTP.
//!
//! QUBIX_STORE names a folder that holds `index` and the packages, as sample/store does.
//! QUBIX_STORE_URL, or `store-url` in the settings file, names an index on a web server, such as
//! https://example.org/qubix/index. No public store exists yet, so none is set by default.
//! A download from the web runs in the background, so the screen never waits for it. It needs
//! HTTPS, because the checksum of a package is only as good as the way the catalogue came.

const std = @import("std");
const catalogues = @import("catalogue.zig");
const package = @import("package.zig");

/// The longest web address or path the Store keeps.
pub const max_place = 512;
/// How long a download from the web may go without a byte before it stops.
pub const timeout_ms = 20_000;
/// How often a server may send a download on to another address.
const max_redirects = 3;
/// The most that one look at a download counts, because the app may have been paused since the
/// last one, and the server is not to blame for that.
const max_step_ms = 1000;

/// The value of `store-url` in a settings file of `key value` lines.
pub fn storeUrlIn(text: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t");
        const key = words.next() orelse continue;
        if (!std.mem.eql(u8, key, "store-url")) continue;
        const value = words.next() orelse return null;
        return if (catalogues.isWebAddress(value)) value else null;
    }
    return null;
}

pub const Source = union(enum) {
    none,
    /// A folder with the index and the packages.
    folder: []const u8,
    /// The web address of the index.
    web: []const u8,

    /// A folder first, then a web address from the environment, then one from the settings.
    pub fn choose(environment: *const std.process.Environ.Map, settings: ?[]const u8) Source {
        if (environment.get("QUBIX_STORE")) |folder| if (folder.len > 0) return .{ .folder = folder };
        if (environment.get("QUBIX_STORE_URL")) |address| if (catalogues.isWebAddress(address)) return .{ .web = address };
        if (settings) |text| if (storeUrlIn(text)) |address| return .{ .web = address };
        return .none;
    }

    /// The path or web address of the index.
    pub fn indexPlace(self: Source, buffer: *[max_place]u8) ![]const u8 {
        return switch (self) {
            .none => error.NoStore,
            .folder => |folder| std.fmt.bufPrint(buffer, "{s}/index", .{folder}),
            .web => |address| address,
        };
    }

    /// The path or web address of a package. A relative one lies beside the index.
    pub fn packagePlace(self: Source, place: []const u8, buffer: *[max_place]u8) ![]const u8 {
        switch (self) {
            .none => return error.NoStore,
            .folder => |folder| {
                if (catalogues.isWebAddress(place)) return error.WebPackageInFolder;
                return std.fmt.bufPrint(buffer, "{s}/{s}", .{ folder, place });
            },
            .web => |address| {
                if (catalogues.isWebAddress(place)) return place;
                const slash = std.mem.lastIndexOfScalar(u8, address, '/') orelse return error.BadAddress;
                return std.fmt.bufPrint(buffer, "{s}/{s}", .{ address[0..slash], place });
            },
        }
    }
};

/// Whether an address is safe to download from: over HTTPS, or from this computer itself, as in a
/// test. Over plain HTTP anyone on the way can change the catalogue, its checksums and the packages.
fn isSecure(address: std.Uri) bool {
    if (std.ascii.eqlIgnoreCase(address.scheme, "https")) return true;
    if (!std.ascii.eqlIgnoreCase(address.scheme, "http")) return false;
    const host = switch (address.host orelse return false) {
        .raw, .percent_encoded => |text| text,
    };
    for ([_][]const u8{ "127.0.0.1", "[::1]", "localhost" }) |own| if (std.ascii.eqlIgnoreCase(host, own)) return true;
    return false;
}

/// One download over HTTP in the background, into memory or into a file, with its checksum.
/// The app looks at `received` on each tick, and at the rest once `finished` says so.
pub const Transfer = struct {
    io: std.Io = undefined,
    address: [max_place]u8 = undefined,
    address_length: usize = 0,
    sink: Sink = .{ .memory = &.{} },
    /// More than this many bytes is an error.
    limit: u64 = 0,
    received: std.atomic.Value(u64) = .init(0),
    stop: std.atomic.Value(bool) = .init(false),
    done: std.atomic.Value(bool) = .init(false),
    hasher: package.Sha256 = .init(.{}),
    result: anyerror!void = {},
    future: ?std.Io.Future(void) = null,
    /// What had come at the last look, and the time since it last grew.
    seen: u64 = 0,
    waited_ms: u32 = 0,

    pub const Sink = union(enum) {
        memory: []u8,
        file: std.Io.File,
    };

    fn receive(self: *Transfer, response: *std.http.Client.Response) !void {
        if (response.head.status != .ok) return error.HttpStatus;
        if (response.head.content_encoding != .identity) return error.Compressed;
        var transfer_buffer: [4096]u8 = undefined;
        const whole = response.head.content_length;
        const body = response.reader(&transfer_buffer);
        var chunk: [4096]u8 = undefined;
        var total: u64 = 0;
        while (!self.stop.load(.acquire)) {
            // Whatever has arrived, so that the progress moves with the network.
            var vector = [_][]u8{&chunk};
            const length = body.readVec(&vector) catch |err| switch (err) {
                // A connection that closes early leaves the rest out.
                error.EndOfStream => return if (total < whole orelse 0) error.CutShort,
                error.ReadFailed => return response.bodyErr() orelse error.ReadFailed,
            };
            if (total + length > self.limit) return error.TooBig;
            switch (self.sink) {
                .memory => |memory| @memcpy(memory[total..][0..length], chunk[0..length]),
                .file => |file| try file.writePositionalAll(self.io, chunk[0..length], total),
            }
            self.hasher.update(chunk[0..length]);
            total += length;
            self.received.store(total, .release);
        }
        return error.Canceled;
    }

    /// Follows the server to other addresses itself, as each of them must be secure too.
    fn get(self: *Transfer) !void {
        var client: std.http.Client = .{ .allocator = std.heap.page_allocator, .io = self.io };
        defer client.deinit();
        var address = try std.Uri.parse(self.address[0..self.address_length]);
        // A file host may send a signed address of more than a thousand bytes.
        var redirects: [16 * 1024]u8 = undefined;
        var room: []u8 = &redirects;
        for (0..max_redirects + 1) |_| {
            if (!isSecure(address)) return error.NotSecure;
            // Uncompressed, so that the checksum is of the bytes the catalogue lists.
            var request = try client.request(.GET, address, .{ .keep_alive = false, .redirect_behavior = .unhandled, .headers = .{ .accept_encoding = .omit } });
            defer request.deinit();
            try request.sendBodiless();
            var response = try request.receiveHead(&.{});
            if (response.head.status.class() != .redirect) return self.receive(&response);
            const location = response.head.location orelse return error.HttpStatus;
            if (location.len > room.len) return error.AddressTooLong;
            @memcpy(room[0..location.len], location);
            address = try address.resolveInPlace(location.len, &room);
        }
        return error.TooManyHttpRedirects;
    }

    fn work(self: *Transfer) void {
        defer self.done.store(true, .release);
        self.result = self.get();
    }

    /// Starts the download. It fails without room for a second task: here a silent server would stop the whole app.
    pub fn start(self: *Transfer, io: std.Io, address: []const u8, sink: Sink, limit: u64) !void {
        if (self.future != null) return error.Busy;
        if (address.len > max_place) return error.AddressTooLong;
        self.* = .{ .io = io, .sink = sink, .limit = limit, .address_length = address.len };
        if (sink == .memory) self.limit = @min(limit, sink.memory.len);
        @memcpy(self.address[0..address.len], address);
        self.future = try io.concurrent(work, .{self});
    }

    pub fn isRunning(self: *const Transfer) bool {
        return self.future != null;
    }

    /// True once, when the download has ended. Then `result`, `received` and `hasher` are
    /// final.
    pub fn finished(self: *Transfer) bool {
        var future = self.future orelse return false;
        if (!self.done.load(.acquire)) return false;
        future.await(self.io);
        self.future = null;
        return true;
    }

    /// Whether nothing has come for longer than the Store waits. The app asks on each tick,
    /// with the time since the last one.
    pub fn isSilent(self: *Transfer, elapsed_ms: u32) bool {
        const received = self.received.load(.acquire);
        self.waited_ms = if (received != self.seen) 0 else self.waited_ms + @min(elapsed_ms, max_step_ms);
        self.seen = received;
        return self.waited_ms > timeout_ms;
    }

    /// Stops the download and waits for it. A read that waits for the network ends at once.
    pub fn cancel(self: *Transfer) void {
        var future = self.future orelse return;
        self.stop.store(true, .release);
        future.cancel(self.io);
        self.future = null;
        self.result = error.Canceled;
    }

    pub fn bytes(self: *const Transfer) []const u8 {
        return switch (self.sink) {
            .memory => |memory| memory[0..self.received.load(.acquire)],
            .file => &.{},
        };
    }
};

test "a folder comes first, then a web address, and none is set by default" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(Source.none, Source.choose(&environment, null));
    try std.testing.expectEqualStrings("https://example.org/b/index", Source.choose(&environment, "theme orange\nstore-url https://example.org/b/index\n").web);
    try environment.put("QUBIX_STORE_URL", "https://example.org/a/index");
    try std.testing.expectEqualStrings("https://example.org/a/index", Source.choose(&environment, null).web);
    try environment.put("QUBIX_STORE", "sample/store");
    try std.testing.expectEqualStrings("sample/store", Source.choose(&environment, null).folder);
    try std.testing.expect(storeUrlIn("store-url ftp://example.org/index\n") == null);
}

test "a package lies beside the index unless it has its own address" {
    var buffer: [max_place]u8 = undefined;
    const web: Source = .{ .web = "https://example.org/qubix/index" };
    try std.testing.expectEqualStrings("https://example.org/qubix/packages/a.tar", try web.packagePlace("packages/a.tar", &buffer));
    try std.testing.expectEqualStrings("https://example.org/a.tar", try web.packagePlace("https://example.org/a.tar", &buffer));
    const folder: Source = .{ .folder = "sample/store" };
    try std.testing.expectEqualStrings("sample/store/packages/a.tar", try folder.packagePlace("packages/a.tar", &buffer));
    try std.testing.expectError(error.WebPackageInFolder, folder.packagePlace("https://example.org/a.tar", &buffer));
    try std.testing.expectEqualStrings("sample/store/index", try folder.indexPlace(&buffer));
}

/// A web server on this computer for the tests, which gives every request the same answer. An
/// empty answer is none: the connection stays open.
pub const TestServer = struct {
    io: std.Io,
    server: std.Io.net.Server,
    answer: []const u8,
    future: std.Io.Future(void) = undefined,
    address: [64]u8 = undefined,

    fn serve(self: *TestServer) void {
        const stream = self.server.accept(self.io) catch return;
        defer stream.close(self.io);
        var buffer: [1024]u8 = undefined;
        var reader = stream.reader(self.io, &buffer);
        // The request ends with an empty line.
        while (reader.interface.takeDelimiterInclusive('\n')) |line| {
            if (line.len <= 2) break;
        } else |_| return;
        if (self.answer.len == 0) {
            std.Io.sleep(self.io, .fromMilliseconds(30_000), .awake) catch {};
            return;
        }
        var writer = stream.writer(self.io, &.{});
        writer.interface.writeAll(self.answer) catch {};
    }

    pub fn start(self: *TestServer, io: std.Io, answer: []const u8) ![]const u8 {
        const any: std.Io.net.IpAddress = .{ .ip4 = .loopback(0) };
        self.* = .{ .io = io, .server = try any.listen(io, .{}), .answer = answer };
        self.future = try io.concurrent(serve, .{self});
        return std.fmt.bufPrint(&self.address, "http://127.0.0.1:{d}/index", .{self.server.socket.address.getPort()});
    }

    pub fn stop(self: *TestServer) void {
        self.future.cancel(self.io);
        self.server.deinit(self.io);
    }
};

pub var test_server: TestServer = undefined;

test "a download that the server cuts short is an error, and a whole one isn't" {
    const io = std.testing.io;
    const answers = [_]struct { []const u8, ?anyerror }{
        .{ "HTTP/1.1 200 OK\r\nContent-Length: 13\r\n\r\nqubix-store 1", null },
        .{ "HTTP/1.1 200 OK\r\nContent-Length: 5000\r\n\r\nqubix-store 1", error.CutShort },
    };
    for (answers) |answer| {
        const address = try test_server.start(io, answer[0]);
        defer test_server.stop();
        var memory: [64]u8 = undefined;
        var transfer: Transfer = .{};
        try transfer.start(io, address, .{ .memory = &memory }, memory.len);
        while (!transfer.finished()) try std.Io.sleep(io, .fromMilliseconds(5), .awake);
        if (answer[1]) |problem| try std.testing.expectError(problem, transfer.result) else {
            try transfer.result;
            try std.testing.expectEqualStrings("qubix-store 1", transfer.bytes());
        }
    }
}

test "a download from a server that doesn't answer stops at once" {
    const io = std.testing.io;
    const address = try test_server.start(io, "");
    defer test_server.stop();
    var memory: [64]u8 = undefined;
    var transfer: Transfer = .{};
    try transfer.start(io, address, .{ .memory = &memory }, memory.len);
    try std.Io.sleep(io, .fromMilliseconds(100), .awake);
    const before = std.Io.Clock.awake.now(io);
    transfer.cancel();
    try std.testing.expect(before.durationTo(std.Io.Clock.awake.now(io)).toMilliseconds() < 5_000);
    try std.testing.expect(!transfer.isRunning());
}

test "without room for a second task a download fails at once, and the next one works" {
    const io = std.testing.io;
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    const silent = try test_server.start(io, "");
    var memory: [64]u8 = undefined;
    var transfer: Transfer = .{};
    {
        defer test_server.stop();
        const before = std.Io.Clock.awake.now(io);
        try std.testing.expectError(error.ConcurrencyUnavailable, transfer.start(threaded.io(), silent, .{ .memory = &memory }, memory.len));
        try std.testing.expect(before.durationTo(std.Io.Clock.awake.now(io)).toMilliseconds() < 5_000);
        try std.testing.expect(!transfer.isRunning() and !transfer.finished());
    }
    const address = try test_server.start(io, "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    defer test_server.stop();
    try transfer.start(io, address, .{ .memory = &memory }, memory.len);
    while (!transfer.finished()) try std.Io.sleep(io, .fromMilliseconds(5), .awake);
    try transfer.result;
    try std.testing.expectEqualStrings("ok", transfer.bytes());
}

test "a server that stays silent is noticed, and a pause of the app isn't silence" {
    var transfer: Transfer = .{};
    // Ten minutes in the background are one step.
    try std.testing.expect(!transfer.isSilent(600_000));
    for (0..19) |_| try std.testing.expect(!transfer.isSilent(1000));
    transfer.received.store(1, .release);
    try std.testing.expect(!transfer.isSilent(1000));
    for (0..20) |_| try std.testing.expect(!transfer.isSilent(1000));
    try std.testing.expect(transfer.isSilent(1000));
}

/// How a transfer from an address ends.
fn testTransfer(address: []const u8) !void {
    var transfer: Transfer = .{};
    var memory: [64]u8 = undefined;
    try transfer.start(std.testing.io, address, .{ .memory = &memory }, memory.len);
    while (!transfer.finished()) try std.Io.sleep(std.testing.io, .fromMilliseconds(5), .awake);
    return transfer.result;
}

test "only HTTPS and this computer itself are secure" {
    for ([_][]const u8{ "https://example.org/index", "HTTPS://example.org/index", "http://127.0.0.1:80/index", "http://[::1]:8000/index", "http://localhost/index" }) |address|
        try std.testing.expect(isSecure(try std.Uri.parse(address)));
    for ([_][]const u8{ "http://example.org/index", "http://127.0.0.1.example.org/index", "http://127.0.0.1@example.org/index", "http://localhost.example.org/", "http://192.0.2.1/index", "ftp://127.0.0.1/index" }) |address|
        try std.testing.expect(!isSecure(try std.Uri.parse(address)));
    // Refused before anything is sent.
    try std.testing.expectError(error.NotSecure, testTransfer("http://example.org/index"));
}

test "a server can send a download on, but only to a secure address" {
    const io = std.testing.io;
    var target: TestServer = undefined;
    const there = try target.start(io, "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    defer target.stop();
    var buffer: [256]u8 = undefined;
    for ([_][]const u8{ there, "http://example.org/index" }, [_]?anyerror{ null, error.NotSecure }) |location, problem| {
        const address = try test_server.start(io, try std.fmt.bufPrint(&buffer, "HTTP/1.1 302 Found\r\nLocation: {s}\r\nContent-Length: 0\r\n\r\n", .{location}));
        defer test_server.stop();
        if (problem) |expected| try std.testing.expectError(expected, testTransfer(address)) else try testTransfer(address);
    }
}

test "a web address that can't be reached ends the transfer with an error" {
    var transfer: Transfer = .{};
    var memory: [64]u8 = undefined;
    // Nothing listens on port 9 of this computer, so the connection is refused at once.
    try transfer.start(std.testing.io, "http://127.0.0.1:9/index", .{ .memory = &memory }, memory.len);
    while (!transfer.finished()) try std.Io.sleep(std.testing.io, .fromMilliseconds(5), .awake);
    try std.testing.expect(std.meta.isError(transfer.result));
}

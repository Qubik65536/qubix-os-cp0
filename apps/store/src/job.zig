//! An install or an update, a step at a time: download the package, check its size and
//! checksum, unpack it beside the apps folder and move it in. The steps run on the app's ticks,
//! so the screen never waits, and a download from the web runs in the background meanwhile.
//! Until the app moves in, cancelling leaves everything as it was.

const std = @import("std");
const catalogues = @import("catalogue.zig");
const installed_apps = @import("installed.zig");
const package = @import("package.zig");
const sources = @import("source.zig");
const versions = @import("version.zig");
const Text = @import("text.zig").Text;

const Folders = installed_apps.Folders;

/// How long a download from the web may go without a byte before it stops.
pub const timeout_ms = 20_000;
/// How much of a package a tick copies from a folder.
const chunk_size = 16 * 1024;

pub const Phase = enum {
    idle,
    downloading,
    checking,
    unpacking,
    done,
    failed,
    cancelled,
};

pub const Kind = enum { install, update };

pub const Job = struct {
    io: std.Io = undefined,
    phase: Phase = .idle,
    kind: Kind = .install,
    name: Text(catalogues.max_name) = .{},
    version: Text(versions.max_length) = .{},
    size: u64 = 0,
    sha256: [32]u8 = undefined,
    received: u64 = 0,
    hasher: package.Sha256 = .init(.{}),
    folders: ?Folders = null,
    parent: ?std.Io.Dir = null,
    /// The package in a store folder.
    from: ?std.Io.File = null,
    /// The download in the work folder.
    to: ?std.Io.File = null,
    on_web: bool = false,
    transfer: sources.Transfer = .{},
    /// Time since the last byte from the web.
    waited_ms: u32 = 0,
    problem: ?anyerror = null,
    chunk: [chunk_size]u8 = undefined,

    pub fn isBusy(self: *const Job) bool {
        return switch (self.phase) {
            .downloading, .checking, .unpacking => true,
            else => false,
        };
    }

    /// The share of the package downloaded, from 0 to 100.
    pub fn percent(self: *const Job) u8 {
        if (self.size == 0) return 0;
        return @intCast(@min(100, self.received * 100 / self.size));
    }

    /// Closes the files and deletes the download and the unpacked folder.
    fn clear(self: *Job) void {
        if (self.from) |file| file.close(self.io);
        if (self.to) |file| file.close(self.io);
        self.from = null;
        self.to = null;
        const parent = self.parent orelse return;
        var buffer: [160]u8 = undefined;
        parent.deleteFile(self.io, installed_apps.downloadPath(self.name.get(), &buffer)) catch {};
        parent.deleteTree(self.io, installed_apps.unpackPath(self.name.get(), &buffer)) catch {};
        parent.close(self.io);
        self.parent = null;
    }

    fn fail(self: *Job, problem: anyerror) void {
        if (self.transfer.isRunning()) self.transfer.cancel();
        self.clear();
        self.problem = problem;
        self.phase = .failed;
        std.log.info("can't install {s}: {t}", .{ self.name.get(), problem });
    }

    fn open(self: *Job, source: sources.Source, entry: *const catalogues.Entry) !void {
        const folders = self.folders orelse return error.NoAppsFolder;
        try folders.prepare();
        self.parent = try folders.openParent();
        var path_buffer: [160]u8 = undefined;
        const download_path = installed_apps.downloadPath(self.name.get(), &path_buffer);
        self.to = try self.parent.?.createFile(self.io, download_path, .{ .read = true });
        var place_buffer: [sources.max_place]u8 = undefined;
        const place = try source.packagePlace(entry.package, &place_buffer);
        switch (source) {
            .none => return error.NoStore,
            .folder => self.from = try std.Io.Dir.cwd().openFile(self.io, place, .{}),
            .web => {
                self.on_web = true;
                try self.transfer.start(self.io, place, .{ .file = self.to.? }, self.size);
            },
        }
    }

    /// Starts installing or updating an app from the catalogue.
    pub fn begin(self: *Job, io: std.Io, folders: ?Folders, source: sources.Source, entry: *const catalogues.Entry, kind: Kind) void {
        if (self.isBusy()) return;
        self.* = .{
            .io = io,
            .phase = .downloading,
            .kind = kind,
            .name = .init(entry.name),
            .version = .init(entry.version),
            .size = entry.size,
            .sha256 = entry.sha256,
            .folders = folders,
        };
        self.open(source, entry) catch |err| self.fail(err);
    }

    /// Copies a chunk from the store folder, or looks how far the web is.
    fn download(self: *Job, elapsed_ms: u32) !void {
        if (self.on_web) {
            const received = self.transfer.received.load(.acquire);
            self.waited_ms = if (received != self.received) 0 else self.waited_ms +| elapsed_ms;
            self.received = received;
            if (self.transfer.finished()) {
                try self.transfer.result;
                self.hasher = self.transfer.hasher;
                self.received = self.transfer.received.load(.acquire);
            } else if (self.waited_ms > timeout_ms) {
                return error.Timeout;
            } else return;
        } else {
            // A job shown for a picture has no file, and stays where it is.
            const from = self.from orelse return;
            const length = try from.readPositional(self.io, &.{&self.chunk}, self.received);
            if (length > 0) {
                if (self.received + length > self.size) return error.WrongSize;
                try self.to.?.writePositionalAll(self.io, self.chunk[0..length], self.received);
                self.hasher.update(self.chunk[0..length]);
                self.received += length;
                return;
            }
        }
        if (self.received != self.size) return error.WrongSize;
        self.phase = .checking;
    }

    fn unpackAndMove(self: *Job) !void {
        const parent = self.parent.?;
        var path_buffer: [160]u8 = undefined;
        const path = installed_apps.unpackPath(self.name.get(), &path_buffer);
        parent.deleteTree(self.io, path) catch {};
        var folder = try parent.createDirPathOpen(self.io, path, .{});
        defer folder.close(self.io);
        var buffer: [4096]u8 = undefined;
        var reader = self.to.?.reader(self.io, &buffer);
        try package.unpack(self.io, &reader.interface, folder, .{ .name = self.name.get(), .version = self.version.get() });
        try self.folders.?.commit(self.name.get());
    }

    /// One step. The app calls it on each tick while the job is busy.
    pub fn step(self: *Job, elapsed_ms: u32) void {
        switch (self.phase) {
            .downloading => self.download(elapsed_ms) catch |err| self.fail(err),
            .checking => {
                if (!std.mem.eql(u8, &self.hasher.finalResult(), &self.sha256)) return self.fail(error.ChecksumMismatch);
                self.phase = .unpacking;
            },
            .unpacking => {
                self.unpackAndMove() catch |err| return self.fail(err);
                self.clear();
                self.phase = .done;
            },
            else => {},
        }
    }

    /// Stops before the app moves in, and leaves everything as it was.
    pub fn cancel(self: *Job) void {
        if (!self.isBusy()) return;
        if (self.transfer.isRunning()) self.transfer.cancel();
        self.clear();
        self.phase = .cancelled;
    }

    /// A download this far along, for a picture. It has no files and never moves on.
    pub fn showing(entry: *const catalogues.Entry, kind: Kind, percent_done: u8) Job {
        return .{
            .phase = .downloading,
            .kind = kind,
            .name = .init(entry.name),
            .version = .init(entry.version),
            .size = entry.size,
            // Rounded up, so that the percent shown is the one asked for.
            .received = (entry.size * @min(percent_done, 100) + 99) / 100,
        };
    }
};

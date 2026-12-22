//! An invented laptop that plays music over Bluetooth, for the emulator, tests and pictures. It asks
//! to pair a moment after others can see this device, and then plays two songs of one album over and
//! over, with its cover from sample_art.zig.

const kit = @import("kit");
const receiver = @import("receiver.zig");

const Device = receiver.Device;
const Receiver = receiver.Receiver;

const path = "/sample/laptop";
/// How long the laptop takes to find this device, and to connect after a yes.
const find_ms = 3000;
const connect_ms = 800;

const Song = struct { title: []const u8, artist: []const u8, seconds: u32 };

const songs = [_]Song{
    .{ .title = "Glass Garden", .artist = "Nora Vale", .seconds = 226 },
    .{ .title = "Field Notes", .artist = "Nora Vale", .seconds = 198 },
};

fn playSong(device: *Device, song: Song) void {
    device.title.set(song.title);
    device.artist.set(song.artist);
    device.cover.set("4");
    device.length_ms = @as(u64, song.seconds) * 1000;
    device.position_ms = 0;
}

fn other(device: *const Device) Song {
    return songs[if (device.length_ms == @as(u64, songs[0].seconds) * 1000) 1 else 0];
}

/// Connects at once and plays the first song, as in the pictures.
pub fn connect(self: *Receiver) void {
    self.connections += 1;
    self.devices[0] = .{
        .path = .of(path),
        .is_paired = true,
        .is_connected = true,
        .is_streaming = true,
        .order = self.connections,
        .transport = .of(path ++ "/fd0"),
        .player = .of(path ++ "/player0"),
        .status = .playing,
    };
    self.devices[0].name.set("Sample Laptop");
    playSong(&self.devices[0], songs[0]);
    self.device_count = 1;
}

pub fn control(device: *Device, command: receiver.Command) void {
    switch (command) {
        .play => device.status = .playing,
        .pause => device.status = .paused,
        .next, .previous => playSong(device, other(device)),
    }
    device.is_streaming = device.status == .playing;
}

fn ask(self: *Receiver) void {
    self.question = .{ .path = .of(path), .name = .{}, .code = 482913, .caller = .{ .serial = 0, .wants_reply = false, .length = 0 } };
    self.question.?.name.set("Sample Laptop");
}

/// Lets the time pass, as Receiver.work.
pub fn work(self: *Receiver, elapsed_ms: u32) void {
    if (self.state == .asking) {
        self.state = .ready;
        self.name.set("sample-device");
    }
    if (self.device_count > 0) {
        const device = &self.devices[0];
        if (device.position_ms >= device.length_ms) playSong(device, other(device));
    }
    const left = self.visible_left_ms orelse return;
    const shown = receiver.visible_ms - left;
    if (self.allowed.length > 0) {
        self.sample_ms += elapsed_ms;
        if (self.sample_ms < connect_ms) return;
        self.stopVisible();
        return connect(self);
    }
    self.sample_ms = 0;
    if (shown >= find_ms and self.question == null and self.refused_count == 0 and self.device_count == 0) ask(self);
}

//! Headless is a termio backend that owns no PTY and spawns no subprocess.
//! All PTY writes (key events, OSC responses, queued writes from the stream
//! handler) are forwarded to a C callback; resize events are forwarded to a
//! separate callback. Raw bytes from an external source are pushed into the
//! terminal parser via Termio.processOutput on the main thread.
//!
//! Grove uses this to let a separate daemon (grove-ptyd) own the real PTY
//! across app quit/relaunch: the daemon reads/writes the PTY and exchanges
//! bytes with the app over a Unix socket; the app-side Ghostty surface only
//! renders and parses.
const Headless = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;
const renderer = @import("../renderer.zig");
const terminal = @import("../terminal/main.zig");
const termio = @import("../termio.zig");
const ProcessInfo = @import("../pty.zig").ProcessInfo;

pub const WriteFn = *const fn (
    userdata: ?*anyopaque,
    ptr: [*]const u8,
    len: usize,
) callconv(.c) void;

pub const ResizeFn = *const fn (
    userdata: ?*anyopaque,
    cols: u16,
    rows: u16,
) callconv(.c) void;

pub const Config = struct {
    userdata: ?*anyopaque = null,
    write_cb: ?WriteFn = null,
    resize_cb: ?ResizeFn = null,
};

cfg: Config,

pub fn init(alloc: Allocator, cfg: Config) !Headless {
    _ = alloc;
    return .{ .cfg = cfg };
}

pub fn deinit(self: *Headless) void {
    _ = self;
}

pub fn initTerminal(self: *Headless, term: *terminal.Terminal) void {
    _ = self;
    _ = term;
}

pub fn threadEnter(
    self: *Headless,
    alloc: Allocator,
    io: *termio.Termio,
    td: *termio.Termio.ThreadData,
) !void {
    _ = self;
    _ = alloc;
    _ = io;
    td.backend = .{ .headless = .{} };
}

pub fn threadExit(self: *Headless, td: *termio.Termio.ThreadData) void {
    _ = self;
    _ = td;
}

pub fn focusGained(
    self: *Headless,
    td: *termio.Termio.ThreadData,
    focused: bool,
) !void {
    _ = self;
    _ = td;
    _ = focused;
}

pub fn resize(
    self: *Headless,
    grid_size: renderer.GridSize,
    screen_size: renderer.ScreenSize,
) !void {
    _ = screen_size;
    if (self.cfg.resize_cb) |cb| {
        cb(
            self.cfg.userdata,
            @intCast(grid_size.columns),
            @intCast(grid_size.rows),
        );
    }
}

pub fn queueWrite(
    self: *Headless,
    alloc: Allocator,
    td: *termio.Termio.ThreadData,
    data: []const u8,
    linefeed: bool,
) !void {
    _ = alloc;
    _ = td;

    const cb = self.cfg.write_cb orelse return;

    if (!linefeed) {
        cb(self.cfg.userdata, data.ptr, data.len);
        return;
    }

    // Expand lone \r to \r\n using a stack buffer. Exec's queueWrite
    // does the same for the "paste with linefeed" path.
    var buf: [256]u8 = undefined;
    var i: usize = 0;
    while (i < data.len) {
        var j: usize = 0;
        while (i < data.len and j + 1 < buf.len) : (i += 1) {
            const ch = data[i];
            if (ch == '\r') {
                buf[j] = '\r';
                buf[j + 1] = '\n';
                j += 2;
            } else {
                buf[j] = ch;
                j += 1;
            }
        }
        cb(self.cfg.userdata, &buf, j);
    }
}

pub fn childExitedAbnormally(
    self: *Headless,
    gpa: Allocator,
    t: *terminal.Terminal,
    exit_code: u32,
    runtime_ms: u64,
) !void {
    _ = self;
    _ = gpa;
    _ = t;
    _ = exit_code;
    _ = runtime_ms;
}

pub fn getProcessInfo(
    self: *Headless,
    comptime info: ProcessInfo,
) ?ProcessInfo.Type(info) {
    _ = self;
    return null;
}

/// Thread-local state for the headless backend. Empty; kept so the
/// termio.backend.ThreadData union carries a variant per Kind.
pub const ThreadData = struct {
    pub fn deinit(self: *ThreadData, alloc: Allocator) void {
        _ = self;
        _ = alloc;
    }
};

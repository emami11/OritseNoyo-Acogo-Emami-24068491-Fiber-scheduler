//! Context (matching the assembly layout) and the Fiber type: context, 64 KiB stack and data pointer.

pub const Context = extern struct {
    rip: ?*anyopaque,
    rsp: ?*anyopaque,
    rbx: ?*anyopaque,
    rbp: ?*anyopaque,
    r12: ?*anyopaque,
    r13: ?*anyopaque,
    r14: ?*anyopaque,
    r15: ?*anyopaque,
};

pub const Fiber = struct {
    context: Context,
    // 64 KiB: headroom for deeper calls. The 4096 bytes suggested in the
    // assignment is enough for the small demos but leaves little margin.
    stack: [64 * 1024]u8 align(16),
    data: ?*anyopaque,

    pub fn init(
        self: *Fiber,
        function: *const fn () void,
        data: ?*anyopaque,
    ) void {
        self.data = data;

        var stack_pointer: usize =
            @intFromPtr(&self.stack) + self.stack.len;

        // Align the stack.
        stack_pointer &= ~@as(usize, 15);

        // Reserve the System V AMD64 red zone.
        stack_pointer -= 128;

        // set_context() pushes RIP before ret.
        // This gives the fiber the required SysV stack alignment
        // when its function begins execution.
        stack_pointer -= 8;

        self.context = .{
            .rip = @constCast(@ptrCast(function)),
            .rsp = @ptrFromInt(stack_pointer),

            .rbx = null,
            .rbp = null,
            .r12 = null,
            .r13 = null,
            .r14 = null,
            .r15 = null,
        };
    }

    pub fn get_context(self: *Fiber) *Context {
        return &self.context;
    }

    pub fn get_data(self: *Fiber) ?*anyopaque {
        return self.data;
    }
};
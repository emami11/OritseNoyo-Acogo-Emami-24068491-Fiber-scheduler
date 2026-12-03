# Fiber Scheduler in Zig

For the Advanced Systems Programming assignments a small cooperative fiber runtime has been written in Zig. A single thread is used for everything. Runtime threads or POSIX threads are not utilised, as requirments indicate. Within the fiber runtime switching only occurs whilst the fibers choose to do so. This can be done by calling `fiber_exit()` or `yield()`.

X86-64 assembly from `ct_lib/context.s` provides the low level part for restoring and saving CPU state for the fiber runtime. The fiber runtime has also utilised original code for every other part. It is often said that three stages were used.

| Stage | What was built | How to run it |
|-------|--------------|---------------|
| Task 1 | Context switching with `get_context` / `set_context`, then two hand-made fibers (`foo` and `goo`) on their own stacks | `zig build context`, `zig build fibers` |
| Task 2 | A reusable `Fiber` type and a FIFO (round-robin) `Scheduler` with `spawn`, `do_it`, `fiber_exit` and `get_data` | `zig build task2_fiber`, `zig build task2` |
| Task 3 | `yield`, a producer/consumer example that shares data between fibers, and a unit test suite | `zig build task3`, `zig build test --summary all` |

## Contents

1. [Building and running](#building-and-running)
2. [What is in the repository](#what-is-in-the-repository)
3. [How context switching works](#how-context-switching-works)
4. [Task 1: context switching and fibers](#task-1-context-switching-and-fibers)
5. [Task 2: the Fiber type and the scheduler](#task-2-the-fiber-type-and-the-scheduler)
6. [Task 3: yield and producer/consumer](#task-3-yield-and-producerconsumer)
7. [Testing](#testing)
8. [Answers to the questions in the brief](#answers-to-the-questions-in-the-brief)
9. [Zig features used](#zig-features-used)
10. [Limitations](#limitations)
11. [How this matches the marking criteria](#how-this-matches-the-marking-criteria)

## Building and running

You need Linux on x86-64, because the assembly follows the System V AMD64 ABI, and a recent Zig. Everything was built and tested on the UWE CSCT cloud machine; running `zig version` there shows which Zig release that is.

```bash
git clone <this repository's URL>
cd fiber-scheduler

zig build context              # Task 1: get_context / set_context
zig build fibers               # Task 1: foo and goo as fibers
zig build task2_fiber          # Task 2: the Fiber type running foo
zig build task2                # Task 2: scheduler and shared data
zig build task3                # Task 3: yield and producer/consumer
zig build test --summary all   # unit tests
```

Each of these is a named step in `build.zig`. You can list them with `zig build -l`. Plain `zig build` does nothing on purpose, because only run steps are defined. All of them link the assembly file through one small helper:

```zig
fn addContextAssembly(exe: *std.Build.Step.Compile, b: *std.Build) void {
    exe.root_module.addAssemblyFile(b.path("ct_lib/context.s"));
}
```

## What is in the repository

```text
fiber-scheduler/
├── ct_lib/
│   ├── context.s            supplied assembly: get_context, set_context, swap_context
│   ├── context.h            supplied C header
│   └── CMakeLists.txt       supplied, not used by the Zig build
├── src/
│   ├── task1_context.zig    Task 1: get_context / set_context demo
│   ├── task1_fibers.zig     Task 1: foo and goo on separate stacks
│   ├── fiber.zig            Task 2: Context and the Fiber type
│   ├── task2_fiber.zig      Task 2: running foo through the Fiber type
│   ├── scheduler.zig        Tasks 2 and 3: the scheduler and the public API
│   ├── task2_scheduler.zig  Task 2: two fibers sharing a value
│   ├── task3_yield.zig      Task 3: basic yield and producer/consumer
│   ├── yield_test.zig       unit tests
│   ├── main.zig             early one-fiber experiment, kept but not built
│   └── screenshots/         the screenshots used in this README
├── build.zig
├── README.md
└── .gitignore
```

## How context switching works

To pause a function and carry on with it later, you need to save three things: where it was (the instruction pointer, `rip`), where its stack is (`rsp`), and the callee-saved registers that the calling convention says it can rely on (`rbx`, `rbp`, `r12` to `r15`). Together that is a `Context`:

```zig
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
```

`Context` is an `extern struct`, so the fields are laid out in the same order as in C, which is what the assembly expects. The brief writes the fields as `?*u64`; here they are `?*anyopaque`, which is also an 8-byte nullable pointer, so the layout is the same.

The assembly provides three functions:

| Function | What it does |
|----------|--------------|
| `get_context(c)` | Saves the current state into `c`. Later, execution can resume at the line after this call, so it can seem to return twice. |
| `set_context(c)` | Restores a saved state. It never returns to where it was called from. |
| `swap_context(out, in)` | Saves the current state into `out` and loads `in`, in a single step. |

A fiber is then a `Context` that points at a function, plus a stack of its own. The stack pointer is part of the context, so switching context also switches stack.

## Task 1: context switching and fibers

### Task 1a: get_context and set_context

`src/task1_context.zig` is the brief's pseudo-code in Zig. It saves a context, prints a message, and the first time through it jumps back to the saved point:

```zig
pub fn main() void {
    var context: Context = undefined;

    var x: i32 = 0;
    const volatile_x: *volatile i32 = &x;

    _ = get_context(&context);

    std.debug.print("a message\n", .{});

    if (volatile_x.* == 0) {
        volatile_x.* += 1;
        set_context(&context);
    }
}
```

In the first instance `x` can be 0. Execution can be sent back to just after `get_context` by `set_context` and then `x` also becomes 1. A message might be printed for the second time whilst this specific occurence happens. `x` is 1 so programs end occurs and the certain `if` condition might be skipped.

`x` can be read via a `*volatile` pointer in regards to the original brief. The compiler might optimise the check and it is often said that `x` may be decided to remain 0. This can be seen as always true because `x` may not be altered by any visible aspect.

```bash
zig build context
```

![Task 1 context output](src/screenshots/task1_context.png)

```text
a message
a message
```

### Task 1b: foo and goo as fibers

`foo` and `goo` each get their own 4096-byte stack, which is the size the brief suggests, and the starting stack pointer is prepared following the brief's recipe (16-byte alignment, then skip the red zone):

```zig
fn prepare_stack(stack: *[4096]u8) ?*anyopaque {
    var stack_pointer: usize = @intFromPtr(stack) + stack.len;

    // Stacks grow downwards, so start at the top and align to 16 bytes.
    stack_pointer &= ~@as(usize, 15);

    // Leave the 128-byte red zone below the stack pointer untouched.
    stack_pointer -= 128;

    return @ptrFromInt(stack_pointer);
}
```

There are two rules here:

The stack must remain 16-byte aligned to function correctly it is often said. Because bitwise operations cannot be utilzed upon a pointer in the Zig language the pointer is turned back and masked after it is changed into a `usize` type by the individuals code. A red zone area allows for 128 bytes below the stack pointer to be used by leaf functions. For this reason the starting pointer is lowered by 128 to provide a level of safety.

Each fiber then gets a `Context` with its function as `rip` and the prepared stack as `rsp`:

```zig
foo_context = .{
    .rip = @constCast(@ptrCast(&foo)),
    .rsp = prepare_stack(&foo_stack),
    .rbx = null, .rbp = null,
    .r12 = null, .r13 = null, .r14 = null, .r15 = null,
};
```

`goo` is set up in exactly the same way with its own stack and context.

A fiber can't just `return`. Its return address would be read off its own stack, where nothing was ever put. So each fiber ends by calling `fiber_exit()`, which jumps back to a context saved in `main`:

```zig
fn fiber_exit() noreturn {
    set_context(&scheduler_context);
    unreachable;
}

fn foo() void {
    std.debug.print("you called foo\n", .{});
    foo_finished = true;
    fiber_exit();
}
```

And `main` ties it together:

```zig
pub fn main() void {
    _ = get_context(&scheduler_context);   // the "come back here" point

    // ... foo_context and goo_context are set up here ...

    if (!foo_finished) {
        set_context(&foo_context);
    }
    if (!goo_finished) {
        set_context(&goo_context);
    }

    std.debug.print("Both fibers have finished.\n", .{});
}
```

The brief asks where control goes to `goo`. It doesn't come from `foo` directly. When `foo` calls `fiber_exit()`, it jumps back to the point saved by `get_context(&scheduler_context)`. Execution carries on in `main` from that point, `foo_finished` is now true, so `foo` is skipped, and `main` starts `goo`. When `goo` exits, execution lands at the same spot again, both flags are true, and the last message prints. The `*_finished` flags are there to stop `main` from starting a fiber twice.

```bash
zig build fibers
```

![Task 1 fibers output](src/screenshots/task1_fibers.png)

```text
you called foo
you called goo
Both fibers have finished.
```

## Task 2: the Fiber type and the scheduler

### The Fiber type

In the second part of Task 1, `foo` and `goo` were treated like fibers by hand. Task 2 pulls that into a proper `Fiber` type in `src/fiber.zig`. A fiber has a context, a stack and a data pointer:

```zig
pub const Fiber = struct {
    context: Context,
    // 64 KiB: std.debug.print alone needs ~5 KB in Debug builds, so the
    // 4096 bytes suggested in the assignment overflows.
    stack: [64 * 1024]u8 align(16),
    data: ?*anyopaque,

    pub fn init(
        self: *Fiber,
        function: *const fn () void,
        data: ?*anyopaque,
    ) void {
        self.data = data;

        var stack_pointer: usize = @intFromPtr(&self.stack) + self.stack.len;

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
            .rbx = null, .rbp = null,
            .r12 = null, .r13 = null, .r14 = null, .r15 = null,
        };
    }

    pub fn get_context(self: *Fiber) *Context { return &self.context; }
    pub fn get_data(self: *Fiber) ?*anyopaque { return self.data; }
};
```

`init` does the same stack preparation as Task 1, plus the extra 8 bytes at the end. That is there so the stack pointer has the alignment the ABI expects at the first instruction of the fiber's function.

This is a bit different from the brief's UML diagram:

- The stack is an array inside the struct, so there are no separate `stack_bottom_` and `stack_top` pointers. It also means nothing is heap-allocated, so there is no destructor to write.
- The fiber stores its `data` pointer, which is needed for `get_data` later.

The stack is 64 KiB instead of 4096 bytes. A first version of the reusable `Fiber` with a 4096-byte stack crashed with a segmentation fault after the first fiber finished. `std.debug.print` uses several KB of stack in a Debug build, so there was no room left. Going to 64 KiB, aligned to 16 bytes, fixed it. The Task 1 demos still use 4096 as in the brief because they only print one line each, but there isn't much headroom there.

`src/task2_fiber.zig` is the rework of the Task 1 `foo` example using this type, as the brief asks:

```zig
if (!foo_finished) {
    foo_fiber.init(foo, null);
    set_context(foo_fiber.get_context());
}
```

```bash
zig build task2_fiber
```

![Task 2 fiber output](src/screenshots/task2_fiber.png)

```text
you called foo
foo fiber has finished.
```

### The scheduler

The scheduler is in `src/scheduler.zig`. It keeps a pool of fibers and a FIFO queue of the ones waiting to run:

```zig
const MAX_FIBERS = 64;

pub const Scheduler = struct {
    scheduler_context: Context = undefined,

    fibers: [MAX_FIBERS]Fiber = undefined,   // the pool of fibers
    queue: [MAX_FIBERS]*Fiber = undefined,   // ring buffer of fibers waiting to run

    fiber_count: usize = 0,
    queue_head: usize = 0,
    queue_tail: usize = 0,
    queue_count: usize = 0,

    current_fiber: ?*Fiber = null,
    // ...
};
```

The brief suggests a double-ended queue. This scheduler uses a fixed-size ring buffer instead. It behaves the same way as a FIFO queue, but it doesn't need an allocator. The price is a limit of 64 fibers per round.

```text
queue (capacity 64):   [ f1 ][ f2 ][ f3 ][    ][    ] ...
                         ^head              ^tail
dequeue takes from the head, enqueue adds at the tail, and both wrap around with % MAX_FIBERS
```

`spawn` takes a free slot from the pool, sets up the fiber and puts it at the back of the queue. Nothing runs yet. It also works if you call it from inside a running fiber, since the new fiber just goes to the back of the queue (a unit test covers this case).

```zig
pub fn spawn(self: *Scheduler, function: *const fn () void, data: ?*anyopaque) void {
    if (self.fiber_count >= MAX_FIBERS) {
        @panic("maximum number of fibers reached");
    }

    const fiber = &self.fibers[self.fiber_count];
    self.fiber_count += 1;

    fiber.init(function, data);
    self.enqueue(fiber);
}
```

`do_it` is the scheduler loop. It takes the next fiber off the queue and switches to it. It uses `swap_context`, which saves the scheduler's position and jumps into the fiber in one go, so when the fiber exits or yields, execution comes back to the line after the call:

```zig
pub fn do_it(self: *Scheduler) void {
    while (self.queue_count > 0) {
        const fiber = self.dequeue() orelse break;
        self.current_fiber = fiber;

        // Save the scheduler's context and switch directly into the fiber.
        swap_context(&self.scheduler_context, fiber.get_context());

        // Execution returns here after fiber_exit() or yield().
        self.current_fiber = null;
    }

    // Queue empty: every fiber has called fiber_exit(), so slots can be reused.
    self.fiber_count = 0;
}
```

`fiber_exit` finishes the current fiber by jumping back into that loop:

```zig
pub fn fiber_exit(self: *Scheduler) noreturn {
    self.current_fiber = null;
    set_context(&self.scheduler_context);
    unreachable;
}
```

For the brief's two-fiber example (also covered by a unit test, see [Testing](#testing)), this is what happens:

```text
spawn(f1)    queue: [f1]
spawn(f2)    queue: [f1, f2]
do_it()      take f1, run it, fiber_exit, back in do_it
             take f2, run it, fiber_exit, back in do_it
             queue is empty, so do_it returns
```

The brief's API is a set of plain functions (`spawn`, `do_it`, `fiber_exit`, `yield`, `get_data`). They all forward to one global scheduler called `s`:

```zig
pub var s = Scheduler{};

pub fn spawn(function: *const fn () void, data: ?*anyopaque) void { s.spawn(function, data); }
pub fn do_it() void { s.do_it(); }
pub fn yield() void { s.yield(); }
pub fn fiber_exit() noreturn { s.fiber_exit(); }
pub fn get_data() ?*anyopaque { return s.get_data(); }
```

Zig has no default arguments, so the brief's `data = nullptr` is an explicit `null` at each `spawn` call.

### get_data and sharing data

`get_data()` gives a fiber the pointer that was passed to `spawn` for it. It returns `null` if there is no running fiber:

```zig
pub fn get_data(self: *Scheduler) ?*anyopaque {
    if (self.current_fiber) |fiber| {
        return fiber.get_data();
    }
    return null;
}
```

Writing `@ptrCast(@alignCast(...))` in every fiber got repetitive, so a small generic helper does it once:

```zig
/// Typed version of get_data(): `const p = get_data_as(i32).?;`
pub fn get_data_as(comptime T: type) ?*T {
    const p = get_data() orelse return null;
    return @ptrCast(@alignCast(p));
}
```

### The shared value demo

`src/task2_scheduler.zig` is the brief's last Task 2 example. Both fibers get a pointer to the same integer, and the first one increments it:

```zig
fn fiber1() void {
    const data = scheduler.get_data() orelse {
        std.debug.print("fiber 1: no data\n", .{});
        fiber_exit();
    };
    const value: *i32 = @ptrCast(@alignCast(data));

    std.debug.print("fiber 1: {d}\n", .{value.*});
    value.* += 1;                       // fiber 2 will see this
    fiber_exit();
}

pub fn main() void {
    var shared_value: i32 = 10;

    scheduler.spawn(fiber1, &shared_value);
    scheduler.spawn(fiber2, &shared_value);

    scheduler.do_it();
    std.debug.print("Scheduler finished.\n", .{});
}
```

```bash
zig build task2
```

![Task 2 scheduler output](src/screenshots/task2.png)

```text
Before scheduler: shared_value address=7ffdbd619818
fiber 1: 10
fiber 2: 11
Scheduler finished.
```

The address is different every run, so it doesn't matter. What matters is that fiber 1 prints 10 and then increments the value, and fiber 2, which started afterwards and was given the same pointer, prints 11.

## Task 3: yield and producer/consumer

Up to now a fiber always runs to the end. `yield()` lets a running fiber pause itself, go to the back of the queue, and carry on later from the line after the call. There is no pre-emption, so a fiber only gives up control when it chooses to.

```zig
pub fn yield(self: *Scheduler) void {
    // Outside a fiber there is nothing to pause.
    const fiber = self.current_fiber orelse return;

    // Queue first, so the scheduler will find this fiber again...
    self.enqueue(fiber);

    // ...then save *this fiber's* state into its own context and jump
    // back into do_it(). When do_it() later calls swap_context() with
    // fiber.get_context(), execution continues right here.
    swap_context(fiber.get_context(), &self.scheduler_context);
}
```

This is why `swap_context` is needed. `yield` has to save the fiber's current state and switch away in one step. When `do_it` later switches back to that fiber, it carries on right after the `swap_context` call, which is just after the `yield()` the fiber made. Calling `yield()` when no fiber is running does nothing.

### Basic yield

This is the brief's example, in `src/task3_yield.zig`:

```zig
fn f1() void {
    std.debug.print("fiber 1 before\n", .{});
    sch.yield();
    std.debug.print("fiber 1 after\n", .{});
    sch.fiber_exit();
}

fn f2() void {
    std.debug.print("fiber 2\n", .{});
    sch.fiber_exit();
}
```

```text
spawn(f1), spawn(f2)   queue: [f1, f2]
f1 runs                prints "fiber 1 before", yields. queue: [f2, f1]
f2 runs                prints "fiber 2", exits.         queue: [f1]
f1 runs again          carries on after the yield, prints "fiber 1 after", exits
```

### Producer and consumer

The brief also asks for an example that uses `yield` together with `get_data` to share data. The example has a producer and a consumer that both get a pointer to the same one-slot `Channel`:

```zig
const Channel = struct {
    value: i32 = 0,
    full: bool = false, // a value is waiting to be consumed
    done: bool = false, // the producer has finished
};
```

The producer makes the squares 1, 4, 9, 16 and 25. If the previous value hasn't been taken yet, it yields until it has:

```zig
fn producer() void {
    const ch = sch.get_data_as(Channel).?;

    var i: i32 = 1;
    while (i <= 5) : (i += 1) {
        // Wait (politely) until the consumer has taken the previous value.
        while (ch.full) sch.yield();

        ch.value = i * i;
        ch.full = true;
        std.debug.print("produced {d}\n", .{ch.value});
    }

    ch.done = true;
    sch.fiber_exit();
}
```

The consumer takes a value when there is one, stops once the producer is done, and yields when there is nothing to take yet:

```zig
fn consumer() void {
    const ch = sch.get_data_as(Channel).?;

    while (true) {
        if (ch.full) {
            std.debug.print("  consumed {d}\n", .{ch.value});
            ch.full = false;
        } else if (ch.done) {
            break;
        } else {
            sch.yield(); // nothing to consume yet
        }
    }

    sch.fiber_exit();
}
```

Both are spawned with a pointer to the same channel:

```zig
var ch = Channel{};
sch.spawn(producer, &ch);
sch.spawn(consumer, &ch);
sch.do_it();
```

Because each side yields instead of spinning, they hand control back and forth. The producer fills the slot and yields, the consumer empties it and yields, and so on.

```bash
zig build task3
```

![Task 3 output - part 1](src/screenshots/task3.png)

![Task 3 output - part 2](src/screenshots/task3-2.png)

```text
--- basic yield ---
fiber 1 before
fiber 2
fiber 1 after
--- producer / consumer ---
produced 1
  consumed 1
produced 4
  consumed 4
produced 9
  consumed 9
produced 16
  consumed 16
produced 25
  consumed 25
Scheduler finished.
```

## Testing

The tests are in `src/yield_test.zig` and use Zig's built-in test framework (`test` blocks and `std.testing`). Fibers are plain `fn () void`, so they can't return anything. To check what happened, the tests write one character per event into a small global log and compare it to the expected string.

```bash
zig build test --summary all
```

![Unit test output](src/screenshots/tests.png)

```text
Build Summary: 3/3 steps succeeded; 9/9 tests passed
test success
└─ run test 9 pass (9 total)
```

| # | Test | What it checks |
|---|------|----------------|
| 1 | yield: fiber resumes after the yield, once the others have run | A yields, B runs, A carries on. The log is `ABa`. |
| 2 | yield: fibers are scheduled round-robin | Three fibers that each yield twice run in strict rotation: `xyzxyzxyz`. |
| 3 | yield outside a fiber does nothing | Calling `yield()` from the main program is harmless. |
| 4 | yield + get_data: fibers share data and each keeps its own pointer | Two fibers incrementing one shared counter across yields end on 6. |
| 5 | get_data still returns the right pointer after a yield | After other fibers have run, each fiber still gets its own `get_data` pointer. |
| 6 | slots are reused after do_it, so spawn can be used many rounds | 200 rounds of spawn and run (400 fibers in total, more than `MAX_FIBERS`) all complete. |
| 7 | spawn + do_it: fibers run to completion in FIFO order | The brief's plain Task 2 example (no yield, no data): fiber 1 runs before fiber 2, log is `12`. |
| 8 | spawn from inside a fiber queues the child | A fiber that calls `spawn` keeps running, and the new fiber runs afterwards: `pPc`. |
| 9 | producer/consumer delivers every value exactly once | Values 1 to 10 all arrive, so the sum is 55, even with the consumer spawned first. |

Test 2 uses a `comptime` function to make three different fiber functions from one definition (see the next sections for why).

## Answers to the questions in the brief

**Why is the scheduler `s` global?**
A fiber's function is `fn () void`, so it takes no arguments, and a fiber has no caller to hand it anything because it was started with `set_context`, not a call. The functions a fiber needs (`yield`, `fiber_exit`, `get_data`) therefore have to find the scheduler on their own, which means one global instance.

**Where does control go to `goo` in Task 1?**
It comes from `main`, after `foo` has jumped back to the saved scheduler context. See Task 1b above for the full explanation.

**What are some interesting variants of `get_context` and `set_context`?**
- A retry loop: save a context before something risky and jump back to it to try again.
- Early exit or error recovery: jump out of deeply nested calls straight back to a saved point. This is the idea behind `setjmp` and `longjmp` in C.
- Resumable functions, like generators: save a context, hand control away, and come back later. This is what `yield` does.
- Cooperative multitasking: give each task its own stack and context and switch between them. This is the scheduler.

**Why a ring buffer and not a deque?**
It gives the same FIFO behaviour with no allocator and constant-time enqueue and dequeue. The cost is a fixed capacity.

**Why 64 KiB stacks?**
4096 bytes was too small once `std.debug.print` was involved (see Task 2). The stacks live inside the `Fiber` structs, so 64 fibers at 64 KiB each is 4 MiB, held in the global scheduler.

## Zig features used

- **`comptime` generics.** `get_data_as(comptime T: type) ?*T` returns a correctly typed pointer to the shared data, so the fibers don't need to repeat the casts.
- **`comptime` function generation.** In the tests, `multi(comptime tag: u8) fn () void` builds a different fiber function for each tag at compile time. A fiber function can't take parameters, so this was the way to give each fiber its own identity.
- **ABI-accurate layout.** `Context` is an `extern struct` and the assembly functions use `callconv(.c)`.
- **`noreturn`** on `fiber_exit`, so the compiler knows nothing runs after it.
- **Explicit pointer and integer conversions** (`@intFromPtr`, `@ptrFromInt`, `@ptrCast`, `@alignCast`) for stack alignment and typed data access.
- **`volatile`** in the Task 1 demo, to stop the compiler optimising the `if` away.

## Limitations

Some of these come from the brief's API and some are deliberate simplifications:

- A fiber must end with `fiber_exit()`. If it just returns, behaviour is undefined, because there is no valid return address on its stack.
- Calling `do_it()` from inside a fiber is undefined.
- There can be at most 64 fibers per `do_it` round, and `spawn` panics beyond that. The slots are reused after `do_it` finishes, which test 6 checks.
- The `data` pointer has to stay valid for as long as the fiber runs. In the demos it points at a local in `main`, which lives until `do_it` returns.
- Stacks are a fixed 64 KiB with no guard page, so a stack overflow wouldn't be detected.
- Scheduling is cooperative only. A fiber that never yields or exits blocks all the others.
- It is single-threaded and only works on x86-64 Linux. Everything was built and tested in Debug mode, which is the default.
- `src/main.zig` is an early single-fiber experiment. It is kept for reference, but no build step uses it.

## How this matches the marking criteria

| Criterion | Where to look |
|-----------|---------------|
| Functionality | All three tasks run with the commands at the top of this README, and the screenshots show the output. |
| Code quality | One file per task, doc comments in the code, and the scheduler and fiber code separated from the demos. |
| Advanced techniques | `comptime` generics and `comptime` function generation, see [Zig features used](#zig-features-used). |
| Testing | Nine unit tests with `std.testing`, see [Testing](#testing). |
| Documentation | This README, with build instructions, code excerpts, screenshots and explanations. |
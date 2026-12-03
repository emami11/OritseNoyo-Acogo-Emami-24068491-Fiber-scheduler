# Fiber Scheduler in Zig

This project is a small cooperative fiber runtime written in Zig for the Advanced Systems Programming assignment. It runs on a single thread, with no POSIX threads or other runtime threads, as the brief requires. Fibers only switch when they choose to, by calling `yield()` or `fiber_exit()`.

The low-level part, saving and restoring CPU state, comes from the supplied x86-64 assembly in `ct_lib/context.s`. That file is a copy of the module's supplied library (`/opt/asp/lib`), kept inside the repository so the project builds without depending on that path. All the code above it is original, and it was built in three stages:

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
9. [Pointers used in the fiber code](#pointers-used-in-the-fiber-code)
10. [Design decisions and why](#design-decisions-and-why)
11. [Zig features used](#zig-features-used)
12. [Limitations](#limitations)
13. [How this matches the marking criteria](#how-this-matches-the-marking-criteria)

## Building and running

You need Linux on x86-64, because the assembly follows the System V AMD64 ABI, and Zig 0.15.2, the version used to build and test everything (`zig version` shows what is installed). The UWE CSCT cloud machine was used for the screenshots.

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

The first time through, `x` is 0, so it is incremented to 1 and `set_context` sends execution back to just after `get_context`. The message prints a second time, but now `x` is 1, so the `if` is skipped and the program ends.

`x` is read through a `*volatile` pointer, as the brief requires, and the reason matters. `get_context` saves the registers and `set_context` puts them back. If the compiler kept `x` in a register, the jump back would restore that register to its old value of 0, so `x` would never reach 1 and the program would loop forever. A volatile access forces every read and write of `x` to go to memory, which a register restore doesn't touch, so the increment survives the jump.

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

- The stack must be 16-byte aligned. Zig doesn't allow bitwise operations on pointers, so the pointer is converted to a `usize`, masked, and converted back.
- Leaf functions may use the 128 bytes below the stack pointer (the red zone) without moving it, so the starting pointer is lowered by 128 to keep that space free.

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

- The stack is an array inside the struct, so there are no separate `stack_bottom_` and `stack_top` pointers. It also means nothing is heap-allocated, so there is no destructor to write. The brief's UML shows a constructor that takes a function and a destructor; here the scheduler creates the fibers itself inside its pool, so user code never constructs or frees one.
- The fiber stores its `data` pointer, which is needed for `get_data` later.

The stack is 64 KiB, aligned to 16 bytes, instead of the 4096 bytes the brief suggests. 4096 is enough for the small Task 1 demos, which is why they still use it, but a fiber that calls deeper into library code such as `std.debug.print` gets much more margin with 64 KiB.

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

Task 1 has no unit tests. Its programs leave their normal control flow with `set_context`, which doesn't fit inside the test runner, so they are checked by running them and comparing the output with the expected text and screenshots in the Task 1 sections.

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
4096 bytes is enough for the small Task 1 demos, but it leaves little margin once a fiber calls into library code, so the reusable `Fiber` uses 64 KiB (see Task 2). The stacks live inside the `Fiber` structs, so 64 fibers at 64 KiB each is 4 MiB, held in the global scheduler.

## Pointers used in the fiber code

Pointers do most of the work in this project, because a context switch is really just moving addresses in and out of registers. A quick key to the Zig syntax first:

- `*T` is a pointer to a `T` that can't be null.
- `?*T` is an optional pointer: it is either a pointer or `null`.
- `*const T` is a pointer that can be read but not written through.
- `*anyopaque` is an untyped pointer, an address with no information about what is stored there (like `void *` in C).

| Pointer | Where | What it points at, and why it is a pointer |
|---------|-------|--------------------------------------------|
| `rip: ?*anyopaque` | `Context` | The next instruction to run. For a new fiber this is the start of its function. A register just holds an address, so an untyped pointer fits. |
| `rsp: ?*anyopaque` | `Context` | The top of the fiber's own stack. Loading a different `rsp` is what switches the stack. |
| `rbx`, `rbp`, `r12` to `r15`: `?*anyopaque` | `Context` | Saved callee-saved register values, kept as raw 8-byte values. They are `null` for a new fiber and filled in by `get_context` / `swap_context` later. |
| `function: *const fn () void` (`&foo` in Task 1) | `Fiber.init`, `spawn`, `task1_fibers.zig` | The machine code of the fiber's function. It is `const` because code is never modified. It is converted into `rip` with `@ptrCast`, and `@constCast` removes the `const` because the `rip` field is not declared `const`. |
| `self: *Fiber`, `self: *Scheduler` | all methods | The struct being worked on. It is passed by pointer so changes affect the real struct and not a copy. This matters for `Fiber`, because its saved `rsp` points into its own `stack` array. |
| `data: ?*anyopaque` | `Fiber`, `spawn`, `get_data` | Whatever the caller wants to share with the fiber, such as `shared_value` or the `Channel`. Untyped so any type works, and `null` when there is nothing to pass. The fiber does not own it. |
| `*Context` | `get_context()` return value, `swap_context` parameters | The context to save into or load from. The assembly reads and writes it in place, so a copy would not work. |
| `queue: [64]*Fiber` | `Scheduler` | Pointers to slots in the `fibers` array. The queue holds pointers rather than fibers, so each fiber's state (and 64 KiB stack) stays in one place and is never copied. |
| `current_fiber: ?*Fiber` | `Scheduler` | The fiber that is running now, or `null` when the scheduler itself is running. `yield` returns straight away when it is `null`, and `get_data` then returns `null` too. |
| `dequeue() ?*Fiber` | `Scheduler` | The next fiber, or `null` if the queue is empty. |
| `&self.fibers[self.fiber_count]` | `Scheduler.spawn` | The address of the next free slot in the pool. |
| `get_data_as(comptime T) ?*T` | `scheduler.zig` | The same address as `get_data()`, but typed. `@ptrCast` changes the type and `@alignCast` asserts the address is suitably aligned for `T`. |
| `stack: *[4096]u8` | `prepare_stack` (Task 1) | The stack array. `@intFromPtr` turns the address into a `usize` so the code can align it and subtract from it, and `@ptrFromInt` turns the result back into a pointer for `rsp`. |
| `*volatile i32` | Task 1a | `x`, read and written through a volatile pointer so it stays in memory and isn't rolled back when `set_context` restores the registers. |
| `*i32`, `*Channel` | demos | The shared variables. `&shared_value` converts to `?*anyopaque` when passed to `spawn`, and the fiber converts it back with `@ptrCast(@alignCast(data))`. |

Two conversions come up repeatedly. A pointer becomes an integer with `@intFromPtr` and back with `@ptrFromInt`, which is what the stack alignment needs. A typed pointer becomes an untyped one just by passing it where `?*anyopaque` is expected, but getting the type back needs an explicit `@ptrCast`.

## Design decisions and why

Most of these choices follow from one constraint: a fiber function is a plain `fn () void`. It takes no arguments, returns nothing, and has no caller to return to.

**Each fiber owns its stack, inside the `Fiber` struct.**
Keeping the stack as an array in the struct means the stack and the saved context always travel together. There is no allocator to manage and nothing to free. The cost is that a `Fiber` is 64 KiB and can never be moved or copied, because its saved `rsp` points into its own array. That is why every method takes `*Fiber` and the pool lives in the global scheduler.

**A fixed pool of 64 fibers and a ring buffer of pointers.**
The queue stores 8-byte pointers into the pool, not whole fibers, so enqueue and dequeue are constant-time and nothing is copied. A fixed capacity avoids heap allocation altogether. When the pool is full, `spawn` panics with a clear message instead of silently overwriting memory.

**`do_it` and `yield` use `swap_context`; `fiber_exit` uses `set_context`.**
With a `get_context` followed by a `set_context`, execution resumes just after `get_context` with no sign of whether it got there the first time or by a jump back. That is why the Task 1 demos need the `foo_finished` and `goo_finished` flags. `swap_context` saves the current state and switches in one step, so `do_it` can simply carry on with its loop and `yield` can carry on after its call. `fiber_exit` never needs to come back, so there is nothing worth saving and `set_context` is enough.

**`yield` puts the fiber in the queue before it switches away.**
Once `swap_context` runs, the fiber does not execute again until the scheduler picks it. If it were queued afterwards, that line would never run and the fiber would be lost.

**`current_fiber` is an optional pointer.**
It is `null` while the scheduler itself is running. That lets `yield()` do nothing and `get_data()` return `null` when they are called outside a fiber, instead of crashing. Test 3 checks the `yield` case.

**The pool slots are reused when `do_it` finishes.**
`do_it` only returns when the queue is empty. A fiber that has yielded is still in the queue, so an empty queue means every fiber has exited. Setting `fiber_count` back to 0 is therefore safe and removes the need for a free list. Test 6 runs 200 rounds to check it.

**Data goes in as `?*anyopaque`, with a typed helper on top.**
Fibers take no parameters, so `spawn` hands over a pointer that `get_data` returns later, the same idea as `void *` in C. The untyped pointer lets any type through, and `get_data_as(T)` keeps the casts in one place instead of repeating them in every fiber.

**The stack setup follows the ABI.**
The starting pointer is aligned to 16 bytes, lowered by 128 to keep the red zone free, and (in `Fiber.init`) lowered by another 8 so the alignment is right at the first instruction of the fiber's function.

**64 KiB stacks.**
The brief's 4096 bytes is enough for the small demos but leaves little margin for fibers that call deeper into library code. 64 KiB gives plenty of room. The trade-off is memory (64 fibers use 4 MiB) and the lack of a guard page.

**Task 1 stays as standalone programs.**
The Task 1 files define their own `Context` and don't use `fiber.zig` or the scheduler. This keeps the raw mechanism visible before the abstractions are added on top.

**The tests use a global log and generated fibers.**
Because fibers can't return values or take parameters, the tests record events in a global log. The `multi(comptime tag)` helper builds three fibers with different tags from a single definition.

## Zig features used

- **`comptime` generics.** `get_data_as(comptime T: type) ?*T` returns a correctly typed pointer to the shared data, so the fibers don't need to repeat the casts. This is Zig's counterpart to the template metaprogramming mentioned in the brief: one definition, specialised per type at compile time.
- **`comptime` function generation.** In the tests, `multi(comptime tag: u8) fn () void` builds a different fiber function for each tag at compile time. A fiber function can't take parameters, so this was the way to give each fiber its own identity.
- **ABI-accurate layout.** `Context` is an `extern struct` and the assembly functions use `callconv(.c)`.
- **`noreturn`** on `fiber_exit`, so the compiler knows nothing runs after it.
- **Explicit pointer and integer conversions** (`@intFromPtr`, `@ptrFromInt`, `@ptrCast`, `@alignCast`) for stack alignment and typed data access.
- **`volatile`** in the Task 1 demo, so `x` lives in memory and survives `set_context` restoring the registers.

## Limitations

Some of these come from the brief's API and some are deliberate simplifications:

- A fiber must end with `fiber_exit()`. If it just returns, behaviour is undefined, because there is no valid return address on its stack.
- Calling `do_it()` from inside a fiber is undefined.
- There can be at most 64 fibers per `do_it` round, and `spawn` panics beyond that. The slots are reused after `do_it` finishes, which test 6 checks.
- The `data` pointer has to stay valid for as long as the fiber runs. In the demos it points at a local in `main`, which lives until `do_it` returns.
- A `Fiber` must stay at the same address once it has been initialised, because its saved `rsp` points into its own `stack` array. The pool lives in the global scheduler and is never moved, so this holds.
- Stacks are a fixed 64 KiB with no guard page, so a stack overflow wouldn't be detected.
- Scheduling is cooperative only. A fiber that never yields or exits blocks all the others.
- It is single-threaded and only works on x86-64 Linux. Everything was built and tested in Debug mode, which is the default.

## How this matches the marking criteria

| Criterion | Where to look |
|-----------|---------------|
| Functionality | All three tasks run with the commands at the top of this README, and the screenshots show the output. |
| Code quality | One file per task, doc comments in the code, and the scheduler and fiber code separated from the demos. |
| Advanced techniques | `comptime` generics and `comptime` function generation, see [Zig features used](#zig-features-used). |
| Testing | Nine unit tests with `std.testing`, see [Testing](#testing). |
| Documentation | This README, with build instructions, code excerpts, screenshots and explanations. |

## AI Reference

AI assistance was used when preparing and editing this README.
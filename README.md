# Fiber Scheduler

## Overview

This project implements a small cooperative fiber system in Zig. The work builds up from basic execution-context switching, through individual fibers, to a scheduler that can manage multiple fibers and finally support yielding and communication between fibers.

The project was completed in three main stages:

- **Task 1:** Context switching and basic fibers
- **Task 2:** A fiber scheduler using a FIFO/round-robin queue
- **Task 3:** Cooperative `yield`, together with a producer/consumer example and tests

The project uses the supplied x86-64 context-switching assembly in `ct_lib/context.s`. This assembly provides the low-level operations needed to save and restore a fiber's execution context.

---

## Requirements

The project was developed and tested in the UWE CSCT environment using Zig.

The project uses:

- Zig
- x86-64 Linux
- The supplied context-switching assembly in `ct_lib/context.s`

The build system is managed through `build.zig`.

---

# Project Structure

The main files are organised as follows:

```text
fiber-scheduler/
├── ct_lib/
│   ├── context.h
│   ├── context.s
│   └── CMakeLists.txt
│
├── src/
│   ├── main.zig
│   ├── task1_context.zig
│   ├── task1_fibers.zig
│   ├── fiber.zig
│   ├── scheduler.zig
│   ├── task2_fiber.zig
│   ├── task2_scheduler.zig
│   ├── task3_yield.zig
│   └── yield_test.zig
│
├── build.zig
├── README.md
└── .gitignore
```

### Important components

**`ct_lib/context.s`**

Contains the low-level x86-64 context switching functions:

- `get_context`
- `set_context`
- `swap_context`

These functions save and restore the instruction pointer, stack pointer and preserved registers.

**`src/fiber.zig`**

Defines the reusable `Fiber` abstraction. A fiber stores its execution context, stack, associated data and the function that it should execute.

**`src/scheduler.zig`**

Implements the scheduler. It maintains a queue of fibers and controls which fiber should run next.

**`src/task2_fiber.zig` and `src/task2_scheduler.zig`**

Demonstrate the Task 2 scheduler using multiple fibers and shared data.

**`src/task3_yield.zig`**

Extends the scheduler with cooperative `yield` functionality and demonstrates communication between fibers using a producer/consumer example.

**`src/yield_test.zig`**

Contains the unit tests for the scheduler and yielding functionality.

---

# Task 1 — Context Switching

## Context switching

The first part of the project establishes the basic mechanism for switching between different execution contexts.

A `Context` contains the state required to resume execution, including:

- `rip` — the instruction pointer
- `rsp` — the stack pointer
- `rbx`
- `rbp`
- `r12`
- `r13`
- `r14`
- `r15`

The supplied assembly code saves these values when a context is captured and restores them when another context is activated.

The basic demonstration in `task1_context.zig` calls `get_context()` and then uses `set_context()` to restore the saved context.

### Running Task 1 context switching

From the project directory:

```bash
zig build context
```

The program produces:

```text
a message
a message
```

The second message demonstrates that execution has returned to the saved context and continued through the context-switching logic.

![Task 1 context switching output](src/screenshots/task1_context.png)
---

# Task 1 — Fibers

The next stage builds on the context-switching mechanism by introducing fibers.

A fiber can be thought of as an independent path of execution with its own stack and saved CPU context. Instead of relying on the operating system to switch between threads, the program explicitly controls which fiber is executed.

The `task1_fibers.zig` example creates separate stacks and contexts for two functions:

- `foo`
- `goo`

Each function is placed into its own fiber context. The scheduler context is saved so that execution can return to the main program after the fibers have completed.

### Running the fiber demonstration

```bash
zig build fibers
```

Expected output from the implemented demonstration:

```text
you called foo
you called goo
Both fibers have finished.
```

This confirms that both fibers can be started and that execution can return to the main program once they have finished.

![Task 1 fibers output](src/screenshots/task1_fibers.png)
---

# Task 2 — Fiber Scheduler

Task 2 extends the individual fiber implementation into a scheduler.

The purpose of the scheduler is to allow multiple fibers to be created with `spawn()` and then executed through `do_it()`.

The scheduler maintains a queue of fibers waiting to execute. Fibers are removed from the queue in FIFO order, meaning the first fiber added to the queue is the first one selected to run.

The scheduler keeps track of:

- the fibers that have been created
- the queue of fibers waiting to run
- the current fiber
- the scheduler's own execution context

## `spawn()`

`spawn()` creates a new fiber and adds it to the scheduler's queue.

The function receives:

```text
function
data
```

The function is the code that the fiber will execute, while `data` allows information to be associated with the fiber.

## `do_it()`

`do_it()` starts the scheduler.

It saves the scheduler's current context and selects a fiber from the queue. Control is then transferred to that fiber using `swap_context()`.

## `fiber_exit()`

When a fiber has finished executing, it cannot simply return normally because its stack is owned by the fiber.

Instead, `fiber_exit()` returns control to the scheduler. If another fiber is waiting in the queue, the scheduler selects the next fiber.

This allows the scheduler to run multiple fibers one after another.

---

## Fiber stacks

One issue encountered during development was the size of the fiber stack.

The initial implementation used:

```zig
stack: [4096]u8
```

This was too small for the execution performed by the fiber, particularly when library/debug functionality used additional stack space.

The stack was therefore increased to:

```zig
stack: [64 * 1024]u8 align(16)
```

The 64 KiB stack provides considerably more space for each fiber while the 16-byte alignment maintains the required stack alignment for the x86-64 System V ABI.

This change resolved the segmentation fault that occurred after the first fiber completed.

---

## Task 2 demonstration

The Task 2 example uses two fibers which operate on shared data.

Run it with:

```bash
zig build task2
```

The implemented program produces output of the following form:

```text
Before scheduler: shared_value address=...
fiber 1: 10
fiber 2: 11
Scheduler finished.
```

The hexadecimal address changes between executions, so the exact address is not significant.

The important part is that the shared value changes from `10` to `11`, demonstrating that both fibers are executing and accessing the same piece of data.

The final message confirms that the scheduler has returned control to the main program after both fibers have completed.

![Task 2 scheduler output](src/screenshots/task2.png)
---

# Task 3 — Yielding

Task 3 extends the scheduler so that a running fiber can voluntarily give up control.

This is implemented using:

```zig
yield()
```

Unlike a pre-emptive operating system scheduler, the fibers in this project do not get interrupted automatically. A fiber has to explicitly call `yield()` when it wants another fiber to run.

The scheduler saves the current fiber's context and places the fiber back into the queue. Another waiting fiber can then be selected.

This provides cooperative scheduling.

---

## Basic yield demonstration

The first Task 3 example demonstrates two fibers taking turns.

Run:

```bash
zig build task3
```

The basic yield section produces:

```text
--- basic yield ---
fiber 1 before
fiber 2
fiber 1 after
```

The important part of this output is the order.

`fiber 1` starts first and prints:

```text
fiber 1 before
```

It then yields.

The scheduler switches to `fiber 2`, which prints:

```text
fiber 2
```

Control then returns to `fiber 1`, which continues after its call to `yield()` and prints:

```text
fiber 1 after
```

This demonstrates that a fiber can suspend its execution and later continue from the same point.

![Task 3 yield output - part 1](src/screenshots/task3_yield1.png)
---

# Producer / Consumer

The second part of Task 3 demonstrates sharing data between fibers.

A producer generates values and places them into a channel. A consumer waits for values and removes them from the channel.

The producer and consumer cooperate using the scheduler's `yield()` mechanism.

The producer generates the following values:

```text
1
4
9
16
25
```

These are the squares of the numbers 1 through 5.

The consumer receives each value and prints it.

The resulting output is:

```text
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

The consumer yields when there is currently nothing available to consume. This prevents it from continuously running while the producer is unable to make progress.

The example therefore demonstrates both cooperative scheduling and communication between fibers.

![Task 3 yield output - part 2](src/screenshots/task3_yield2.png)
---

# Testing

Unit tests are included in:

```text
src/yield_test.zig
```

The tests cover the scheduler and yielding functionality.

The complete test suite can be run with:

```bash
zig build test --summary all
```

The final test run produced:

```text
Build Summary: 3/3 steps succeeded; 7/7 tests passed
```

Therefore all seven implemented tests passed successfully.

---

# Running the Complete Project

The individual tasks can be run from the project directory using:

### Task 1 — Context switching

```bash
zig build context
```

### Task 1 — Fibers

```bash
zig build fibers
```

### Task 2 — Scheduler

```bash
zig build task2
```

### Task 3 — Yield and producer/consumer

```bash
zig build task3
```

### Unit tests

```bash
zig build test --summary all
```

A convenient way to run the demonstrations together is:

```bash
zig build context
zig build fibers
zig build task2
zig build task3
zig build test --summary all
```

---

# Verification Results

The final implementation was tested in the UWE CSCT environment.

The demonstrations successfully produced:

### Task 1 — Context

```text
a message
a message
```

### Task 1 — Fibers

```text
you called foo
you called goo
Both fibers have finished.
```

### Task 2

```text
Before scheduler: shared_value address=...
fiber 1: 10
fiber 2: 11
Scheduler finished.
```

### Task 3

```text
--- basic yield ---
fiber 1 before
fiber 2
fiber 1 after
```

followed by the producer/consumer demonstration:

```text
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

The unit-test suite also completed successfully with:

```text
7/7 tests passed
```

---

# Evidence

Screenshots have been captured from the UWE development environment to show both the implementation and its execution.

The evidence covers:

1. Task 1 context switching implementation and output.
2. Task 1 fiber implementation and output.
3. Task 2 fiber implementation and scheduler output.
4. Task 2 scheduler implementation.
5. Task 3 yield and producer/consumer implementation and output.
6. The reusable `Fiber` implementation.
7. Successful execution of the unit-test suite.

These screenshots are intended to show the relationship between the source code and the resulting program behaviour rather than simply showing the final output.

---

# Summary

The project develops a cooperative fiber system in stages.

Task 1 establishes the underlying context-switching mechanism and demonstrates that independent fibers can execute using their own stacks.

Task 2 introduces a scheduler that manages multiple fibers through a queue. Fibers can be spawned, executed and returned to the scheduler when they finish.

Task 3 extends this scheduler with cooperative `yield`, allowing a running fiber to voluntarily give control to another fiber. The producer/consumer example then demonstrates how fibers can cooperate while sharing data.

The final implementation has been tested in the UWE environment, with all seven unit tests passing and all three task demonstrations completing successfully.
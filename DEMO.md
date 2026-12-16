# Demo

This demo shows the main features of the system on small but realistic programs:

* programs that the **type checker accepts**, and that indeed never deadlock in any schedule;
* programs that the type checker **rejects**, together with the cycle it reports and a
  schedule that really deadlocks;
* two programs that show the **limits** of the type system.

The programs are Fibonacci computations (parallel, with a shared accumulator, and as a
producer/consumer pipeline), bank transfers, and dining philosophers. All of them are in
[`demo/`](demo/), so no other input is needed. The outputs shown below were produced by
the current version of the tool.

---

## 0. Build

You need OCaml ≥ 4.14, dune ≥ 3.0 and make (see the README for installing them with opam).

```bash
git clone https://github.com/AndreaQuirozO/ConcurrentDSL.git
cd ConcurrentDSL
make
```

This produces the executable `./dsl`. Its modes:

| Command | What it does |
|---|---|
| `./dsl file.dsl` | type check, then run **one** random schedule and print main's variables |
| `./dsl --check file.dsl` | type check only; prints the inferred levels or the conflicting cycle |
| `./dsl --explore file.dsl` | type check, then explore **every** schedule |
| `./dsl --deadlocks file.dsl` | explore every schedule **without** type checking (to show a rejected program really deadlocks) |

Exit codes: `0` ok, `1` type/runtime error, `2` usage/syntax error, `3` deadlock possible, `4` exploration incomplete.

---

## 1. Running the examples

In each example below, the **Input** block is the command to type in the terminal (from
the `ConcurrentDSL` folder, after running `make`), and the **Output** block is exactly
what the tool prints in response.

To print the output of every example in one go:

**Input:**

```bash
make demo
```

**Output:** the outputs of all the examples below, one after the other.

Or run them one by one, as below.

### 1.1 Positive programs: accepted, and really deadlock free

**Parallel Fibonacci** (`demo/positive/1_fib_parallel.dsl`): two workers compute
fib(n−1) and fib(n−2) at the same time, and main joins both and adds the results.

**Input:**

```bash
./dsl demo/positive/1_fib_parallel.dsl
```

**Output:**

```text
fib = 610
n = 15
r1 = 377
r2 = 233
terminated
```

**Input:**

```bash
./dsl --explore demo/positive/1_fib_parallel.dsl
```

**Output:**

```text
well typed
explored 43176 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: fib = 610, n = 15, r1 = 377, r2 = 233
```

**Sum of Fibonacci numbers with a shared accumulator** (`demo/positive/2_fib_sum_locked.dsl`):
one worker adds the even-indexed terms and the other the odd-indexed terms to `total`, under the lock `m`.

**Input:**

```bash
./dsl --explore demo/positive/2_fib_sum_locked.dsl
```

**Output:**

```text
well typed
explored 130662 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: n = 8, total = 33
```

**Fibonacci producer/consumer pipeline** (`demo/positive/3_fib_pipeline.dsl`): the
producer puts F(0), F(1), … into a one-slot buffer guarded by a lock; the consumer adds
them up.

**Input:**

```bash
./dsl --explore demo/positive/3_fib_pipeline.dsl
```

**Output:**

```text
well typed
explored 3158 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: full = 0, n = 10, slot = 34, sum = 88
note: some schedules never terminate (a loop can run forever, e.g. a busy-wait under an unfair scheduler)
```

> Note: deadlock freedom is not termination. The busy-wait can spin forever if
> the scheduler never runs the other thread. That is a liveness/fairness property, which
> our type system does not claim to guarantee.

**Bank transfers with a global lock order** (`demo/positive/4_bank_ordered.dsl`):

**Input:**

```bash
./dsl --check demo/positive/4_bank_ordered.dsl
```

**Output:**

```text
well typed
inferred levels: lock lock_a = 1, lock lock_b = 2, thread teller = 0
```

**Input:**

```bash
./dsl --explore demo/positive/4_bank_ordered.dsl
```

**Output:**

```text
well typed
explored 80 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: acc_a = 90, acc_b = 60, total = 150
```

**Dining philosophers with ordered forks** (`demo/positive/5_philosophers_ordered.dsl`):

**Input:**

```bash
./dsl --check demo/positive/5_philosophers_ordered.dsl
```

**Output:**

```text
well typed
inferred levels: lock f0 = 1, lock f1 = 2, lock f2 = 3, thread p1 = 0, thread p2 = 0
```

### 1.2 Negative programs: rejected, and they really deadlock

Each of these programs is rejected by the type checker, which reports the cycle in the
required lock order that makes the program unsafe. The rejection is not a false alarm:
`--deadlocks` skips the type check and searches every schedule, and for each program it
finds one that really deadlocks. It prints that schedule, what each stuck thread is
waiting on, and which locks it holds.

**Bank transfer deadlock** (`demo/negative/1_bank_deadlock.dsl`): each transfer locks the source account first.

**Input:**

```bash
./dsl --check demo/negative/1_bank_deadlock.dsl
```

**Output:**

```text
type error: no consistent lock order: level(lock lock_a) < level(lock lock_b) because lock lock_a is held while acquiring lock lock_b; level(lock lock_b) < level(lock lock_a) because lock lock_b is held while acquiring lock lock_a
```

**Input:**

```bash
./dsl --deadlocks demo/negative/1_bank_deadlock.dsl
```

**Output:**

```text
explored 92 distinct configurations
DEADLOCK possible
synchronisation steps of a schedule that deadlocks (14 steps in total):
  thread 0: lock_a := create_lock()
  thread 0: lock_b := create_lock()
  thread 0: teller := spawn { ... }
  thread 0: lock lock_b
  thread 1: lock lock_a
stuck threads:
  thread 0 waits on `lock lock_a`, holding lock_b
  thread 1 waits on `lock lock_b`, holding lock_a
```

**Fibonacci worker joined while holding its lock** (`demo/negative/2_fib_join_holding_lock.dsl`):
main takes the result lock, then waits for the worker, which needs that lock to publish fib(n).
Here the cycle goes through a lock **and** a join.

**Input:**

```bash
./dsl --check demo/negative/2_fib_join_holding_lock.dsl
```

**Output:**

```text
type error: no consistent lock order: level(lock m) < level(thread worker) because lock m is held while joining thread worker; level(thread worker) < level(lock m) because acquiring lock m happens inside the body of thread worker
```

**Input:**

```bash
./dsl --deadlocks demo/negative/2_fib_join_holding_lock.dsl
```

**Output:**

```text
explored 464 distinct configurations
DEADLOCK possible
synchronisation steps of a schedule that deadlocks (119 steps in total):
  thread 0: m := create_lock()
  thread 0: worker := spawn { ... }
  thread 0: lock m
stuck threads:
  thread 0 waits on `join worker`, holding m
  thread 1 waits on `lock m`
```

**Dining philosophers** (`demo/negative/3_philosophers.dsl`): a cycle of length 3.

**Input:**

```bash
./dsl --check demo/negative/3_philosophers.dsl
```

**Output:**

```text
type error: no consistent lock order: level(lock f0) < level(lock f1) because lock f0 is held while acquiring lock f1; level(lock f1) < level(lock f2) because lock f1 is held while acquiring lock f2; level(lock f2) < level(lock f0) because lock f2 is held while acquiring lock f0
```

**Input:**

```bash
./dsl --deadlocks demo/negative/3_philosophers.dsl
```

**Output:**

```text
explored 538 distinct configurations
DEADLOCK possible
synchronisation steps of a schedule that deadlocks (18 steps in total):
  thread 0: f0 := create_lock()
  thread 0: f1 := create_lock()
  thread 0: f2 := create_lock()
  thread 0: p1 := spawn { ... }
  thread 0: p2 := spawn { ... }
  thread 0: lock f0
  thread 1: lock f1
  thread 2: lock f2
stuck threads:
  thread 0 waits on `lock f1`, holding f0
  thread 1 waits on `lock f2`, holding f1
  thread 2 waits on `lock f0`, holding f2
```

Note that most schedules of these programs do **not** deadlock. Of the 538 configurations
of the philosophers program, only those where all three take their first fork before anyone
takes a second one get stuck. Testing by running the program would rarely find the bug. The
type checker rules it out without running anything, and `--deadlocks` confirms it by
exhaustive search.

### 1.3 Limits of the type system

**Sound but not complete** (`demo/conservative/gate_lock.dsl`): opposite lock orders,
but always inside a common gate lock, so the program never deadlocks. It is still rejected.

**Input:**

```bash
./dsl --check demo/conservative/gate_lock.dsl
```

**Output:**

```text
type error: no consistent lock order: level(lock a) < level(lock b) because lock a is held while acquiring lock b; level(lock b) < level(lock a) because lock b is held while acquiring lock a
```

**Input:**

```bash
./dsl --deadlocks demo/conservative/gate_lock.dsl
```

**Output:**

```text
explored 90 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: x = 11
```

**Deadlock free ≠ race free** (`demo/race/fib_sum_racy.dsl`): the Fibonacci sum without
the lock is well typed and never deadlocks, but updates get lost.

**Input:**

```bash
./dsl --explore demo/race/fib_sum_racy.dsl
```

**Output** (abridged: the lines for total = 6 … 11 are left out here):

```text
well typed
explored 160360 distinct configurations
no deadlock in any schedule
9 different final results (the program is not deterministic):
  n = 6, total = 4
  n = 6, total = 5
  ...
  n = 6, total = 12
```

(The correct value is F(0)+…+F(5) = 12.)

**Deadlock free ≠ terminating** (`demo/termination/busy_wait.dsl`): main busy-waits
until a worker sets `flag`. The program is well typed and never deadlocks, but under an
unfair scheduler that never runs the worker, main spins forever.

**Input:**

```bash
./dsl --explore demo/termination/busy_wait.dsl
```

**Output:**

```text
well typed
explored 14 distinct configurations
no deadlock in any schedule
every terminating schedule ends with: flag = 1
note: some schedules never terminate (a loop can run forever, e.g. a busy-wait under an unfair scheduler)
```

---

## 2. Writing your own program

```text
/* comments like this */
x := 0;
m := create_lock();
t := spawn { lock m; x := x + 1; unlock m };   /* bodies always in braces */
lock m; x := x + 10; unlock m;
join t
```

Save it as `my.dsl` and run `./dsl --explore my.dsl`. Remember:

* `if` needs an `else`, and bodies of `if`/`while`/`spawn` are in braces;
* a child shares exactly the variables that already existed when it was spawned, so
  give a worker's private variables names that the parent has not used before the spawn.

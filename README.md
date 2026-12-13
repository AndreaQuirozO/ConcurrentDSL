# Concurrent DSL with Static Deadlock Freedom

A Domain-Specific Language (DSL) in OCaml for shared-memory concurrency with explicit locks. A type system, inspired by Kobayashi's work on deadlock-free process calculi [1, 2, 3, 4] and related extensions and specializations for lock-based languages [5], rejects programs that can deadlock before they run.

Developed as the course project for CS-462: Programming Language Foundations at EPFL.

---

## Authors

* **Tommaso Capone**
* **Laura Andrea Quiroz Ortega**

---

## Overview

Concurrent programming with shared memory and explicit locks is prone to deadlocks (circular waits, locks held across a `join`, and so on). This project implements:

* **Concurrency primitives**: thread creation (`spawn`), synchronization (`join`), and non-block-structured locks (`create_lock`, `lock`, `unlock`).
* **Formal small-step semantics**: a local step relation (→) for one thread and a non-deterministic global step relation (⇒) for the whole program, over a shared heap.
* **Static deadlock elimination**: a type system with lock/thread levels and lock obligations. Levels are **inferred**: the checker generates constraints `level(a) < level(b)` and rejects a program if they contain a cycle.
* **An interpreter that can explore every schedule** (a memoised search over all reachable configurations). It is used to check the type system against real behaviour, and it prints a deadlocking schedule when there is one.

The type system guarantees **deadlock freedom**. It does not guarantee data-race freedom: locks are plain mutexes and are not tied to specific variables.

---

## Language Syntax

Abstract syntax:

```text
a ::= x | n | a1 + a2 | a1 - a2 | a1 * a2

b ::= true | false
    | a1 = a2 | a1 != a2
    | a1 < a2 | a1 <= a2 | a1 > a2 | a1 >= a2
    | not b | b1 and b2 | b1 or b2

c ::= skip
    | x := a
    | c1; c2
    | if b then c1 else c2
    | while b do c
    | x := spawn c
    | join x
    | x := create_lock()
    | lock x
    | unlock x
```

Concrete syntax (what the parser accepts):

* The bodies of `if`, `while` and `spawn` must be written in braces, e.g. `while i < n do { i := i + 1 }`. An empty body `{ }` means `skip`.
* `if` always needs an `else`.
* Statements are separated by `;` (also after a closing `}`). A trailing `;` is allowed.
* Variables start with a lowercase letter, followed by lowercase letters, digits or `_`. Negative literals are written `-5`.
* Comments are `/* ... */` and do not nest.
* Reserved words: `skip if then else while do spawn join lock unlock create_lock true false not and or`.

Example:

```text
a := create_lock();
b := create_lock();
x := 0;
t := spawn {
  lock a; lock b;
  x := x + 1;
  unlock b; unlock a
};
lock a; lock b;
x := x + 10;
unlock b; unlock a;
join t
```

---

## Semantics

* A thread configuration is `γ = ⟨σI, σL, σT, λ, c⟩`: stores for integers (variable → heap address), locks (variable → lock id) and threads (variable → thread id), the set `λ` of locks the thread holds, and the command `c`.
* A global configuration is `⟨Π, h⟩`: the thread map `Π` and the shared heap `h`. Thread `0` is the main thread.
* `spawn` copies the parent's `σI` and `σL` into the child, so parent and child share the heap cells that existed at the spawn point. Variables allocated later stay private by name.
* Assignment is the only operation that writes to the heap (`AssignOld` updates a cell, `AssignNew` allocates one).
* `lock` blocks while any thread holds the lock (locks are non-reentrant). `join` blocks until the child has terminated.
* A configuration is a **deadlock** when some thread is blocked and no thread can move.

The rules are written out in the report (`doc/documentation.pdf`).

---

## Type System

The judgment is `Γ, H, base ⊢ c ⇒ Γ', H'`, where `Γ` maps variables to `int`, `lock(lev)` or `th(lev)`, `H` is the set of locks currently held, and `base` is the minimum level the current thread may acquire.

* `lock x` and `join t` require that every held lock has a strictly lower level, and that the level is at least `base`.
* A spawned thread is checked with no held locks and `base = lev + 1`, so it can only take locks consistent with a later `join`. It must release every lock it takes.
* `if` branches must end with the same set of held locks. A `while` body must leave `H` unchanged and must not join threads.
* A program is well typed if `∅, ∅, 0 ⊢ c ⇒ Γ, ∅`.

**Limitations:** the system is conservative (some deadlock-free programs are rejected, for example a lock that is never released). It tracks lock obligations, not thread obligations, so an unjoined thread is allowed. It does not prevent data races.

The type system is written out in the report (`doc/documentation.pdf`).

---

## Project Structure

```text
.
├── bin/
│   └── main.ml              # CLI: run, type check, explore schedules
├── src/
│   ├── ast.ml               # Abstract syntax tree
│   ├── lexer.mll            # ocamllex tokenizer
│   ├── parser.mly           # ocamlyacc grammar
│   ├── pprint.ml            # Pretty printer (parsable output)
│   ├── interpreter.ml       # Small-step semantics: step (→), successors (⇒), run, explore
│   ├── typechecker.ml       # Type rules + level inference (cycle detection)
│   └── dune
├── tests/
│   ├── deadlock/
│   │   ├── positive/        # programs that must be accepted and never deadlock
│   │   ├── negative/        # programs that must be rejected and really can deadlock
│   │   └── conservative/    # programs that are rejected although they never deadlock
│   ├── functional/          # programs (*.dsl) with expected output (*.expected), run by `make functional`
│   └── validation/          # OCaml unit tests, one file per module
│       ├── helpers.ml       # shared test harness
│       ├── test_lexer.ml
│       ├── test_parser.ml
│       ├── test_pprint.ml
│       ├── test_interpreter.ml
│       ├── test_smallstep.ml    # one test per semantic rule
│       ├── test_typechecker.ml
│       ├── test_soundness.ml    # randomised: well typed => no deadlock/fault
│       └── dune
├── demo/                    # application programs (Fibonacci, bank, philosophers)
│   ├── positive/            # accepted, deadlock free (+ .expected outputs)
│   ├── negative/            # rejected, really deadlock
│   ├── conservative/        # rejected, but safe
│   └── race/                # well typed and deadlock free, but racy
├── doc/
│   ├── documentation.pdf    # report: syntax, semantics, type system, soundness proof
│   └── implementation.md    # implementation decisions, validation, limitations
├── DEMO.md                  # step-by-step guide to run the tests and the demo
├── dune-project
├── Makefile
└── README.md
```

### Core Components

1. **AST**: algebraic data types for expressions, commands, threads and locks.
2. **Lexer & Parser**: `ocamllex` and `ocamlyacc` turn source text into an AST.
3. **Interpreter**: `step` implements the local rules, `successors` the global rule, `run` follows one schedule (random or first), and `explore_report` / `explore` follow **every** schedule. They search the reachable configurations depth-first, visit each one once (up to renaming of addresses, lock ids and thread ids), and return each reachable `(status, final heap)` together with a deadlocking schedule if there is one. Status is `Terminated`, `Deadlock` or `OutOfFuel` (a schedule that runs forever, or the state limit was reached). Faults (unbound variable, `unlock` of a lock not held, `join` of a missing thread) raise `Runtime_error`. See [`doc/implementation.md`](doc/implementation.md) for how this relates to the formal rules.
4. **Type checker**: runs the typing rules, collects level constraints, and rejects programs whose constraints contain a cycle. The error message names the conflicting locks. On success it can report one valid level assignment (`check_levels`).

---

## Getting Started

### Prerequisites

* [OCaml](https://ocaml.org/) 4.14 or later (tested with OCaml 5.4.1)
* `dune` 3.0 or later (tested with dune 3.24)
* `make`

`ocamllex` and `ocamlyacc` come with the standard OCaml distribution. No other library is needed.

### Build

```bash
git clone https://github.com/AndreaQuirozO/ConcurrentDSL.git
cd ConcurrentDSL
make                     
```

---

## Running the Language

```bash
./dsl program.dsl                 # type check, then run ONE random schedule; print main's variables and the status
./dsl --check program.dsl         # type check only; print the inferred lock/thread levels
./dsl --explore program.dsl       # type check, then explore EVERY schedule
./dsl --deadlocks program.dsl     # explore every schedule WITHOUT type checking
./dsl --max-states N --explore program.dsl   # change the exploration bound (default 1000000)
```

`--explore` and `--deadlocks` print how many distinct configurations were explored and then one of:

* `no deadlock in any schedule`, followed by the final result (or all possible final results, if the program is not deterministic), and a note if some schedule can run forever;
* `DEADLOCK possible`, followed by the synchronisation steps of a schedule that deadlocks, and, for each stuck thread, what it waits on and which locks it holds;
* `exploration INCOMPLETE`, when the state limit was reached before every schedule was explored.

Exit codes:

| Code | Meaning |
|---|---|
| 0 | success |
| 1 | type error or runtime error |
| 2 | usage, lexical or syntax error |
| 3 | a deadlock is possible in some schedule |
| 4 | exploration incomplete (state limit reached, no deadlock found so far) |

The cost of `--explore` and `--deadlocks` grows with the number of reachable configurations, which is exponential in the number of threads. Use them on small programs. `./dsl program.dsl` runs a single random interleaving and can miss a deadlock that only some schedules reach.

A demo with accepted, rejected and racy example programs, and instructions to run them, is in [`DEMO.md`](DEMO.md).

---

## Running Tests

```bash
make check          # everything below
make unit           # OCaml unit tests (dune test --force)
make test           # file-based deadlock tests (positive / negative / conservative)
make functional     # file-based functional tests (expected output)
```

**Unit tests (`tests/validation/`)**

| File | What it checks |
|---|---|
| `test_lexer.ml` | tokens, keywords vs. identifiers, longest match, comments, error positions |
| `test_parser.ml` | exact AST shapes, precedence, associativity, rejection of malformed programs |
| `test_pprint.ml` | printer output and `parse (print ast) = ast` |
| `test_smallstep.ml` | each semantic rule on a hand-built configuration: resulting state, blocked cases, faults |
| `test_interpreter.ml` | whole programs under every schedule: final heaps, deadlocks, faults |
| `test_typechecker.ml` | accepted/rejected programs, and soundness against `explore` |
| `test_soundness.ml` | 600 random programs (fixed seed): every accepted one is explored and must never deadlock or fault |

The type checker tests check each program twice: the checker's verdict, and the interpreter's `explore` result, so a label never depends on the checker alone:

* **positive**: accepted, and no schedule deadlocks.
* **negative**: rejected, and some schedule really deadlocks.
* **conservative**: rejected, although no schedule deadlocks (shows the system is not complete).

**File-based tests (`make test`)**

* `tests/deadlock/positive/*.dsl` and `demo/positive/*.dsl` must be accepted and have no deadlock in any schedule.
* `tests/deadlock/negative/*.dsl` and `demo/negative/*.dsl` must be rejected by the type checker **and** deadlock in some schedule.
* `tests/deadlock/conservative/*.dsl` and `demo/conservative/*.dsl` must be rejected although no schedule deadlocks.

To add a case, drop a `.dsl` file in the right folder. A syntax error in a test file is reported as `FAILED`, not as a rejection.

**Functional tests (`make functional`)**

* Each `name.dsl` in `tests/functional/` or `demo/positive/` that has a `name.expected` next to it is run with `./dsl`, and its output must match `name.expected` exactly (final variables sorted by name, then the status, e.g. `x = 6` / `terminated`).
* Programs must be well typed and give the same result in every schedule, since `./dsl` runs a single random one.

To add a case, write `name.dsl`, work out its expected output by hand, and save it as `name.expected`.

---

## Roadmap & Milestones

* [x] **Proposal**: initial proposal and design sketch.
* [x] **Check-In #1 (Design)**: syntax, operational semantics (→, ⇒), type system draft, repo set-up.
* [x] **Check-In #2 (Prototype)**: AST, `ocamllex`/`ocamlyacc` parser, small-step interpreter, type system formalization and implementation, deadlock test suite.
* [x] **Check-In #3 (Release Candidate)**: soundness proof.
* [ ] **Final Submission**: final test suit, demo, presentation and final report.

---

## References

[1] Naoki Kobayashi. “A new type system for deadlock-free processes”. In: International Conference on Concurrency Theory. Springer. 2006, pp. 233–247.

[2] Naoki Kobayashi. “Type-based information flow analysis for the π-calculus”. In: Acta Informatica 42.4 (2005), pp. 291–347.

[3] Naoki Kobayashi, Shin Saito, and Eijiro Sumii. “An implicitly-typed deadlock-free process calculus”. In: International Conference on Concurrency Theory. Springer. 2000, pp. 489–504.

[4] Eijiro Sumii and Naoki Kobayashi. “A generalized deadlock-free process calculus”. In: Electronic Notes in Theoretical Computer Science 16.3 (1998), pp. 225–247.

[5] Suenaga, K. (2008). Type-Based Deadlock-Freedom Verification for Non-Block-Structured Lock Primitives and Mutable References. In: Ramalingam, G. (eds) Programming Languages and Systems. APLAS 2008. Lecture Notes in Computer Science, vol 5356. Springer, Berlin, Heidelberg. https://doi.org/10.1007/978-3-540-89330-1_12
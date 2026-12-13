# Implementation Notes: Validation, Design Decisions and Limitations

This document complements the report (`doc/documentation.pdf`). It records how the
OCaml implementation relates to the formal semantics (Section 2), the type system
(Section 3) and the soundness theorem (Section 4), where and why the implementation
departs from them, and what the current implementation cannot do.

---

## 1. Rule-by-rule correspondence

### 1.1 Local and global step (`src/interpreter.ml`)

| Formal rule / notion | Implementation | Matches the semantics? |
|---|---|---|
| `γ = (σI, σL, σT, λ, c)` | record `loc = { si; sl; st; locked; c }` | yes |
| `⟨Π, h⟩` | record `global = { pi; heap }` | yes |
| `⟦a⟧h,σI`, `⟦b⟧h,σI` | `evala`, `evalb` | yes; both operands of `and`/`or` are always evaluated (§2.1) |
| AssignOld / AssignNew | `step`, case `Assign` (`Some addr` / `None`) | yes |
| SeqSkip / SeqStep | `step`, cases `Seq (Skip, c2)` / `Seq (c1, c2)` | yes |
| IfTrue / IfFalse | `step`, case `If` | yes |
| While | `step`, case `While` (unfolds to `if b then (c; while b do c) else skip`) | yes |
| Spawn | `step`, case `Spawn`: child = parent with `st = ∅`, `locked = ∅` | yes |
| Join | `step`, case `Join`: requires `terminated (Π(n))`, removes `n` from Π and `x` from σT | yes |
| CreateLock, `fresh_lock(n)` | `step`, case `CreateLock`; `fresh_lock` = 1 + the largest id in any σL | yes; the rule allows any fresh id, the implementation always picks this one (§2.3) |
| Lock, `available_lock(n)` | `step`, case `Lock`; `available_lock` checks every λ in Π, including the thread's own | yes |
| Unlock | `step`, case `Unlock` | yes |
| `n ∉ dom(Π)` | `fresh_thread` = smallest unused id | yes; the rule allows any fresh id, the implementation always picks this one (§2.3) |
| `ℓ ∉ dom(h)` | `fresh_addr` = the number of cells in the heap (the heap never shrinks and its addresses are 0, 1, 2, …, so this address is unused) | yes |
| GlobalStep | `successors g` = every `(m, ⟨Π′, h′⟩)` obtainable by stepping one thread `m` | yes |
| terminated / deadlock | `all_done`; `Deadlock` = not all terminated and `successors = []` | yes, see §2.2 for faults |

### 1.2 Type system (`src/typechecker.ml`)

The checker implements the **constraint-collection** judgment `Γ, H, base ⊢cc c ⇒ Γ′, H′ | C`
of Section 3.2, not the declarative one (which needs level annotations).

| Formal rule / notion | Implementation |
|---|---|
| `wfa`, `wfb` | `wfa`, `wfb` |
| `base ::= 0 \| ↑α` | `type base = Zero \| Above of int` |
| `above(base, α)` | `require_above` |
| `below(Γ, H, α)` | `held_below` |
| TSkip … TUnlock | `com`, one case per command |
| TIf: `validH(Γ, H′)`, output `Γ ∩ Γ1 ∩ Γ2` | `com`, case `If`: the branches must end with equal `H`; every held lock must be a lock of `Γ`; the output keeps only the entries both branches share with `Γ` |
| TWhile: `Γ ⊆ Γ′`, H unchanged, output `Γ` | `com`, case `While` |
| TSpawn: `remove_ths(Γ), ∅, ↑α ⊢cc c ⇒ Γ′, ∅` | `com`, case `Spawn` |
| fresh level variable `α` | `fresh` (a counter); `decls` remembers which declaration it belongs to |
| constraint `α < β` | an edge `(α, β, reason)` in `edges` |
| solvability lemma (acyclic ⇔ satisfiable) | `find_cycle` (DFS, self-loops count) |
| longest-path solution `ρ` | `assign_levels` |
| well typed: `∅, ∅, 0 ⊢cc c ⇒ Γ, ∅ \| C`, `C` acyclic | `check_levels` / `check` |

The implementation follows the rules literally. The decisions below are about how they
are run, not about what they accept.

---

## 2. Implementation decisions and differences from the formal semantics

### 2.1 Boolean operators evaluate both operands

`⟦b1 and b2⟧ = ⟦b1⟧ ∧ ⟦b2⟧` is defined only when **both** operands are defined. `evalb`
therefore evaluates both operands before combining them, instead of using OCaml's
short-circuiting `&&` and `||`. For example, `if false and y > 0 then …` with `y` unbound
is a fault, as in the semantics, and does not evaluate to `false`. For well-typed programs
the two behaviours coincide, because `wfb` requires both operands to be well formed.
(Tests: `test_interpreter.ml`, "evaluation is strict".)

### 2.2 Faults raise an exception

In the semantics a faulty thread simply has no applicable rule, and a configuration
with a faulty thread is classified as a *fault*. The interpreter raises
`Runtime_error` as soon as it tries to step a faulty thread (unbound variable,
`unlock` of a lock the thread does not hold, `join` of a thread that does not exist).
It does not keep running the other threads.

* This matches the classification in the report: a fault takes precedence over a deadlock or termination.
* Consequence: `explore` stops at the first reachable fault and does not report
  which schedule led there. The CLI prints `runtime error: …` and exits with code 1.
* For well-typed programs this never happens (Lemma 4.17). The randomised soundness
  test checks this on hundreds of generated programs.

### 2.3 Fresh identifiers are chosen deterministically

The rules only require *some* fresh thread id, lock id or heap address. The
interpreter picks a specific one (smallest unused thread id, largest lock id + 1,
next heap address). Thread ids can therefore be **reused** after a `join`. This is
allowed by `n ∉ dom(Π)`, and a stale handle cannot exist in a well-typed program,
because `join x` removes `x` from σT and the handle is never copied into children.

### 2.4 Exhaustive exploration of every schedule

The semantics is non-deterministic (GlobalStep). The interpreter offers two drivers:

* `run`: follows **one** schedule (the CLI uses a random one) with a fuel bound of 100 000 steps.
* `explore_report`: explores **all** schedules. It is used by `--explore`, `--deadlocks`
  and the tests to compare the type checker against real behaviour.

Two simpler designs are not adequate:

1. Enumerating schedules one by one is exponential in the length of the program: two
   threads that each run a 6-iteration loop already have far too many schedules to try.
2. Bounding the length of the schedules makes the check unsound: a deadlock that is only
   reachable after many steps would be reported as "no deadlock".
   (`tests/deadlock/negative/hidden_after_loop.dsl` has a deadlock that is only reachable
   after a 60-iteration loop.)

`explore_report` is therefore a **depth-first search over distinct global
configurations** (memoisation):

* Each configuration is explored once, however many schedules reach it. The cost is
  the number of reachable states, not the number of schedules. For the two-loop
  example above this is 1 767 states, explored in a few milliseconds.
* **Canonical keys up to renaming.** Heap addresses, lock ids and thread ids are
  allocated in the order in which the threads happen to run, so the same logical
  state can show up with permuted ids. For example, two workers can allocate their private
  variables in either order. The rules only compare these ids for equality or pick a
  fresh one, so configurations that are equal up to a renaming have the same
  behaviour. The memoisation key (`canonical`) renames them canonically: threads by a
  traversal from `main` through the thread stores, then addresses and lock ids in
  order of first occurrence. Cells that no thread can name are dropped. On the
  parallel Fibonacci demo the search visits 43 176 configurations; without the renaming
  it would visit more than 1 000 000.
* **No depth bound.** Instead there is a bound on the number of distinct
  configurations (`max_states`, default 1 000 000, CLI flag `--max-states`). If it
  is reached, the report says `complete = false`, and the CLI says
  "exploration INCOMPLETE" and exits with code 4. It never claims "no deadlock" for an
  incomplete search.
* **Non-termination.** A cycle in the state graph (for example `while true do skip`,
  or a busy-wait loop whose condition another thread has not changed yet) means that
  some schedule runs forever. It is reported with the status `OutOfFuel`, and the CLI
  prints a note. A `Deadlock` is never inferred from a cycle.
* **Witnesses.** The search remembers the schedule that leads to the first
  deadlock it finds. The CLI prints its synchronisation steps (`lock`, `unlock`,
  `spawn`, `join`, `create_lock`), what every stuck thread is waiting on, and which
  locks it holds. A test replays the witness step by step and checks that it really
  ends in a stuck configuration.

### 2.5 What is observed

The result of a run is the value of the **main thread's** integer variables
(`final_heap`: `h ∘ σI` of thread 0) plus the status. Variables that only a child
allocated are not shown, because the parent cannot name them (§2.7).

### 2.6 Integers are OCaml machine integers

`Int` is the 63-bit OCaml `int`. Arithmetic wraps around on overflow, while the
semantics uses mathematical integers. Integer literals larger than `max_int` are
rejected by the lexer with an error message.

### 2.7 Sharing by name at spawn time

This follows the semantics exactly (Spawn copies σI), but it is easy to get wrong
when writing programs, so it is worth stating. A variable is shared between parent and
child if and only if it was **already allocated** when the child was spawned:

```text
i := 0; t := spawn { i := 5 }; join t      /* i = 5: the child writes the parent's cell */
t := spawn { i := 5 }; i := 0; join t      /* i = 0: two different cells             */
```

Worker threads should therefore use variable names that the parent has not
allocated before the spawn, e.g. the loop counter `i` in `demo/positive/*.dsl`.

### 2.8 Type checker: engineering choices

* **Constraint solving** is a DFS cycle search (`find_cycle`) followed by the
  longest-path assignment (`assign_levels`, a fixpoint iteration), as in the
  solvability lemma. When there is a cycle, the error message is the cycle itself:
  each edge is printed with the reason it was generated, e.g.
  `level(lock m) < level(thread worker) because lock m is held while joining thread worker`.
* **Order of checks.** The checker stops at the first rule whose premise fails, and
  checks for a level cycle before checking that `main` releases all its locks. Only one
  error is reported.
* **Levels output.** `check_levels` returns one valid level for each `create_lock` and
  `spawn`, in program order. The CLI prints them with `--check`. Declarations are named
  by their variable, so two declarations with the same variable name in different
  scopes appear as two entries with the same name.

### 2.9 Concrete syntax and printer

* `if`, `while` and `spawn` bodies must be braced and `if` needs an `else`. This
  removes the dangling-else ambiguity. `-5` is a literal, and there is no unary minus on
  expressions.
* The pretty-printer fully parenthesises expressions. A left-nested sequence
  `(c1; c2); c3` is printed flat and parses back as `c1; (c2; c3)`. The two are equivalent,
  because sequencing is associative in the semantics. The parser only builds
  right-nested sequences, so `parse (print (parse s)) = parse s` holds (tested on
  hand-written and on 600 random programs).

---

## 3. How the implementation was validated

| Check | Where |
|---|---|
| Every semantic rule on a hand-built configuration: resulting state, blocked cases, faults | `tests/validation/test_smallstep.ml` |
| Whole programs under all schedules: exact sets of outcomes, races, deadlocks, faults, long loops, busy-waiting, witnesses, the state bound | `tests/validation/test_interpreter.ml` |
| Type checker verdicts, each **double-checked against `explore`** (positive = accepted and never deadlocks, negative = rejected and really deadlocks, conservative = rejected but safe) | `tests/validation/test_typechecker.ml` |
| **Randomised soundness test**: 600 random programs with 3 locks, 1–2 threads, nested lock sections, nested spawns and joins while holding locks. Every accepted program is explored completely and must have neither a deadlock nor a fault. The test also reports how many rejected programs really deadlock. | `tests/validation/test_soundness.ml` |
| File-based end-to-end tests through the CLI (exit codes) | `make test`: `tests/deadlock/{positive,negative,conservative}`, `demo/{positive,negative,conservative}` |
| Deterministic programs give the expected output | `make functional`: `tests/functional/`, `demo/positive/` |

Typical result of the randomised test (fixed seed, so it is reproducible):

```text
600 random programs: 332 accepted, 261 rejected (235 really deadlock, 26 do not), 7 skipped (too many states)
```

No accepted program deadlocked or faulted. About 10% of the rejected programs are in
fact safe, which measures how conservative the type system is on this family of programs.

---

## 4. Limitations and possible next steps

| Limitation | Possible next step |
|---|---|
| Exhaustive exploration suffers from state explosion: the cost grows exponentially with the number of threads, so only small programs (≈ 10⁵–10⁶ states) can be explored | Partial-order reduction (sleep/persistent sets), symmetry reduction of identical threads |
| A fault aborts the whole exploration, without a witness schedule | Add a `Fault` status with a witness, like deadlocks |
| `OutOfFuel` in the API covers both "a schedule runs forever" and "the state limit was reached" (the CLI distinguishes them via `complete`) | Separate `Diverges` and `Truncated` statuses |
| Type errors have no source positions, and only the first error is reported | Store source locations in the AST and collect all errors |
| The single-schedule runner uses a random scheduler with 100 000 steps of fuel | Configurable fuel and seed (to replay a run) |

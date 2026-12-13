open Dsl
open Helpers

let parse s = Parser.program Lexer.token (Lexing.from_string s)

let accepted src =
  match Typechecker.check (parse src) with Ok () -> true | Error _ -> false

let deadlocks src =
  List.mem Interpreter.Deadlock
    (Interpreter.statuses (Interpreter.make_configuration (parse src)))

(* well typed, and indeed no schedule deadlocks (soundness on this example) *)
let positive name src =
  check ("accept: " ^ name) (try accepted src with _ -> false);
  check ("sound, no deadlock in any schedule: " ^ name)
    (try not (deadlocks src) with _ -> false)

(* rejected, and some schedule really deadlocks *)
let negative name src =
  check ("reject: " ^ name) (try not (accepted src) with _ -> false);
  check ("really deadlocks: " ^ name) (try deadlocks src with _ -> false)

(* rejected although no schedule deadlocks (the system is conservative) *)
let conservative name src =
  check ("reject: " ^ name) (try not (accepted src) with _ -> false);
  check ("no deadlock anyway: " ^ name) (try not (deadlocks src) with _ -> false)

(* ill-formed programs: only the rejection is checked *)
let ill_typed name src =
  check ("reject: " ^ name) (try not (accepted src) with _ -> false)

let same_order = {|
  a := create_lock(); b := create_lock();
  t := spawn { lock a; lock b; unlock b; unlock a };
  lock a; lock b; unlock b; unlock a; join t |}

(* ---------- deadlock-free programs: must be accepted ---------- *)
let () =
  positive "same lock order in both threads" same_order;
  positive "shared counter under one lock"
    {| x := 0; a := create_lock();
       t := spawn { lock a; x := x + 1; unlock a };
       lock a; x := x + 10; unlock a; join t |};
  positive "lock, unlock, lock again"
    "a := create_lock(); lock a; unlock a; lock a; unlock a";
  positive "spawn and join without locks" "x := 0; t := spawn { x := 5 }; join t";
  positive "hold a lock while joining a thread that uses a higher lock"
    {| a := create_lock(); b := create_lock();
       lock a; t := spawn { lock b; unlock b }; join t; unlock a |};
  positive "lock inside a loop"
    "a := create_lock(); i := 0; while i < 3 do { lock a; i := i + 1; unlock a }";
  positive "nested spawn"
    {| a := create_lock();
       t := spawn { u := spawn { lock a; unlock a }; join u };
       lock a; unlock a; join t |}

(* ---------- programs that can deadlock: must be rejected ---------- *)
let () =
  negative "opposite lock order"
    {| a := create_lock(); b := create_lock();
       t := spawn { lock a; lock b; unlock b; unlock a };
       lock b; lock a; unlock a; unlock b; join t |};
  negative "self-deadlock" "a := create_lock(); lock a; lock a";
  negative "join while holding a lock the child needs (schedule-dependent)"
    {| a := create_lock();
       t := spawn { lock a; unlock a };
       lock a; join t; unlock a |};
  negative "lock taken before spawn, then join (always deadlocks)"
    {| a := create_lock(); lock a;
       t := spawn { lock a; unlock a }; join t; unlock a |};
  negative "child never releases the lock the parent waits for"
    "a := create_lock(); lock a; t := spawn { lock a }; join t"

(* ---------- rejected but safe: shows the system is conservative ---------- *)
let () =
  conservative "lock never released"
    "a := create_lock(); lock a";
  conservative "both orders, but in one thread"
    {| a := create_lock(); b := create_lock();
       lock a; lock b; unlock b; unlock a;
       lock b; lock a; unlock a; unlock b |}

(* ---------- ill-formed programs ---------- *)
let () =
  ill_typed "lock on an integer" "x := 1; lock x";
  ill_typed "read of undefined variable" "y := x";
  ill_typed "join of unbound thread" "join t";
  ill_typed "unlock without lock" "a := create_lock(); unlock a";
  ill_typed "variable used as int and lock" "x := 1; x := create_lock()";
  ill_typed "join inside a loop" "t := spawn { skip }; while true do { join t }";
  ill_typed "double join" "t := spawn { skip }; join t; join t"

(* ---------- inferred levels ---------- *)
let () =
  check "levels: thread < lock a < lock b in the same-order program"
    (match Typechecker.check_levels (parse same_order) with
     | Ok ls ->
         List.assoc "thread t" ls < List.assoc "lock a" ls
         && List.assoc "lock a" ls < List.assoc "lock b" ls
     | Error _ -> false);
  check "error message names the conflicting locks"
    (match Typechecker.check (parse "a := create_lock(); lock a; lock a") with
     | Error m -> contains m "lock a"
     | Ok () -> false)

(* ---------- more deadlock-free programs ---------- *)
let () =
  positive "same lock taken in both branches of an if"
    {| a := create_lock(); x := 1;
       if x > 0 then { lock a; x := 2 } else { lock a };
       unlock a |};
  positive "hand-over-hand locking along a chain a < b < c"
    {| a := create_lock(); b := create_lock(); c := create_lock();
       t := spawn { lock a; lock b; unlock a; lock c; unlock b; unlock c };
       lock a; lock b; unlock a; lock c; unlock b; unlock c; join t |};
  positive "three philosophers with a global fork order"
    {| f0 := create_lock(); f1 := create_lock(); f2 := create_lock();
       p1 := spawn { lock f1; lock f2; unlock f2; unlock f1 };
       p2 := spawn { lock f0; lock f2; unlock f2; unlock f0 };
       lock f0; lock f1; unlock f1; unlock f0; join p1; join p2 |};
  positive "spawn and join inside the same loop iteration"
    {| x := 0; i := 0; a := create_lock();
       while i < 2 do { t := spawn { lock a; x := x + 1; unlock a }; join t; i := i + 1 } |};
  positive "threads spawned in a loop and never joined"
    {| x := 0; i := 0; a := create_lock();
       while i < 2 do { t := spawn { lock a; x := x + 1; unlock a }; i := i + 1 } |};
  positive "a lock created and used only inside a child"
    {| t := spawn { m := create_lock(); lock m; unlock m }; join t |};
  positive "child joins its own child while holding a lock the grandchild does not use"
    {| a := create_lock(); b := create_lock();
       t := spawn { lock a; u := spawn { lock b; unlock b }; join u; unlock a };
       join t |};
  positive "bank transfers in both directions, accounts always locked in the same order"
    {| ka := create_lock(); kb := create_lock(); acc_a := 100; acc_b := 50;
       t := spawn { lock ka; lock kb; acc_a := acc_a - 30; acc_b := acc_b + 30; unlock kb; unlock ka };
       lock ka; lock kb; acc_b := acc_b - 20; acc_a := acc_a + 20; unlock kb; unlock ka;
       join t |};
  positive "parallel Fibonacci: fib(n-1) and fib(n-2) in two threads"
    {| n := 6; r1 := 0; r2 := 0;
       t1 := spawn { a := 0; b := 1; i := 0; while i < n - 1 do { c := a + b; a := b; b := c; i := i + 1 }; r1 := a };
       t2 := spawn { a := 0; b := 1; i := 0; while i < n - 2 do { c := a + b; a := b; b := c; i := i + 1 }; r2 := a };
       join t1; join t2; fib := r1 + r2 |}

(* ---------- more programs that can deadlock ---------- *)
let () =
  negative "three philosophers, each takes left then right (cycle of length 3)"
    {| f0 := create_lock(); f1 := create_lock(); f2 := create_lock();
       p1 := spawn { lock f1; lock f2; unlock f2; unlock f1 };
       p2 := spawn { lock f2; lock f0; unlock f0; unlock f2 };
       lock f0; lock f1; unlock f1; unlock f0; join p1; join p2 |};
  negative "opposite order hidden after a long loop"
    {| a := create_lock(); b := create_lock(); i := 0;
       while i < 30 do { i := i + 1 };
       t := spawn { lock a; lock b; unlock b; unlock a };
       lock b; lock a; unlock a; unlock b; join t |};
  negative "transitive join: the grandchild needs the lock main holds"
    {| a := create_lock(); lock a;
       t := spawn { u := spawn { lock a; unlock a }; join u };
       join t; unlock a |};
  negative "a child joins its own child while holding a lock the grandchild needs"
    {| b := create_lock();
       t := spawn { lock b; u := spawn { lock b; unlock b }; join u; unlock b };
       join t |};
  negative "bank transfers in both directions, accounts locked in opposite orders"
    {| ka := create_lock(); kb := create_lock(); acc_a := 100; acc_b := 50;
       t := spawn { lock ka; lock kb; acc_a := acc_a - 30; acc_b := acc_b + 30; unlock kb; unlock ka };
       lock kb; lock ka; acc_b := acc_b - 20; acc_a := acc_a + 20; unlock ka; unlock kb;
       join t |};
  negative "opposite order inside loops"
    {| a := create_lock(); b := create_lock();
       t := spawn { i := 0; while i < 2 do { lock a; lock b; unlock b; unlock a; i := i + 1 } };
       j := 0; while j < 2 do { lock b; lock a; unlock a; unlock b; j := j + 1 };
       join t |}

(* ---------- more rejected-but-safe programs ---------- *)
let () =
  conservative "a gate lock makes opposite orders safe, but the checker cannot see it"
    {| g := create_lock(); a := create_lock(); b := create_lock();
       t := spawn { lock g; lock a; lock b; unlock b; unlock a; unlock g };
       lock g; lock b; lock a; unlock a; unlock b; unlock g; join t |};
  conservative "lock and unlock in two ifs with the same condition"
    {| a := create_lock(); x := 1;
       if x > 0 then { lock a } else { skip };
       if x > 0 then { unlock a } else { skip } |};
  conservative "thread spawned in both branches, joined after the if (levels differ)"
    {| if true then { t := spawn { skip } } else { t := spawn { skip } }; join t |};
  conservative "variable defined inside a loop body, read after the loop"
    {| i := 0; while i < 1 do { y := 1; i := i + 1 }; x := y |}

(* ---------- more ill-formed programs ---------- *)
let () =
  ill_typed "if branches end holding different locks"
    "a := create_lock(); x := 1; if x > 0 then { lock a } else { skip }; unlock a";
  ill_typed "while body acquires a lock without releasing it"
    "a := create_lock(); i := 0; while i < 2 do { lock a; i := i + 1 }";
  ill_typed "a thread ends while holding a lock"
    "a := create_lock(); t := spawn { lock a }; join t";
  ill_typed "a child unlocks a lock held by its parent"
    "a := create_lock(); lock a; t := spawn { unlock a }; join t; unlock a";
  ill_typed "thread handles are not visible in children"
    "t := spawn { skip }; u := spawn { join t }; join u; join t";
  ill_typed "lock declared twice" "a := create_lock(); a := create_lock()";
  ill_typed "thread handle used as an integer" "t := spawn { skip }; x := t + 1";
  ill_typed "thread variable defined twice" "t := spawn { skip }; t := spawn { skip }";
  ill_typed "lock still held at the end of main"
    "a := create_lock(); b := create_lock(); lock a; lock b; unlock b";
  ill_typed "undefined variable behind a false conjunct is still an error"
    "if false and y > 0 then { x := 1 } else { x := 2 }"

(* ---------- error messages and levels ---------- *)
let () =
  let msg src = match Typechecker.check (parse src) with Error m -> m | Ok () -> "" in
  check "join cycle: message mentions the thread and the held lock"
    (let m = msg "a := create_lock(); t := spawn { lock a; unlock a }; lock a; join t; unlock a" in
     contains m "thread t" && contains m "lock a");
  check "levels: a lock held while joining is below the thread"
    (match Typechecker.check_levels
             (parse {| a := create_lock(); b := create_lock(); lock a;
                       t := spawn { lock b; unlock b }; join t; unlock a |}) with
     | Ok ls -> List.assoc "lock a" ls < List.assoc "thread t" ls
                && List.assoc "thread t" ls < List.assoc "lock b" ls
     | Error _ -> false);
  check "levels: a program without locks or threads has no levels"
    (Typechecker.check_levels (parse "x := 1") = Ok [])

let () = finish "typechecker"
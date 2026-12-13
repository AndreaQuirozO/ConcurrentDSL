open Dsl
open Interpreter
open Helpers

(* ---------- helpers ---------- *)

let config src =
  make_configuration (Parser.program Lexer.token (Lexing.from_string src))

let outcomes src = explore (config src)

(* exact set of (status, final heap) over all interleavings *)
let expect name src expected =
  check name (try outcomes src = expected with _ -> false)

(* exact set of statuses over all interleavings *)
let expect_status name src expected =
  check name (try statuses (config src) = expected with _ -> false)

(* a particular outcome is reachable in some interleaving *)
let reachable name src o =
  check name (try List.mem o (outcomes src) with _ -> false)

(* running the program raises a runtime fault *)
let faults name src =
  check name (try ignore (outcomes src); false with Runtime_error _ -> true)

(* ---------- sequential core ---------- *)
let () =
  expect "assign" "x := 1; y := x + 2"
    [ (Terminated, [ ("x", 1); ("y", 3) ]) ];
  expect "reassign updates the same cell" "x := 1; x := x + 1"
    [ (Terminated, [ ("x", 2) ]) ];
  expect "while loop" "x := 0; while x < 3 do { x := x + 1 }"
    [ (Terminated, [ ("x", 3) ]) ];
  expect "while: body never runs" "x := 5; while x < 3 do { x := 0 }"
    [ (Terminated, [ ("x", 5) ]) ];
  expect "if: then branch" "x := 5; if x > 3 then { y := 1 } else { y := 0 }"
    [ (Terminated, [ ("x", 5); ("y", 1) ]) ];
  expect "if: else branch" "x := 1; if x > 3 then { y := 1 } else { y := 0 }"
    [ (Terminated, [ ("x", 1); ("y", 0) ]) ];
  expect "boolean connectives"
    "x := 2; if x > 1 and not (x = 5) or false then { y := 1 } else { y := 0 }"
    [ (Terminated, [ ("x", 2); ("y", 1) ]) ];
  expect "empty program body" "skip" [ (Terminated, []) ];
  expect "infinite loop hits the depth bound"
    "while true do { skip }" [ (OutOfFuel, []) ]

(* ---------- threads ---------- *)
let () =
  expect "spawn + join: child's write is visible"
    "x := 0; t := spawn { x := 5 }; join t"
    [ (Terminated, [ ("x", 5) ]) ];
  expect "join waits for an unfinished child"
    "x := 0; t := spawn { x := 1; x := x + 1 }; join t; y := x"
    [ (Terminated, [ ("x", 2); ("y", 2) ]) ];
  expect "race: both final values are possible"
    "x := 0; t := spawn { x := 1 }; x := 2; join t"
    [ (Terminated, [ ("x", 1) ]); (Terminated, [ ("x", 2) ]) ];
  expect "atomic increments commute"
    "x := 0; t := spawn { x := x + 1 }; x := x + 10; join t"
    [ (Terminated, [ ("x", 11) ]) ];
  expect "unjoined child still runs to completion"
    "x := 0; t := spawn { x := 7 }" [ (Terminated, [ ("x", 7) ]) ];
  expect "nested spawn"
    "x := 0; t := spawn { u := spawn { x := 3 }; join u; x := x + 1 }; join t"
    [ (Terminated, [ ("x", 4) ]) ];
  expect "two children"
    "x := 0; y := 0; t := spawn { x := 1 }; u := spawn { y := 2 }; join t; join u"
    [ (Terminated, [ ("x", 1); ("y", 2) ]) ]

(* ---------- locks and deadlock ---------- *)
let () =
  expect_status "two distinct locks can both be held"
    "a := create_lock(); b := create_lock(); lock a; lock b; unlock b; unlock a"
    [ Terminated ];
  expect_status "same lock order: never deadlocks"
    "a := create_lock(); b := create_lock(); \
     t := spawn { lock a; lock b; unlock b; unlock a }; \
     lock a; lock b; unlock b; unlock a; join t"
    [ Terminated ];
  expect_status "opposite lock order: some schedules deadlock, some don't"
    "a := create_lock(); b := create_lock(); \
     t := spawn { lock a; lock b; unlock b; unlock a }; \
     lock b; lock a; unlock a; unlock b; join t"
    [ Terminated; Deadlock ];
  expect_status "self-deadlock (non-reentrant lock)"
    "a := create_lock(); lock a; lock a" [ Deadlock ];
  expect_status "lock released then reacquired"
    "a := create_lock(); lock a; unlock a; lock a; unlock a" [ Terminated ];
  expect_status "mutual exclusion: second thread waits, then proceeds"
    "a := create_lock(); \
     t := spawn { lock a; unlock a }; lock a; unlock a; join t"
    [ Terminated ];
  expect_status "holding a lock while joining a thread that needs it (schedule-dependent)"
    "a := create_lock(); t := spawn { lock a; unlock a }; \
     lock a; join t; unlock a"
    [ Terminated; Deadlock ];
  expect_status "lock taken BEFORE spawn, then join: always deadlocks"
    "a := create_lock(); lock a; t := spawn { lock a; unlock a }; \
     join t; unlock a"
    [ Deadlock ];
  expect_status "join on a thread blocked forever is a deadlock"
    "a := create_lock(); lock a; t := spawn { lock a }; join t"
    [ Deadlock ];
  reachable "deadlock outcome carries the heap too"
    "x := 1; a := create_lock(); lock a; lock a"
    (Deadlock, [ ("x", 1) ])

(* ---------- runtime faults (ill-formed programs) ---------- *)
let () =
  faults "read of undefined variable" "x := y";
  faults "child's new variable is invisible to the parent"
    "t := spawn { y := 1 }; join t; x := y";
  faults "unlock without holding" "a := create_lock(); unlock a";
  faults "lock on undeclared lock" "lock a";
  faults "join of unbound thread variable" "join t";
  faults "joining twice" "t := spawn { skip }; join t; join t"

(* ---------- evaluation is strict, as in the semantics ---------- *)
let () =
  faults "and evaluates both operands (no short-circuit)"
    "if false and y > 0 then { x := 1 } else { x := 2 }";
  faults "or evaluates both operands (no short-circuit)"
    "if true or y > 0 then { x := 1 } else { x := 2 }"

(* ---------- sharing through the heap at spawn time ---------- *)
let () =
  expect "child writes a cell that existed at spawn: parent sees it"
    "i := 0; t := spawn { i := 5 }; join t"
    [ (Terminated, [ ("i", 5) ]) ];
  expect "parent declares the same name AFTER spawn: two different cells"
    "t := spawn { i := 5 }; i := 0; join t"
    [ (Terminated, [ ("i", 0) ]) ];
  faults "child cannot read a variable the parent allocates later"
    "t := spawn { y := x }; x := 1; join t";
  expect "two children with private loop counters of the same name"
    "x := 0; a := create_lock(); \
     t := spawn { i := 0; while i < 2 do { lock a; x := x + 1; unlock a; i := i + 1 } }; \
     u := spawn { i := 0; while i < 2 do { lock a; x := x + 1; unlock a; i := i + 1 } }; \
     join t; join u"
    [ (Terminated, [ ("x", 4) ]) ];
  expect "thread ids are reused after a join without confusion"
    "x := 0; t := spawn { x := 1 }; join t; u := spawn { x := x + 1 }; join u"
    [ (Terminated, [ ("x", 2) ]) ]

(* ---------- exhaustive exploration: long and concurrent programs ---------- *)

(* final value of one variable over all terminating schedules *)
let finals var src =
  outcomes src
  |> List.filter_map (fun (s, h) -> if s = Terminated then List.assoc_opt var h else None)
  |> List.sort_uniq compare

let () =
  expect "long sequential loop is explored to the end (no depth cut-off)"
    "i := 0; s := 0; while i < 100 do { s := s + i; i := i + 1 }"
    [ (Terminated, [ ("i", 100); ("s", 4950) ]) ];
  expect_status "deadlock hidden behind a long loop is still found"
    "a := create_lock(); b := create_lock(); i := 0; \
     while i < 60 do { i := i + 1 }; \
     t := spawn { lock a; lock b; unlock b; unlock a }; \
     lock b; lock a; unlock a; unlock b; join t"
    [ Terminated; Deadlock ];
  check "two looping threads interleave: atomic increments never get lost"
    (try finals "x"
           "x := 0; t := spawn { i := 0; while i < 6 do { x := x + 1; i := i + 1 } }; \
            j := 0; while j < 6 do { x := x + 1; j := j + 1 }; join t" = [ 12 ]
     with _ -> false);
  check "read-then-write is a data race: an update can be lost"
    (try finals "x"
           "x := 0; t := spawn { r := x; x := r + 1 }; s := x; x := s + 1; join t" = [ 1; 2 ]
     with _ -> false);
  check "the same race under a lock: only one result"
    (try finals "x"
           "x := 0; a := create_lock(); \
            t := spawn { lock a; r := x; x := r + 1; unlock a }; \
            lock a; s := x; x := s + 1; unlock a; join t" = [ 2 ]
     with _ -> false);
  expect_status "busy-wait: an unfair schedule spins forever (reported as OutOfFuel)"
    "f := 0; t := spawn { f := 1 }; while f = 0 do { skip }; join t"
    [ Terminated; OutOfFuel ];
  expect_status "child that keeps a lock forever: main may block (deadlock)"
    "a := create_lock(); t := spawn { lock a }; lock a; unlock a"
    [ Terminated; Deadlock ];
  expect_status "three philosophers, each takes left then right: can deadlock"
    "f0 := create_lock(); f1 := create_lock(); f2 := create_lock(); \
     p1 := spawn { lock f1; lock f2; unlock f2; unlock f1 }; \
     p2 := spawn { lock f2; lock f0; unlock f0; unlock f2 }; \
     lock f0; lock f1; unlock f1; unlock f0; join p1; join p2"
    [ Terminated; Deadlock ];
  expect_status "three philosophers, global fork order: never deadlocks"
    "f0 := create_lock(); f1 := create_lock(); f2 := create_lock(); \
     p1 := spawn { lock f1; lock f2; unlock f2; unlock f1 }; \
     p2 := spawn { lock f0; lock f2; unlock f2; unlock f0 }; \
     lock f0; lock f1; unlock f1; unlock f0; join p1; join p2"
    [ Terminated ]

(* ---------- the exploration report ---------- *)
let opposite =
  "a := create_lock(); b := create_lock(); \
   t := spawn { lock a; lock b; unlock b; unlock a }; \
   lock b; lock a; unlock a; unlock b; join t"

let () =
  let r = explore_report (config opposite) in
  check "report: complete, with a deadlock witness"
    (r.complete && r.witness <> None && r.states > 0);
  (* replaying the witness schedule step by step reaches a stuck configuration *)
  check "report: the witness schedule is a real execution ending in a deadlock"
    (match r.witness with
     | None -> false
     | Some (trace, g_end) ->
         let g =
           List.fold_left
             (fun g (n, _) -> List.assoc n (successors g))
             (config opposite) trace
         in
         successors g = [] && not (all_done g) && canonical g = canonical g_end);
  check "report: blocked_threads names what each stuck thread waits on and holds"
    (match r.witness with
     | Some (_, g) ->
         List.sort compare (List.map (fun (_, w, h) -> (w, h)) (blocked_threads g))
         = [ ("lock a", [ "b" ]); ("lock b", [ "a" ]) ]
     | None -> false);
  let r = explore_report ~max_states:10
      (config "i := 0; while i < 100 do { i := i + 1 }") in
  check "report: the state limit makes the exploration incomplete, not wrong"
    ((not r.complete) && List.mem OutOfFuel (List.map fst r.outcomes)
     && not (List.mem Terminated (List.map fst r.outcomes)));
  let r = explore_report (config "x := 1") in
  check "report: no witness for a deadlock-free program"
    (r.complete && r.witness = None)

(* ---------- one schedule (run) agrees with all schedules (explore) ---------- *)
let () =
  List.iter
    (fun (name, src) ->
       check ("run's outcome is one of explore's: " ^ name)
         (try
            let st, g = run ~pick:random (config src) in
            List.mem (st, final_heap g) (outcomes src)
          with _ -> false))
    [ ("race", "x := 0; t := spawn { r := x; x := r + 1 }; s := x; x := s + 1; join t");
      ("opposite order", opposite);
      ("counter", "x := 0; a := create_lock(); t := spawn { lock a; x := x + 1; unlock a }; \
                   lock a; x := x + 10; unlock a; join t") ]

let () = finish "interpreter"
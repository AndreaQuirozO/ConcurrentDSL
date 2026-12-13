(* Randomised check of the soundness theorem:
     well typed  ==>  no reachable deadlock and no fault, in ANY schedule.
   We generate many small programs with locks, spawns and joins (with a fixed
   seed, so runs are reproducible), type check them, and explore every
   schedule of each. Rejected programs are also explored, to measure how often
   the checker rejects a program that really deadlocks. *)
open Dsl
open Ast
open Helpers

let rec seq = function [] -> Skip | [ c ] -> c | c :: r -> Seq (c, seq r)
let pick l = List.nth l (Random.int (List.length l))
let locks = [ "a"; "b"; "c" ]

(* A block of work: increments of x, and lock sections that may nest. Taking a
   lock that is already held is allowed on purpose (self-deadlock), rarely. *)
let rec block depth held =
  List.concat
    (List.init (1 + Random.int 2) (fun _ ->
         if depth = 0 || Random.int 3 = 0 then [ Assign ("x", Plus (Var "x", Int 1)) ]
         else
           let free = List.filter (fun l -> not (List.mem l held)) locks in
           let l = if free = [] || Random.int 12 = 0 then pick locks else pick free in
           (Lock l :: block (depth - 1) (l :: held)) @ [ Unlock l ]))

(* A thread body: work, and sometimes a nested spawn/join of a grandchild,
   possibly while holding a lock. *)
let body () =
  let work = block 2 [] in
  if Random.int 4 = 0 then
    let inner = Spawn ("u", seq (block 1 [])) in
    let join_u =
      if Random.bool () then [ Join "u" ] else (let l = pick locks in [ Lock l; Join "u"; Unlock l ])
    in
    (inner :: work) @ join_u
  else work

(* main: create the locks, spawn 1-2 threads, do some work, and join each
   thread (sometimes while holding a lock, sometimes never). *)
let program () =
  let decls = List.map (fun l -> CreateLock l) locks @ [ Assign ("x", Int 0) ] in
  let threads = List.init (1 + Random.int 2) (fun i -> "t" ^ string_of_int i) in
  let spawns = List.map (fun t -> Spawn (t, seq (body ()))) threads in
  let joins =
    List.concat_map
      (fun t ->
         match Random.int 5 with
         | 0 -> []                                   (* never joined *)
         | 1 -> let l = pick locks in [ Lock l; Join t; Unlock l ]
         | _ -> [ Join t ])
      threads
  in
  let pre_lock = if Random.int 6 = 0 then [ Lock "a" ] else [] in
  let post_unlock = if pre_lock = [] then [] else [ Unlock "a" ] in
  seq (decls @ pre_lock @ spawns @ post_unlock @ block 2 [] @ joins)

type verdict = Safe | Deadlocks | Faults | TooBig

let verdict c =
  try
    let r = Interpreter.explore_report ~max_states:20_000 (Interpreter.make_configuration c) in
    if not r.complete then TooBig
    else if List.mem Interpreter.Deadlock (List.map fst r.outcomes) then Deadlocks
    else Safe
  with Interpreter.Runtime_error _ -> Faults

let () =
  Random.init 462;
  let n = 600 in
  let acc = ref 0 and acc_bad = ref 0 and rej = ref 0 and rej_dead = ref 0
  and rej_safe = ref 0 and too_big = ref 0 and printed = ref false and rt_bad = ref 0 in
  for _ = 1 to n do
    let c = program () in
    (* the printer's output parses back to the same program *)
    (match Parser.program Lexer.token (Lexing.from_string (Pprint.strCom (0, c))) with
     | c' when c' = c -> ()
     | _ | (exception _) -> incr rt_bad);
    match Typechecker.check c, verdict c with
    | _, TooBig -> incr too_big
    | Ok (), Safe -> incr acc
    | Ok (), (Deadlocks | Faults) ->
        incr acc_bad;
        if not !printed then (
          printed := true;
          print_endline "counterexample to soundness:";
          print_endline (Pprint.strCom (2, c)))
    | Error _, Deadlocks -> incr rej; incr rej_dead
    | Error _, _ -> incr rej; incr rej_safe
  done;
  Printf.printf
    "%d random programs: %d accepted, %d rejected (%d really deadlock, %d do not), \
     %d skipped (too many states)\n"
    n !acc !rej !rej_dead !rej_safe !too_big;
  check "soundness: no accepted program deadlocks or faults in any schedule" (!acc_bad = 0);
  check "the generator produces accepted programs" (!acc > 50);
  check "the generator produces rejected programs that really deadlock" (!rej_dead > 50);
  check "few programs are skipped" (!too_big * 20 < n);
  check "random programs: print then parse gives the same AST" (!rt_bad = 0);
  finish "soundness"

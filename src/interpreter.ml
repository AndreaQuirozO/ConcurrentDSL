open Ast

module IntMap = Map.Make (Int)
module IntSet = Set.Make (Int)
module StrMap = Map.Make (String)

(* The program is ill-formed at runtime (the type checker should later rule
   most of these out). Different from being blocked, which is normal . *)
exception Runtime_error of string

(* ---------- configurations ---------- *)

type store = int StrMap.t

(* γ = ⟨σI, σL, σT, λ, c⟩ *)
type loc = {
  si : store;          (* σI: int var  -> heap address *)
  sl : store;          (* σL: lock var -> lock id *)
  st : store;          (* σT: thread var -> thread id *)
  locked : IntSet.t;   (* λ: lock ids held by this thread *)
  c : com;
}

(* ⟨Π, h⟩ *)
type global = {
  pi : loc IntMap.t;   (* Π: thread id -> local configuration *)
  heap : int IntMap.t; (* h: address -> value *)
}

let main_id = 0

let make_configuration (c : com) : global =
  let main = { si = StrMap.empty; sl = StrMap.empty; st = StrMap.empty;
               locked = IntSet.empty; c } in
  { pi = IntMap.singleton main_id main; heap = IntMap.empty }

let terminated l = match l.c with Skip -> true | _ -> false

(* ---------- predicates from the rules ---------- *)

(* n ∉ dom(Π) *)
let fresh_thread g =
  let rec go n = if IntMap.mem n g.pi then go (n + 1) else n in
  go 0

(* fresh_lock(n): no thread's σL mentions n *)
let fresh_lock g =
  1 + IntMap.fold
        (fun _ l acc -> StrMap.fold (fun _ n acc -> max n acc) l.sl acc)
        g.pi (-1)

(* available_lock(n): no thread (including this one) holds n *)
let available_lock g n =
  IntMap.for_all (fun _ l -> not (IntSet.mem n l.locked)) g.pi

(* fresh heap address (the heap never shrinks, so its size is unused) *)
let fresh_addr g = IntMap.cardinal g.heap

(* ---------- expressions: ⟦a⟧(h ∘ σI) ---------- *)

let find name s x =
  match StrMap.find_opt x s with
  | Some n -> n
  | None -> raise (Runtime_error (Printf.sprintf "unbound %s variable %s" name x))

let rec evala g l a : int =
  match a with
  | Int n -> n
  | Var x -> IntMap.find (find "integer" l.si x) g.heap
  | Plus (a1, a2) -> evala g l a1 + evala g l a2
  | Minus (a1, a2) -> evala g l a1 - evala g l a2
  | Times (a1, a2) -> evala g l a1 * evala g l a2

let rec evalb g l b : bool =
  match b with
  | True -> true
  | False -> false
  | Equals (a1, a2) -> evala g l a1 = evala g l a2
  | NotEquals (a1, a2) -> evala g l a1 <> evala g l a2
  | Less (a1, a2) -> evala g l a1 < evala g l a2
  | LessEq (a1, a2) -> evala g l a1 <= evala g l a2
  | Greater (a1, a2) -> evala g l a1 > evala g l a2
  | GreaterEq (a1, a2) -> evala g l a1 >= evala g l a2
  | Not b -> not (evalb g l b)
  (* Both operands are always evaluated, as in the semantics (no short-circuit):
     [false and y > 0] with y unbound is a fault, not [false]. *)
  | And (b1, b2) -> let v1 = evalb g l b1 in let v2 = evalb g l b2 in v1 && v2
  | Or (b1, b2) -> let v1 = evalb g l b1 in let v2 = evalb g l b2 in v1 || v2

(* ---------- local step  ⟨Π,h,γ⟩ → ⟨Π',h',γ'⟩ ---------- *)

type result =
  | Stepped of global * loc   (* new Π', h'; and the new local config γ' *)
  | Blocked                   (* no rule applies right now (waiting, or skip) *)

let rec step (g : global) (l : loc) : result =
  match l.c with
  | Skip -> Blocked
  | Assign (x, a) ->
      let v = evala g l a in
      (match StrMap.find_opt x l.si with
       | Some addr ->
           Stepped ({ g with heap = IntMap.add addr v g.heap }, { l with c = Skip })
       | None ->
           let addr = fresh_addr g in
           Stepped ({ g with heap = IntMap.add addr v g.heap },
                    { l with si = StrMap.add x addr l.si; c = Skip }))
  | Seq (Skip, c2) -> Stepped (g, { l with c = c2 })
  | Seq (c1, c2) ->
      (match step g { l with c = c1 } with
       | Stepped (g', l') -> Stepped (g', { l' with c = Seq (l'.c, c2) })
       | Blocked -> Blocked)
  | If (b, c1, c2) ->
      Stepped (g, { l with c = (if evalb g l b then c1 else c2) })
  | While (b, c1) ->
      Stepped (g, { l with c = If (b, Seq (c1, l.c), Skip) })
  | Spawn (x, c1) ->
      let n = fresh_thread g in
      let child = { l with st = StrMap.empty; locked = IntSet.empty; c = c1 } in
      Stepped ({ g with pi = IntMap.add n child g.pi },
               { l with st = StrMap.add x n l.st; c = Skip })
  | Join x ->
      let n = find "thread" l.st x in
      (match IntMap.find_opt n g.pi with
       | Some child when terminated child ->
           Stepped ({ g with pi = IntMap.remove n g.pi },
                    { l with st = StrMap.remove x l.st; c = Skip })
       | Some _ -> Blocked
       | None -> raise (Runtime_error ("join: no such thread " ^ x)))
  | CreateLock x ->
      let n = fresh_lock g in
      Stepped (g, { l with sl = StrMap.add x n l.sl; c = Skip })
  | Lock x ->
      let n = find "lock" l.sl x in
      if available_lock g n
      then Stepped (g, { l with locked = IntSet.add n l.locked; c = Skip })
      else Blocked
  | Unlock x ->
      let n = find "lock" l.sl x in
      if IntSet.mem n l.locked
      then Stepped (g, { l with locked = IntSet.remove n l.locked; c = Skip })
      else raise (Runtime_error ("unlock of a lock not held: " ^ x))

(* ---------- global step  ⟨Π,h⟩ ⇒ ⟨Π'',h'⟩ ---------- *)

(* All possible next global configurations, tagged with the thread that moved.
   The GlobalStep rule is: pick any element of this list. *)
let successors (g : global) : (int * global) list =
  IntMap.fold
    (fun n l acc ->
       match step g l with
       | Stepped (g', l') -> (n, { g' with pi = IntMap.add n l' g'.pi }) :: acc
       | Blocked -> acc)
    g.pi []
  |> List.rev

(* ---------- observing results ---------- *)

(* Values of the main thread's integer variables, read through σI and h.
   Sorted by variable name. *)
let final_heap (g : global) : (var * int) list =
  let main = IntMap.find main_id g.pi in
  StrMap.bindings main.si
  |> List.map (fun (x, addr) -> (x, IntMap.find addr g.heap))

type status = Terminated | Deadlock | OutOfFuel

type outcome = status * (var * int) list

let all_done g = IntMap.for_all (fun _ l -> terminated l) g.pi

(* ---------- schedulers and drivers ---------- *)

type scheduler = (int * global) list -> int * global

let first : scheduler = List.hd
let random : scheduler = fun s -> List.nth s (Random.int (List.length s))

(* Run ONE schedule. Deadlock = unfinished threads but none can step. *)
let run ?(fuel = 100_000) ?(pick = first) (g : global) : status * global =
  let rec go fuel g =
    if all_done g then (Terminated, g)
    else if fuel = 0 then (OutOfFuel, g)
    else match successors g with
      | [] -> (Deadlock, g)
      | s -> go (fuel - 1) (snd (pick s))
  in
  go fuel g

(* ---------- exhaustive exploration of the state space ---------- *)

(* Memoisation key of a global configuration.
   Heap addresses, lock ids and thread ids are allocated in the order in which
   the threads happen to run, so the SAME logical state can be reached with
   permuted ids (e.g. two workers allocating their private variables in either
   order). The rules only ever compare these ids for equality or pick a fresh
   one, so configurations that are equal up to a renaming of addresses, lock
   ids and thread ids have the same behaviour. The key therefore renames them
   in a canonical order: threads by a traversal from main through the thread
   stores, then addresses and lock ids in order of first occurrence. Heap cells
   that no thread can name are dropped (they can never be read again).
   (Maps are converted to sorted lists: maps with equal bindings can have
   different tree shapes, so the records cannot be compared with (=).) *)
type key = ((var * int) list * (var * int) list * (var * int) list * int list * com) list
           * int list

let canonical (g : global) : key =
  let renamer () =
    let tbl = Hashtbl.create 16 and next = ref 0 in
    let get x = match Hashtbl.find_opt tbl x with
      | Some y -> y
      | None -> let y = !next in Hashtbl.add tbl x y; incr next; y in
    (tbl, next, get) in
  let tids, _, tid = renamer () in
  let order = ref [] in
  let rec visit n =
    if IntMap.mem n g.pi && not (Hashtbl.mem tids n) then begin
      ignore (tid n); order := n :: !order;
      StrMap.iter (fun _ m -> visit m) (IntMap.find n g.pi).st
    end in
  visit main_id;
  IntMap.iter (fun n _ -> visit n) g.pi;           (* threads with no handle left *)
  let addrs, naddrs, addr = renamer () in
  let _, _, lid = renamer () in
  let thread n =
    let l = IntMap.find n g.pi in
    let si = List.map (fun (x, a) -> (x, addr a)) (StrMap.bindings l.si) in
    let sl = List.map (fun (x, k) -> (x, lid k)) (StrMap.bindings l.sl) in
    let st = List.map (fun (x, m) ->
        (x, match Hashtbl.find_opt tids m with Some i -> i | None -> -1 - m))
        (StrMap.bindings l.st) in
    let locked = List.sort compare (List.map lid (IntSet.elements l.locked)) in
    (si, sl, st, locked, l.c) in
  let threads = List.map thread (List.rev !order) in
  let cells = Array.make !naddrs 0 in
  Hashtbl.iter (fun a i -> cells.(i) <- IntMap.find a g.heap) addrs;
  (threads, Array.to_list cells)

module StateTbl = Hashtbl.Make (struct
  type t = key
  let equal a b = compare a b = 0   (* [compare] short-cuts on shared subterms *)
  let hash = Hashtbl.hash_param 64 512
end)

(* The command a thread is about to execute: head(c1; c2) = head(c1). *)
let rec head c = match c with Seq (Skip, c2) -> Seq (Skip, c2) | Seq (c1, _) -> head c1 | c -> c

(* One-line description of the command that a step of [l] executes. *)
let describe_head l =
  let b = Pprint.strBexp and a = Pprint.strAexp in
  match head l.c with
  | Skip -> "skip"
  | Seq _ -> "skip; ..."                      (* SeqSkip *)
  | Assign (x, e) -> x ^ " := " ^ a e
  | If (c, _, _) -> "if " ^ b c ^ " ..."
  | While (c, _) -> "while " ^ b c ^ " ..."
  | Spawn (x, _) -> x ^ " := spawn { ... }"
  | Join x -> "join " ^ x
  | CreateLock x -> x ^ " := create_lock()"
  | Lock x -> "lock " ^ x
  | Unlock x -> "unlock " ^ x

(* A schedule: the sequence of (thread id, command executed) global steps. *)
type trace = (int * string) list

type report = {
  outcomes : outcome list;          (* distinct (status, main thread's variables) *)
  states : int;                     (* distinct configurations visited *)
  complete : bool;                  (* false iff the state limit was reached *)
  witness : (trace * global) option;(* a schedule reaching a deadlock, if any *)
}

(* Explore EVERY interleaving, as a depth-first search over distinct global
   configurations. Configurations reached by several schedules are explored
   once, so the cost is the number of reachable states, not the number of
   schedules. Outcomes:
   - Terminated: every thread is terminated;
   - Deadlock: some thread is unfinished and no thread can step;
   - OutOfFuel: a schedule that never ends (the search found a cycle, e.g. a
     loop that can spin forever) or, if [complete = false], a configuration
     that was not explored because [max_states] was reached.
   A fault (Runtime_error) in any reachable configuration aborts the search. *)
let explore_report ?(max_states = 1_000_000) (g0 : global) : report =
  let color = StateTbl.create 4096 in       (* 1: on the DFS stack, 2: done *)
  let found = Hashtbl.create 16 in
  let add o = Hashtbl.replace found o () in
  let witness = ref None and complete = ref true and count = ref 0 in
  let stack = Stack.create () in
  let visit g trace =
    let k = canonical g in
    incr count;
    if all_done g then (add (Terminated, final_heap g); StateTbl.replace color k 2)
    else
      match successors g with
      | [] ->
          add (Deadlock, final_heap g);
          if !witness = None then witness := Some (List.rev trace, g);
          StateTbl.replace color k 2
      | s ->
          StateTbl.replace color k 1;
          let labelled = List.map (fun (n, g') -> (n, describe_head (IntMap.find n g.pi), g')) s in
          Stack.push (k, trace, labelled) stack
  in
  visit g0 [];
  while not (Stack.is_empty stack) do
    let k, trace, todo = Stack.pop stack in
    match todo with
    | [] -> StateTbl.replace color k 2
    | (n, label, g') :: rest ->
        Stack.push (k, trace, rest) stack;
        (match StateTbl.find_opt color (canonical g') with
         | Some 1 -> add (OutOfFuel, final_heap g')   (* cycle: a schedule runs forever *)
         | Some _ -> ()                                (* already explored *)
         | None ->
             if !count >= max_states then (complete := false; add (OutOfFuel, final_heap g'))
             else visit g' ((n, label) :: trace))
  done;
  let outcomes = Hashtbl.fold (fun o () acc -> o :: acc) found [] |> List.sort_uniq compare in
  { outcomes; states = !count; complete = !complete; witness = !witness }

(* The distinct outcomes over all interleavings. *)
let explore ?max_states g : outcome list = (explore_report ?max_states g).outcomes

(* Just the set of statuses over all interleavings. *)
let statuses ?max_states g : status list =
  List.sort_uniq compare (List.map fst (explore ?max_states g))

(* For a deadlocked configuration: each unfinished thread, the command it is
   stuck on, and the locks it holds (by the names it uses for them). *)
let blocked_threads (g : global) : (int * string * var list) list =
  IntMap.fold
    (fun n l acc ->
       if terminated l then acc
       else
         let held = StrMap.fold (fun x id acc -> if IntSet.mem id l.locked then x :: acc else acc) l.sl [] in
         (n, describe_head l, List.rev held) :: acc)
    g.pi []
  |> List.rev

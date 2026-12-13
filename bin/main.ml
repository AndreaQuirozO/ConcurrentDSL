open Dsl

let usage () =
  prerr_endline
    "usage: dsl [--check | --explore | --deadlocks] [--max-states N] file.dsl\n\
    \  (no flag)     type check, then run ONE random schedule\n\
    \  --check       type check only, print the inferred levels\n\
    \  --explore     type check, then explore every schedule\n\
    \  --deadlocks   explore every schedule WITHOUT type checking\n\
    \  --max-states  bound on the configurations explored (default 1000000)";
  exit 2

let parse_file f =
  match open_in f with
  | exception Sys_error m -> Error m
  | ic ->
      let r =
        try Ok (Parser.program Lexer.token (Lexing.from_channel ic))
        with
        | Lexer.LexingError m -> Error m
        | Parsing.Parse_error -> Error "syntax error"
      in
      close_in ic; r

let show_vars vs =
  if vs = [] then "(no variables)"
  else String.concat ", " (List.map (fun (x, v) -> Printf.sprintf "%s = %d" x v) vs)

(* Print the result of exploring every schedule and exit with the right code. *)
let report_exploration ~max_states ast =
  let r = Interpreter.explore_report ~max_states (Interpreter.make_configuration ast) in
  Printf.printf "explored %d distinct configurations\n" r.states;
  match r.witness with
  | Some (trace, g) ->
      print_endline "DEADLOCK possible";
      (* show only the synchronisation steps: a deadlock is about them *)
      let sync (_, what) =
        List.exists (fun p -> String.starts_with ~prefix:p what) [ "lock "; "unlock "; "join " ]
        || List.exists (fun suffix -> String.ends_with ~suffix what)
             [ ":= spawn { ... }"; ":= create_lock()" ] in
      let total = List.length trace in
      let trace = List.filter sync trace in
      let n = List.length trace and keep = 25 in
      Printf.printf "synchronisation steps of a schedule that deadlocks (%d steps in total):\n"
        total;
      if n > keep then Printf.printf "  ... (%d earlier ones)\n" (n - keep);
      List.iteri
        (fun i (t, what) -> if i >= n - keep then Printf.printf "  thread %d: %s\n" t what)
        trace;
      print_endline "stuck threads:";
      List.iter
        (fun (t, what, held) ->
           Printf.printf "  thread %d waits on `%s`%s\n" t what
             (if held = [] then "" else ", holding " ^ String.concat ", " held))
        (Interpreter.blocked_threads g);
      exit 3
  | None ->
      let finished =
        List.filter_map
          (fun (s, vs) -> if s = Interpreter.Terminated then Some vs else None)
          r.outcomes
      in
      let loops = List.exists (fun (s, _) -> s = Interpreter.OutOfFuel) r.outcomes in
      if not r.complete then begin
        Printf.printf
          "exploration INCOMPLETE: stopped after %d configurations (use --max-states).\n\
           No deadlock in the explored part.\n" max_states;
        exit 4
      end;
      print_endline "no deadlock in any schedule";
      (match finished with
       | [] -> ()
       | [ vs ] -> Printf.printf "every terminating schedule ends with: %s\n" (show_vars vs)
       | _ ->
           Printf.printf "%d different final results (the program is not deterministic):\n"
             (List.length finished);
           List.iteri (fun i vs -> if i < 10 then Printf.printf "  %s\n" (show_vars vs)) finished;
           if List.length finished > 10 then print_endline "  ...");
      if loops then
        print_endline
          "note: some schedules never terminate (a loop can run forever, e.g. a \
           busy-wait under an unfair scheduler)"

let () =
  Random.self_init ();
  let rec args mode states = function
    | [] -> usage ()
    | "--check" :: r -> args `Check states r
    | "--explore" :: r -> args `Explore states r
    | "--deadlocks" :: r -> args `Deadlocks states r
    | "--max-states" :: n :: r ->
        (match int_of_string_opt n with Some n when n > 0 -> args mode n r | _ -> usage ())
    | [ f ] when String.length f > 0 && f.[0] <> '-' -> (mode, states, f)
    | _ -> usage ()
  in
  let mode, max_states, file =
    args `Run 1_000_000 (List.tl (Array.to_list Sys.argv))
  in
  let ast =
    match parse_file file with
    | Ok a -> a
    | Error m -> prerr_endline ("parse error: " ^ m); exit 2
  in
  try
    if mode = `Deadlocks then report_exploration ~max_states ast
    else begin
      let levels =
        match Typechecker.check_levels ast with
        | Error m -> prerr_endline ("type error: " ^ m); exit 1
        | Ok ls -> ls
      in
      match mode with
      | `Check ->
          print_endline "well typed";
          if levels <> [] then
            Printf.printf "inferred levels: %s\n"
              (String.concat ", " (List.map (fun (d, l) -> Printf.sprintf "%s = %d" d l) levels))
      | `Explore -> print_endline "well typed"; report_exploration ~max_states ast
      | _ ->
          let status, g =
            Interpreter.run ~pick:Interpreter.random
              (Interpreter.make_configuration ast) in
          List.iter (fun (x, v) -> Printf.printf "%s = %d\n" x v)
            (Interpreter.final_heap g);
          print_endline
            (match status with
             | Interpreter.Terminated -> "terminated"
             | Interpreter.Deadlock -> "DEADLOCK"
             | Interpreter.OutOfFuel -> "out of fuel (infinite loop?)")
    end
  with Interpreter.Runtime_error m -> prerr_endline ("runtime error: " ^ m); exit 1

let () =
  let source name =
    In_channel.with_open_bin (Filename.concat Sys.argv.(1) name) In_channel.input_all
  in
  let skill name =
    Result.fold ~error:failwith ~ok:Fun.id (Lang.Skill.of_source ~name (source (name ^ ".elm")))
  in
  let least fits =
    let rec upper budget =
      match fits budget with `Fits -> budget | `Exhausted -> upper (budget * 2)
    in
    let rec search low high =
      match high - low with
      | 0 | 1 -> high
      | _ -> (
          let middle = (low + high) / 2 in
          match fits middle with `Fits -> search low middle | `Exhausted -> search middle high)
    in
    let high = upper 1 in
    search (high / 2) high
  in
  let outcome (result : (_, [ `Interp of Interp.error ]) result) =
    match result with
    | Ok _ -> `Fits
    | Error (`Interp Interp.Budget_exhausted) -> `Exhausted
    | Error (`Interp (Interp.Crashed reason | Interp.Stuck reason)) -> failwith reason
  in
  let closure (task : Value.task) =
    match task with
    | Succeed (V_closure closure) -> closure
    | Succeed _ | Fail _ | Tool _ | And_then _ | Map _ | Map_err _ | On_error _ | Batch _ | Hole _
    | Labelled _ ->
        failwith "main is not `succeed view`"
  in
  let worktrees count =
    let random = Random.State.make [| count |] in
    let constr module_name name arguments =
      Value.V_constr { constructor = { module_name; name }; arguments }
    in
    let number value = Value.V_number (Float.of_int value) in
    let pick options = options.(Random.State.int random (Array.length options)) in
    Value.V_list
      (List.init count (fun index ->
           let branch =
             Printf.sprintf "%s/%s-%d"
               (pick [| "feat"; "fix"; "chore"; "spike"; "review" |])
               (pick [| "canvas"; "graph"; "diff"; "bus"; "lsp"; "widget"; "theme"; "log" |])
               (Random.State.int random 10_000)
           in
           let agent =
             match Random.State.int random 4 with
             | 0 -> constr "Maybe" "Nothing" []
             | _ ->
                 let total = 5 + Random.State.int random 60 in
                 constr "Maybe" "Just"
                   [
                     Value.V_record
                       [
                         ("idleSeconds", number (Random.State.int random 600));
                         ("name", Value.V_string (pick [| "claude"; "codex"; "teagent" |]));
                         ( "state",
                           constr "Widget"
                             (pick [| "Running"; "Queued"; "Done"; "NeedsYou"; "Failed" |])
                             [] );
                         ("step", number (Random.State.int random (total + 1)));
                         ("stepsTotal", number total);
                       ];
                   ]
           in
           Value.V_record
             [
               ("agent", agent);
               ("branch", Value.V_string branch);
               ("dirty", Value.V_bool (Random.State.bool random));
               ("path", Value.V_string (Printf.sprintf "/work/teaide/.worktrees/w%04d" index));
             ]))
  in
  let summary label samples =
    let sorted = Array.of_list (List.sort Float.compare samples) in
    let at fraction =
      sorted.(min (Array.length sorted - 1) (int_of_float (fraction *. float (Array.length sorted))))
    in
    Printf.printf "  %-16s min %7.3f  median %7.3f  p95 %7.3f  max %7.3f ms\n%!" label sorted.(0)
      (at 0.5) (at 0.95)
      sorted.(Array.length sorted - 1)
  in
  let start = Unix.gettimeofday () in
  let modules =
    Result.fold ~error:failwith ~ok:Fun.id
      (Lang.compile
         (Lang.Calls.taught [ skill "Widget"; skill "Bus" ] Lang.Calls.all)
         (source "Main.elm"))
  in
  Printf.printf "compile %.1f ms\n%!" ((Unix.gettimeofday () -. start) *. 1000.);
  let count = int_of_string Sys.argv.(2) and iterations = int_of_string Sys.argv.(3) in
  let rows = worktrees count in
  let main_steps = least (fun budget -> outcome (Interp.main (Interp.load ~budget modules))) in
  let all_steps =
    least (fun budget ->
        let program = Interp.load ~budget modules in
        outcome
          (Result.bind (Interp.main program) (fun task ->
               Interp.apply program (closure task) rows)))
  in
  let program = Interp.load ~budget:max_int modules in
  let view =
    Result.fold ~error:(fun (`Interp _) -> failwith "main failed") ~ok:closure (Interp.main program)
  in
  let recompute () =
    let start = Unix.gettimeofday () in
    let tree =
      Result.fold
        ~error:(fun (`Interp _) -> failwith "view failed")
        ~ok:Fun.id (Interp.apply program view rows)
    in
    let evaluated = Unix.gettimeofday () in
    let json = Yojson.Safe.to_string (Value.to_json tree) in
    let sent = Unix.gettimeofday () in
    ((evaluated -. start) *. 1000., (sent -. start) *. 1000., json)
  in
  ignore (recompute ());
  let runs = List.init iterations (fun _ -> recompute ()) in
  let _, _, json = List.hd runs in
  Printf.printf "%d rows, %d runs: %d steps per recompute, JSON %d bytes\n%!" count iterations
    (all_steps - main_steps) (String.length json);
  summary "apply" (List.map (fun (apply, _, _) -> apply) runs);
  summary "apply+to_json" (List.map (fun (_, full, _) -> full) runs)

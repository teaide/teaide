open QCheck2

let hosted () =
  let made, () = Fixture.make ~before:(fun ~home:_ ~identity:_ -> ()) in
  let owner = Converse.person made.converse (Person_id "p1") ~name:"Ravi" ~colour:"purple" in
  Result.get_ok
    (Roster.host made.log ~session:Fixture.session ~project:made.dir ~skills:made.skills made.agents made.converse ~owner
       ~members:(fun () -> [])
       ~answers:(fun _ _ -> Ok Backing.Its_owner)
       made.hub);
  made

let called (made : Fixture.t) tool arguments = Lwt_main.run (Integration.Hub.call made.hub ~integration:"agents" ~tool (`Assoc arguments))
let appended (made : Fixture.t) body = ignore (Log.append made.log ~session:Fixture.session body)

(** One thing that happens to the schedules: a tool the person calls, or what the log says as goals start and end. *)
type step =
  | Schedule of { every_minutes : int; runs : int option }
  | Pause of int  (** The schedule made at this position, or one no schedule has past the end. *)
  | Resume of int
  | Delete of int
  | Fired of { at : int; goal : string option }  (** A run of it started this goal, or was refused. *)
  | Ended of string
  | Run of int  (** The person starts it now. *)

(** Whether a schedule in the model starts goals when due. *)
type phase = Going | Paused

(** A schedule as the model keeps it: its runs, phase and firings, newest first. *)
type schedule = { id : string; runs : int option; phase : phase; firings : string option list }

let schedules =
  let step =
    Gen.(
      let at = int_range 0 3 and goal = map (fun n -> "g" ^ string_of_int n) (int_range 1 9) in
      oneof_weighted
        [
          (3, map2 (fun every_minutes runs -> Schedule { every_minutes; runs }) (int_range (-1) 90) (option (int_range (-1) 3)));
          (1, map (fun at -> Pause at) at);
          (1, map (fun at -> Resume at) at);
          (1, map (fun at -> Delete at) at);
          (3, map2 (fun at goal -> Fired { at; goal }) at (option goal));
          (2, map (fun goal -> Ended goal) goal);
          (2, map (fun at -> Run at) at);
        ])
  in
  let print_step = function
    | Schedule { every_minutes; runs } -> Printf.sprintf "schedule every %d, %s runs" every_minutes (Option.fold ~none:"unbounded" ~some:string_of_int runs)
    | Pause at -> Printf.sprintf "pause %d" at
    | Resume at -> Printf.sprintf "resume %d" at
    | Delete at -> Printf.sprintf "delete %d" at
    | Fired { at; goal } -> Printf.sprintf "fired %d: %s" at (Option.value ~default:"refused" goal)
    | Ended goal -> "ended " ^ goal
    | Run at -> Printf.sprintf "run %d" at
  in
  let state ended (s : schedule) =
    match (s.runs, s.firings) with
    | Some runs, _ when List.length s.firings >= runs -> `Finished
    | _ when s.phase = Paused -> `Paused
    | _, Some goal :: _ when not (List.mem goal ended) -> `Waiting goal
    | _ -> `Active
  in
  Test.make
    ~name:"a schedule reads as finished after its runs, paused while paused, waiting while its last goal runs and active otherwise; a run now is refused when finished or waiting"
    ~count:(Pbt.count 40)
    ~print:(fun steps -> String.concat "\n" (List.map print_step steps))
    (Gen.list_size (Gen.int_range 1 25) step)
    (fun steps ->
      let made = hosted () in
      let named made at = Option.fold ~none:"s999999" ~some:(fun (s : schedule) -> s.id) (List.nth_opt made at) in
      let refused code = function
        | Ok _ -> false
        | Error error ->
            let text = Yojson.Basic.to_string (Integration.Hub.error_to_json error) in
            let rec from at = at + String.length code <= String.length text && (String.sub text at (String.length code) = code || from (at + 1)) in
            from 0
      in
      let model, ended =
        List.fold_left
          (fun (model, ended) step ->
            let changed at change = List.mapi (fun index s -> if index = at then change s else s) model in
            match step with
            | Schedule { every_minutes; runs } -> (
                let arguments =
                  [ ("text", `String "nightly"); ("every_minutes", `Int every_minutes) ] @ Option.fold ~none:[] ~some:(fun runs -> [ ("runs", `Int runs) ]) runs
                in
                match (called made "schedule_goal" arguments, every_minutes >= 1) with
                | Ok json, true ->
                    (model @ [ { id = Yojson.Safe.Util.(to_string (member "schedule" json)); runs = Option.map (max 1) runs; phase = Going; firings = [] } ], ended)
                | Error _, false -> (model, ended)
                | (Ok _ | Error _), _ -> Test.fail_reportf "schedule every %d minutes answered wrong" every_minutes)
            | Pause at | Resume at | Delete at -> (
                let answer = called made (match step with Pause _ -> "pause_schedule" | Resume _ -> "resume_schedule" | _ -> "delete_schedule") [ ("schedule", `String (named model at)) ] in
                match (List.nth_opt model at, answer) with
                | None, Error _ -> (model, ended)
                | Some _, Ok _ -> (
                    match step with
                    | Pause _ -> (changed at (fun s -> { s with phase = Paused }), ended)
                    | Resume _ -> (changed at (fun s -> { s with phase = Going }), ended)
                    | _ -> (List.filteri (fun index _ -> index <> at) model, ended))
                | (None | Some _), (Ok _ | Error _) -> Test.fail_reportf "%s answered wrong" (print_step step))
            | Fired { at; goal } ->
                appended made
                  (Schedule_fired
                     {
                       schedule = Schedule_id (named model at);
                       firing = Option.fold ~none:(Protocol.Refused { problem = Owner_only }) ~some:(fun goal -> Protocol.Started { goal = Goal_id goal }) goal;
                     });
                (changed at (fun s -> { s with firings = goal :: s.firings }), ended)
            | Ended goal ->
                appended made (Goal_ended { goal = Goal_id goal; ending = Completed { merged = 0 } });
                (model, goal :: ended)
            | Run at -> (
                match Option.map (state ended) (List.nth_opt model at) with
                | Some (`Finished | `Waiting _ as standing) ->
                    let code = match standing with `Finished -> "schedule_finished" | `Waiting _ -> "schedule_running" in
                    if refused code (called made "run_schedule" [ ("schedule", `String (named model at)) ]) then (model, ended) else Test.fail_reportf "run %d was not refused as %s" at code
                | None -> if refused "unknown_schedule" (called made "run_schedule" [ ("schedule", `String (named model at)) ]) then (model, ended) else Test.fail_reportf "run of no schedule was not refused"
                | Some (`Paused | `Active) -> (model, ended)))
          ([], []) steps
      in
      let rows = Yojson.Safe.Util.(to_list (member "schedules" (Result.get_ok (called made "schedules" [])))) in
      List.length rows = List.length model
      && List.for_all2
           (fun row (s : schedule) ->
             let open Yojson.Safe.Util in
             let said = to_string (member "state" row) and next = member "next" row in
             to_string (member "id" row) = s.id
             && to_int (member "fired" row) = List.length s.firings
             && to_string_option (member "last_goal" row) = Option.join (List.nth_opt s.firings 0)
             &&
             match (state ended s, said, next) with
             | `Finished, "finished", `Null | `Paused, "paused", `Null -> true
             | `Waiting _, "waiting", `String _ | `Active, "active", `String _ -> true
             | _ -> Test.fail_reportf "%s reads %s" s.id said)
           rows model)

let timeline =
  let shared = lazy (hosted ()) in
  Test.make
    ~name:"a goal's timeline holds the goal's events, its agents' steps, files, asks, consents and diffs with their answers, and nothing of other goals"
    ~count:(Pbt.count 200)
    ~print:(fun (_, acts) -> String.concat "\n" (List.map (fun (event : Protocol.event) -> Yojson.Safe.to_string (Protocol.event_to_json event)) (Arbitrary.Act.events acts)))
    Gen.(
      int_bound 1_000_000_000 >>= fun n ->
      let prefix = "k" ^ string_of_int n ^ "_" in
      map
        (fun acts -> (prefix, acts))
        (list_size (int_range 0 40) (Arbitrary.Act.gen ~goals:(List.map (fun goal -> prefix ^ goal) Arbitrary.Act.goals) ~threads:Arbitrary.Act.threads ~files:Arbitrary.Act.files ~prefix)))
    (fun (prefix, acts) ->
      let made = Lazy.force shared in
      let before = Log.last made.log in
      List.iter (fun act -> appended made (Arbitrary.Act.body act)) acts;
      let shown =
        List.map (fun row -> Yojson.Safe.Util.(to_int (member "seq" row))) Yojson.Safe.Util.(to_list (member "events" (Result.get_ok (called made "timeline" [ ("id", `String (prefix ^ "g1")) ]))))
      in
      let _, expected =
        List.fold_left
          (fun ((concerned, kept), seq) (act : Arbitrary.Act.t) ->
            let has id = List.mem id concerned in
            let ours, more =
              match act with
              | Started goal | Followed goal -> (has goal, [])
              | Spawned { agent; goal; _ } -> (has goal || has agent, [ agent ])
              | Stepped agent | Ran agent | Ticked { agent; _ } | Touched { agent; _ } -> (has agent, [])
              | Staged { diff; agent; _ } -> (has agent || has diff, [ agent; diff ])
              | Accepted diff -> (has diff, [])
              | Asked { decision; agent } -> (has agent || has decision, [ agent; decision ])
              | Answered decision -> (has decision, [])
              | Consented { consent; agent } -> (has consent || Option.fold ~none:false ~some:has agent, consent :: Option.to_list agent)
              | Granted consent -> (has consent, [])
              | Commented _ | Replied _ | Questioned _ | Settled _ | Desked _ | Made _ | Noise _ -> (false, [])
            in
            (((if ours then more @ concerned else concerned), if ours then kept @ [ seq ] else kept), seq + 1))
          (([ prefix ^ "g1" ], []), before + 1) acts
        |> fst
      in
      shown = expected || Test.fail_reportf "shown %s, not %s" (String.concat " " (List.map string_of_int shown)) (String.concat " " (List.map string_of_int expected)))

let unit name check = Test.make ~name ~count:1 (Gen.pure ()) (fun () -> check ())

let units =
  [
    unit "a schedule that would run more often than every minute is refused, and none is made" (fun () ->
        let made = hosted () in
        List.for_all (fun every -> Result.is_error (called made "schedule_goal" [ ("text", `String "x"); ("every_minutes", `Int every) ])) [ 0; -5 ]
        && Yojson.Safe.Util.(to_list (member "schedules" (Result.get_ok (called made "schedules" [])))) = []);
    unit "a schedule asked for zero runs runs once" (fun () ->
        let made = hosted () in
        ignore (called made "schedule_goal" [ ("text", `String "x"); ("every_minutes", `Int 5); ("runs", `Int 0) ]);
        match Yojson.Safe.Util.(to_list (member "schedules" (Result.get_ok (called made "schedules" [])))) with
        | [ row ] -> Yojson.Safe.Util.(to_int (member "runs" row)) = 1
        | _ -> false);
    unit "a schedule whose last goal still runs is not run again now, and is active again once the goal ends" (fun () ->
        let made = hosted () in
        let id = Yojson.Safe.Util.(to_string (member "schedule" (Result.get_ok (called made "schedule_goal" [ ("text", `String "x"); ("every_minutes", `Int 5) ])))) in
        appended made (Schedule_fired { schedule = Schedule_id id; firing = Started { goal = Goal_id "g7" } });
        let running = called made "run_schedule" [ ("schedule", `String id) ] in
        appended made (Goal_ended { goal = Goal_id "g7"; ending = Completed { merged = 0 } });
        Result.is_error running && Yojson.Safe.Util.(to_list (member "schedules" (Result.get_ok (called made "schedules" [])))) |> List.for_all (fun row -> Yojson.Safe.Util.(to_string (member "state" row)) = "active"));
    unit "a thread list with no arguments is the current list, its total and places" (fun () ->
        let made = hosted () in
        match called made "threads" [] with
        | Ok json -> Yojson.Safe.Util.(to_list (member "threads" json) = [] && to_int (member "total" json) = 0)
        | Error _ -> false);
    unit "a diff the goal's agent staged, and its acceptance, are in the goal's timeline" (fun () ->
        let made = hosted () in
        let before = Log.last made.log in
        List.iter
          (fun act -> appended made (Arbitrary.Act.body act))
          [ Started "g1"; Spawned { agent = "a1"; goal = "g1"; parent = None }; Staged { diff = "d1"; agent = "a1"; files = [ "a.ml" ] }; Accepted "d1" ];
        let shown = List.map (fun row -> Yojson.Safe.Util.(to_int (member "seq" row))) Yojson.Safe.Util.(to_list (member "events" (Result.get_ok (called made "timeline" [ ("id", `String "g1") ])))) in
        shown = List.init 4 (fun n -> before + n + 1) || Test.fail_reportf "shown %s" (String.concat " " (List.map string_of_int shown)));
    unit "renaming a thread no chat has is refused" (fun () ->
        let made = hosted () in
        Result.is_error (called made "rename" [ ("thread", `String "01JDA1B2C3D4E5F6G7H8J9K0MN"); ("title", `String "x") ]));
  ]

let () = Pbt.run (units @ [ schedules; timeline ])

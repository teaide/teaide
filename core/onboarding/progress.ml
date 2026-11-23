type step = Joined | Toured | Asked | Allowed | Started | Accepted | Merged
type t = { person : string; reached : (step * float) list; commit : string option }
type error = Unwritable of { path : string; report : string }

let tour = ("Tour/step", "done")
let steps = [ Joined; Toured; Asked; Allowed; Started; Accepted; Merged ]

let step_to_string = function
  | Joined -> "joined"
  | Toured -> "toured"
  | Asked -> "asked"
  | Allowed -> "allowed"
  | Started -> "started"
  | Accepted -> "accepted"
  | Merged -> "merged"

let of_events ~person events =
  let host, last = tour in
  fst
    (List.fold_left
       (fun (t, mine) (event : Protocol.event) ->
         let reach step = if List.mem_assoc step t.reached then t else { t with reached = t.reached @ [ (step, event.ts) ] } in
         match (event.body, List.mem_assoc Joined t.reached) with
         | Member_joined joined, _ when joined.person = person -> (reach Joined, mine)
         | _, false -> (t, mine)
         | Arrangement_committed { changes; _ }, true
           when List.exists (function Protocol.Layout_picked picked -> picked.host = host && picked.item = last | _ -> false) changes ->
             (reach Toured, mine)
         | Question_answered _, true -> (reach Asked, mine)
         | Access_requested { access; _ }, true -> (t, access :: mine)
         | Access_granted { access; _ }, true when List.mem access mine -> (reach Allowed, mine)
         | Goal_created _, true -> (reach Started, mine)
         | Diff_accepted _, true -> (reach Accepted, mine)
         | Diff_merged { commit; _ }, true when not (List.mem_assoc Merged t.reached) -> ({ (reach Merged) with commit = Some commit }, mine)
         | _, true -> (t, mine))
       ({ person; reached = []; commit = None }, [])
       events)

let at t step = List.assoc_opt step t.reached

let first_merge t =
  match (at t Joined, at t Merged, t.commit) with Some joined, Some merged, Some commit -> Some (merged -. joined, commit) | _ -> None

let to_json t =
  `Assoc
    [
      ("person", `String t.person);
      ("steps", `List (List.map (fun step -> `Assoc [ ("step", `String (step_to_string step)); ("at", Option.fold ~none:`Null ~some:(fun at -> `Float at) (at t step)) ]) steps));
      ( "first_merge",
        Option.fold ~none:`Null ~some:(fun (seconds, commit) -> `Assoc [ ("seconds", `Float seconds); ("commit", `String commit) ]) (first_merge t) );
    ]

let record ~folder ~name t =
  Option.fold ~none:(Ok ())
    ~some:(fun (seconds, commit) ->
      let path = Filename.concat folder (t.person ^ ".json") in
      if Sys.file_exists path then Ok ()
      else
        match
          (try Unix.mkdir folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
          Yojson.Safe.to_file path
            (`Assoc
               [
                 ("person", `String t.person);
                 ("name", `String name);
                 ("joined", Option.fold ~none:`Null ~some:(fun at -> `Float at) (at t Joined));
                 ("seconds", `Float seconds);
                 ("commit", `String commit);
               ])
        with
        | () -> Ok ()
        | exception (Sys_error report | Unix.Unix_error (_, report, _)) -> Error (`Progress (Unwritable { path; report })))
    (first_merge t)

let team ~folder =
  match Sys.readdir folder with
  | exception Sys_error _ -> []
  | names ->
      List.filter_map
        (fun file ->
          match Yojson.Safe.from_file (Filename.concat folder file) with
          | exception (Sys_error _ | Yojson.Json_error _) -> None
          | json -> (
              let open Yojson.Safe.Util in
              match (member "person" json, member "name" json, member "seconds" json) with
              | `String person, `String name, ((`Float _ | `Int _) as seconds) -> Some (person, name, to_number seconds)
              | _ -> None))
        (List.sort String.compare (List.filter (fun file -> Filename.extension file = ".json") (Array.to_list names)))

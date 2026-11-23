type change =
  | Requested of { person : string; capability : string; reason : string }
  | Allowed of { by : string }
  | Denied of { by : string; note : string }

type event = { id : Chat.Ulid.t; request : Chat.Ulid.t; stamp : Chat.Stamp.t; change : change }
type state = Waiting | Granted of { by : string } | Refused of { by : string; note : string }
type request = { id : Chat.Ulid.t; person : string; capability : string; reason : string; asked : Chat.Stamp.t; state : state }
type refusal = Not_object | Missing of string | Bad_id of string | Unknown_change of string
type error = Unreadable of refusal | Unwritable of { path : string; report : string }

let compare (one : event) (other : event) = match Chat.Stamp.compare one.stamp other.stamp with 0 -> Chat.Ulid.compare one.id other.id | order -> order

let requests events =
  let ordered = List.sort_uniq compare events in
  let subjects = List.sort_uniq Chat.Ulid.compare (List.map (fun (event : event) -> event.request) ordered) in
  List.filter_map
    (fun subject ->
      let mine = List.filter (fun (event : event) -> event.request = subject) ordered in
      Option.map
        (fun (asked, person, capability, reason) ->
          let state =
            Option.value ~default:Waiting
              (List.find_map
                 (fun (event : event) ->
                   match event.change with
                   | Allowed { by } -> Some (Granted { by })
                   | Denied { by; note } -> Some (Refused { by; note })
                   | Requested _ -> None)
                 mine)
          in
          { id = subject; person; capability; reason; asked; state })
        (List.find_map (fun (event : event) -> match event.change with Requested { person; capability; reason } -> Some (event.stamp, person, capability, reason) | _ -> None) mine))
    subjects

let to_json (event : event) =
  let ulid value = `String (Chat.Ulid.to_string value) in
  `Assoc
    [
      ("id", ulid event.id);
      ("request", ulid event.request);
      ("time", `Int event.stamp.time);
      ("count", `Int event.stamp.count);
      ( "change",
        match event.change with
        | Requested { person; capability; reason } -> `Assoc [ ("tag", `String "requested"); ("person", `String person); ("capability", `String capability); ("reason", `String reason) ]
        | Allowed { by } -> `Assoc [ ("tag", `String "allowed"); ("by", `String by) ]
        | Denied { by; note } -> `Assoc [ ("tag", `String "denied"); ("by", `String by); ("note", `String note) ] );
    ]

let of_json json =
  let ( let* ) = Result.bind in
  let member name = function `Assoc fields -> List.assoc_opt name fields | _ -> None in
  let text name json = match member name json with Some (`String value) -> Ok value | _ -> Error (`Access (Unreadable (Missing name))) in
  let number name json = match member name json with Some (`Int value) -> Ok value | _ -> Error (`Access (Unreadable (Missing name))) in
  let ulid name json = Result.bind (text name json) (fun value -> Result.map_error (fun (`Ulid _) -> `Access (Unreadable (Bad_id name))) (Chat.Ulid.of_string value)) in
  match json with
  | `Assoc _ ->
      let* id = ulid "id" json in
      let* request = ulid "request" json in
      let* time = number "time" json in
      let* count = number "count" json in
      let* stamp = Option.to_result ~none:(`Access (Unreadable (Missing "time"))) (Chat.Stamp.make ~time ~count) in
      let* change = Option.to_result ~none:(`Access (Unreadable (Missing "change"))) (member "change" json) in
      let* change =
        match text "tag" change with
        | Ok "requested" ->
            let* person = text "person" change in
            let* capability = text "capability" change in
            let* reason = text "reason" change in
            Ok (Requested { person; capability; reason })
        | Ok "allowed" -> Result.map (fun by -> Allowed { by }) (text "by" change)
        | Ok "denied" ->
            let* by = text "by" change in
            let* note = text "note" change in
            Ok (Denied { by; note })
        | Ok other -> Error (`Access (Unreadable (Unknown_change other)))
        | Error refusal -> Error refusal
      in
      Ok { id; request; stamp; change }
  | _ -> Error (`Access (Unreadable Not_object))

let read ~folder =
  requests
    (match Sys.readdir folder with
    | exception Sys_error _ -> []
    | names ->
        List.concat_map
          (fun name ->
            if Filename.extension name <> ".jsonl" then []
            else match In_channel.with_open_bin (Filename.concat folder name) In_channel.input_all with text -> fst (Work.Sheet.read ~of_json text) | exception Sys_error _ -> [])
          (List.sort String.compare (Array.to_list names)))

let append ~folder (event : event) =
  let path = Filename.concat folder (Chat.Ulid.to_string event.request ^ ".jsonl") in
  let known = match In_channel.with_open_bin path In_channel.input_all with text -> fst (Work.Sheet.read ~of_json text) | exception Sys_error _ -> [] in
  match
    (try Unix.mkdir folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
    Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel (Work.Sheet.write ~to_json ~compare (event :: known)))
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, report, _)) -> Error (`Access (Unwritable { path; report }))

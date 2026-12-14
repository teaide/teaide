open Jsonkit.Primitives

type change =
  | Requested of { person : string; capability : string; reason : string } [@name "requested"]
  | Allowed of { by : string } [@name "allowed"]
  | Denied of { by : string; note : string } [@name "denied"]
[@@deriving json] [@@compact_variants]

type event = { id : Chat.Ulid.t; request : Chat.Ulid.t; stamp : Chat.Stamp.t; change : change }

(** An event as a line of its sheet holds it. *)
type line = { id : Chat.Ulid.t; request : Chat.Ulid.t; time : int; count : int; change : change } [@@deriving json]

type state = Waiting | Granted of { by : string } | Refused of { by : string; note : string }
type request = { id : Chat.Ulid.t; person : string; capability : string; reason : string; asked : Chat.Stamp.t; state : state }
type error = Unreadable of Derived.fault | Unwritable of { path : string; report : string }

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

let to_json ({ id; request; stamp; change } : event) =
  (line_to_json { id; request; time = stamp.time; count = stamp.count; change } :> Yojson.Safe.t)

let of_json json =
  Result.bind
    (Result.map_error (fun (`Derived fault) -> `Access (Unreadable fault)) (Derived.read line_of_json json))
    (fun { id; request; time; count; change } ->
      Option.fold
        ~none:(Error (`Access (Unreadable Misshapen)))
        ~some:(fun stamp -> Ok ({ id; request; stamp; change } : event))
        (Chat.Stamp.make ~time ~count))

let sheet path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ -> []
  | text ->
      let today = Option.value ~default:text (Older.lines of_json ~convert:(fun json -> Older.value Older.access_event json) text) in
      fst (Work.Sheet.read ~of_json today)

let read ~folder =
  requests
    (match Sys.readdir folder with
    | exception Sys_error _ -> []
    | names ->
        List.concat_map (fun name -> sheet (Filename.concat folder name))
          (List.sort String.compare (List.filter (fun name -> Filename.extension name = ".jsonl") (Array.to_list names))))

let append ~folder (event : event) =
  let path = Filename.concat folder (Chat.Ulid.to_string event.request ^ ".jsonl") in
  let known = sheet path in
  match
    (try Unix.mkdir folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
    Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel (Work.Sheet.write ~to_json ~compare (event :: known)))
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, report, _)) -> Error (`Access (Unwritable { path; report }))

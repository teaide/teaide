open Jsonkit.Primitives

type chat = { project : string; session : Protocol.session_ref } [@@deriving json]
type message = { text : string; attachments : Protocol.chat_attachment list }
type held = { message : message; said : string option; groom_with : Protocol.configured_model option }
type queued = { by : Protocol.steerer; message : message }

type entry =
  | Checked_out of { chat : chat; path : string } [@name "checked_out"]
  | Filed of { chat : chat; filing : Protocol.chat_filing } [@name "filed"]
  | Made of Ownership.made [@name "made"]
  | Retired of { path : string } [@name "retired"]
  | Held of { chat : chat; text : string; attachments : Protocol.chat_attachment list [@default []]; said : string option [@option] [@drop_default]; groom_with : Protocol.configured_model option [@option] [@drop_default] } [@name "held"]
  | Released of { chat : chat } [@name "released"]
  | Queued of { chat : chat; by : Protocol.steerer; text : string; attachments : Protocol.chat_attachment list [@default []] } [@name "queued"]
  | Unqueued of { chat : chat } [@name "unqueued"]
  | Deleted of { chat : chat } [@name "deleted"]
[@@deriving json] [@@compact_variants]

type t = entry list
type error = Unwritable of { path : string; report : string }
type presence = Present | Gone

let empty = []
let add t entry = entry :: t
let journal home = List.fold_left Filename.concat home [ "chats"; "places.jsonl" ]

let chats_in t ~at =
  snd
    (List.fold_left
       (fun (seen, inside) entry ->
         match entry with
         | Checked_out { chat; path } when not (List.mem chat seen) -> (chat :: seen, match at path with true -> chat :: inside | false -> inside)
         | Checked_out _ | Filed _ | Made _ | Retired _ | Held _ | Released _ | Queued _ | Unqueued _ | Deleted _ -> (seen, inside))
       ([], []) t)

let read ~home =
  let path = journal home and entry json = Derived.read entry_of_json json in
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ -> []
  | text ->
      List.fold_left
        (fun t line -> match Yojson.Safe.from_string line with json -> Result.fold ~ok:(add t) ~error:(fun (`Derived _) -> t) (entry json) | exception Yojson.Json_error _ -> t)
        []
        (String.split_on_char '\n' (Older.journal ~path entry ~convert:(Older.value Older.place) text))

let append ~home entry =
  let path = journal home in
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      try Sys.mkdir dir 0o700 with Sys_error _ when Sys.file_exists dir -> ())
  in
  match
    made (Filename.dirname path);
    Out_channel.with_open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o600 path (fun channel ->
        Out_channel.output_string channel (Yojson.Basic.to_string (entry_to_json entry) ^ "\n"))
  with
  | () -> Ok ()
  | exception Sys_error report -> Error (`Places (Unwritable { path; report }))

let checkout t chat = List.find_map (function Checked_out found when found.chat = chat -> Some found.path | _ -> None) t
let runs_in t chat ~standing listed =
  let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
  Option.value ~default:standing
    (Option.bind (checkout t chat) (fun path -> List.find_opt (fun (listed : Checkout.t) -> real listed.path = real path) listed))

let filing t chat = List.find_map (function Filed found when found.chat = chat -> Some found.filing | _ -> None) t

let presence t chat =
  let same (gone : chat) =
    match chat.session with Thread_session _ -> gone.session = chat.session | Goal_session _ -> gone = chat
  in
  Option.fold ~none:Present ~some:(fun _ -> Gone) (List.find_opt (function Deleted { chat = gone } -> same gone | _ -> false) t)

let owner t path =
  Option.value ~default:Ownership.Persons
    (List.find_map
       (function
         | Retired gone when gone.path = path -> Some Ownership.Persons
         | Made made when made.path = path -> Some (Ownership.Made_for made)
         | Checked_out _ | Filed _ | Made _ | Retired _ | Held _ | Released _ | Queued _ | Unqueued _ | Deleted _ -> None)
       t)

let held t chat =
  Option.join
    (List.find_map
       (function
         | Held { chat = held; text; attachments; said; groom_with } when held = chat -> Some (Some { message = { text; attachments }; said; groom_with })
         | Released sent when sent.chat = chat -> Some None
         | _ -> None)
       t)

let waiting t ~project =
  List.filter_map
    (fun chat ->
      match (presence t chat, filing t chat, held t chat) with
      | Present, Some (Filing_kept | Filing_arrived _), Some message -> Some (chat, message)
      | (Present | Gone), (Some (Filing_left _ | Filing_kept | Filing_arrived _) | None), _ -> None)
    (List.sort_uniq compare (List.filter_map (function Held { chat; _ } when chat.project = project -> Some chat | _ -> None) t))

let unsent t chat =
  List.drop
    (List.length (List.filter (function Unqueued sent -> sent.chat = chat | _ -> false) t))
    (List.rev (List.filter_map (function Queued { chat = waits; by; text; attachments } when waits = chat -> Some { by; message = { text; attachments } } | _ -> None) t))

let queued t ~project =
  List.concat_map
    (fun chat ->
      match (presence t chat, filing t chat, held t chat) with
      | Present, Some (Filing_kept | Filing_arrived _), None -> List.map (fun queued -> (chat, queued)) (unsent t chat)
      | (Present | Gone), (Some (Filing_left _ | Filing_kept | Filing_arrived _) | None), _ -> [])
    (List.sort_uniq compare (List.filter_map (function Queued { chat; _ } when chat.project = project -> Some chat | _ -> None) t))

let moved t chat ~into arrived held waited =
  let there = { chat with project = into } and left = unsent t chat in
  Option.fold ~none:[] ~some:(fun { message = { text; attachments }; said; groom_with } -> [ Held { chat = there; text; attachments; said; groom_with } ]) held
  @ List.map (fun _ -> Unqueued { chat }) left
  @ List.map (fun { by; message = { text; attachments } } -> Queued { chat = there; by; text; attachments }) (left @ waited)
  @ [ Filed { chat = there; filing = arrived }; Filed { chat; filing = Filing_left { into } } ]

let returnable t chat =
  match filing t chat with
  | Some (Filing_arrived { from; from_kind = General_project; by = Moved_by_model }) -> Some from
  | Some (Filing_arrived _ | Filing_kept | Filing_left _) | None -> None

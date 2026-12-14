type chat = { project : string; session : Protocol.session_ref }
type message = { text : string; attachments : Protocol.chat_attachment list }

type entry =
  | Checked_out of { chat : chat; path : string }
  | Filed of { chat : chat; filing : Protocol.chat_filing }
  | Made of Ownership.made
  | Retired of { path : string }
  | Held of { chat : chat; message : message }
  | Released of { chat : chat }

type t = entry list
type error = Unwritable of { path : string; report : string }

let empty = []
let add t entry = entry :: t
let journal home = List.fold_left Filename.concat home [ "chats"; "places.jsonl" ]

let entry_to_json entry =
  let chat_json { project; session } = `Assoc [ ("project", `String project); ("session", Protocol.session_ref_to_json session) ] in
  match entry with
  | Checked_out { chat; path } -> `Assoc [ ("tag", `String "checked_out"); ("chat", chat_json chat); ("path", `String path) ]
  | Filed { chat; filing } -> `Assoc [ ("tag", `String "filed"); ("chat", chat_json chat); ("filing", Protocol.chat_filing_to_json filing) ]
  | Made made -> `Assoc [ ("tag", `String "made"); ("made", (Ownership.made_to_json made :> Yojson.Safe.t)) ]
  | Retired { path } -> `Assoc [ ("tag", `String "retired"); ("path", `String path) ]
  | Held { chat; message } ->
      `Assoc
        [
          ("tag", `String "held");
          ("chat", chat_json chat);
          ("text", `String message.text);
          ("attachments", `List (List.map Protocol.chat_attachment_to_json message.attachments));
        ]
  | Released { chat } -> `Assoc [ ("tag", `String "released"); ("chat", chat_json chat) ]

let entry_of_json json =
  let open Yojson.Safe.Util in
  let text key json = match member key json with `String value -> Some value | _ -> None in
  let chat () =
    let given = member "chat" json in
    Option.bind (text "project" given) (fun project ->
        Option.map (fun session -> { project; session }) (Result.to_option (Protocol.session_ref_parsed (member "session" given))))
  in
  match json with
  | `Assoc _ -> (
      match text "tag" json with
      | Some "checked_out" -> Option.bind (chat ()) (fun chat -> Option.map (fun path -> Checked_out { chat; path }) (text "path" json))
      | Some "filed" ->
          Option.bind (chat ()) (fun chat -> Option.map (fun filing -> Filed { chat; filing }) (Result.to_option (Protocol.chat_filing_parsed (member "filing" json))))
      | Some "made" -> Option.map (fun made -> Made made) (Result.to_option (Derived.read Ownership.made_of_json (member "made" json)))
      | Some "retired" -> Option.map (fun path -> Retired { path }) (text "path" json)
      | Some "held" ->
          let attachments =
            List.filter_map
              (fun item -> Result.to_option (Protocol.chat_attachment_parsed item))
              (match member "attachments" json with `List items -> items | _ -> [])
          in
          Option.bind (chat ()) (fun chat -> Option.map (fun text -> Held { chat; message = { text; attachments } }) (text "text" json))
      | Some "released" -> Option.map (fun chat -> Released { chat }) (chat ())
      | Some _ | None -> None)
  | _ -> None

let chats_in t ~at =
  snd
    (List.fold_left
       (fun (seen, inside) entry ->
         match entry with
         | Checked_out { chat; path } when not (List.mem chat seen) -> (chat :: seen, match at path with true -> chat :: inside | false -> inside)
         | Checked_out _ | Filed _ | Made _ | Retired _ | Held _ | Released _ -> (seen, inside))
       ([], []) t)

let read ~home =
  match In_channel.with_open_bin (journal home) In_channel.input_all with
  | exception Sys_error _ -> []
  | text ->
      List.fold_left
        (fun t line -> match Yojson.Safe.from_string line with json -> Option.fold ~none:t ~some:(add t) (entry_of_json json) | exception Yojson.Json_error _ -> t)
        [] (String.split_on_char '\n' text)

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
        Out_channel.output_string channel (Yojson.Safe.to_string (entry_to_json entry) ^ "\n"))
  with
  | () -> Ok ()
  | exception Sys_error report -> Error (`Places (Unwritable { path; report }))

let checkout t chat = List.find_map (function Checked_out found when found.chat = chat -> Some found.path | _ -> None) t
let runs_in t chat ~standing listed =
  let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
  Option.value ~default:standing
    (Option.bind (checkout t chat) (fun path -> List.find_opt (fun (listed : Checkout.t) -> real listed.path = real path) listed))

let filing t chat = List.find_map (function Filed found when found.chat = chat -> Some found.filing | _ -> None) t

let owner t path =
  Option.value ~default:Ownership.Persons
    (List.find_map
       (function
         | Retired gone when gone.path = path -> Some Ownership.Persons
         | Made made when made.path = path -> Some (Ownership.Made_for made)
         | Checked_out _ | Filed _ | Made _ | Retired _ | Held _ | Released _ -> None)
       t)

let held t chat =
  Option.join (List.find_map (function Held found when found.chat = chat -> Some (Some found.message) | Released sent when sent.chat = chat -> Some None | _ -> None) t)

let waiting t ~project =
  List.filter_map
    (fun chat ->
      match (filing t chat, held t chat) with
      | Some (Filing_kept | Filing_arrived _), Some message -> Some (chat, message)
      | Some (Filing_left _ | Filing_kept | Filing_arrived _), _ | None, _ -> None)
    (List.sort_uniq compare (List.filter_map (function Held { chat; _ } when chat.project = project -> Some chat | _ -> None) t))

let moved chat ~into arrived held =
  let there = { chat with project = into } in
  Option.fold ~none:[] ~some:(fun message -> [ Held { chat = there; message } ]) held
  @ [ Filed { chat = there; filing = arrived }; Filed { chat; filing = Filing_left { into } } ]

let returnable t chat =
  match filing t chat with
  | Some (Filing_arrived { from; from_kind = General_project; by = Moved_by_model }) -> Some from
  | Some (Filing_arrived _ | Filing_kept | Filing_left _) | None -> None

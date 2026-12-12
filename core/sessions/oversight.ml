type chat = Reviews_each | Trusts_chat
type person = Asks | Trusts_all
type error = Unwritable of { path : string; report : string }

let key = "edits_trust"
let file ~config = Filename.concat config "agents.json"

let of_events session events =
  List.fold_left
    (fun chosen (event : Protocol.event) ->
      match event.body with
      | Chat_edits_chosen { session = said; choice = Edits_review_each } when said = session -> Some Reviews_each
      | Chat_edits_chosen { session = said; choice = Edits_trust_chat } when said = session -> Some Trusts_chat
      | _ -> chosen)
    None events

let person ~config =
  match Yojson.Safe.from_file (file ~config) with
  | exception (Sys_error _ | Yojson.Json_error _) -> Asks
  | `Assoc fields -> ( match List.assoc_opt key fields with Some (`String "all_chats") -> Trusts_all | Some _ | None -> Asks)
  | _ -> Asks

let trust_all ~config =
  let path = file ~config in
  let refused report = Error (`Oversight (Unwritable { path; report })) in
  let rec made dir =
    if not (Sys.file_exists dir) then (
      made (Filename.dirname dir);
      try Sys.mkdir dir 0o700 with Sys_error _ when Sys.file_exists dir -> ())
  in
  match if Sys.file_exists path then Yojson.Safe.from_file path else `Assoc [] with
  | exception Sys_error report -> refused report
  | exception Yojson.Json_error report -> refused report
  | `Assoc fields -> (
      match
        made config;
        Out_channel.with_open_bin (path ^ ".part") (fun channel ->
            Out_channel.output_string channel (Yojson.Safe.pretty_to_string (`Assoc (List.remove_assoc key fields @ [ (key, `String "all_chats") ]))));
        Sys.rename (path ^ ".part") path
      with
      | () -> Ok ()
      | exception Sys_error report -> refused report)
  | _ -> refused "not a JSON object"

let review (edits : Settings.edits) chat person : Protocol.edits_review =
  match (edits, chat, person) with
  | Ask_before_changes, _, _ -> Edits_file_by_file
  | Autonomous, Some Reviews_each, _ -> Edits_file_by_file
  | Autonomous, Some Trusts_chat, _ -> Edits_trusted_chat
  | Autonomous, None, Trusts_all -> Edits_trusted_all
  | Autonomous, None, Asks -> Edits_asked

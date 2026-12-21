(** What one case of a variant carried, and where. *)
type carried =
  | Bare
  | Under of string * Schema.ty  (** One value, under this key beside ["tag"]. *)
  | Fields of Schema.field list  (** Its fields, beside ["tag"]. *)

type known = Known_record of Schema.field list | Known_variant of (string * carried) list

let known =
  let field name ty : Schema.field = { name; ty } in
  let author = field "author" (Variant "chats.author") in
  let stamped change = [ author; field "change" (Schema.Variant change) ] in
  let layer = Schema.Record "layers.layer" in
  let own =
    [
      ("chats.event", Known_record (stamped "chats.change"));
      ("chats.author", Known_variant [ ("person", Fields []); ("assistant", Fields []) ]);
      ( "chats.change",
        Known_variant
          [
            ("said", Fields [ field "context" (List (Record "context_item")) ]);
            ("answered", Fields []);
            ("unanswered", Fields [ field "fault" (Variant "question_fault") ]);
            ("moved", Fields [ field "kind" (Variant "project_kind"); field "by" (Variant "chat_mover") ]);
            ("acted", Fields [ field "action" (Variant "chat_action") ]);
            ("forked", Fields []);
            ("titled", Fields []);
            ("pinned", Bare);
            ("unpinned", Bare);
            ("archived", Bare);
            ("restored", Bare);
            ("shared", Bare);
            ("unshared", Bare);
            ("deleted", Bare);
            ("hidden", Bare);
            ("placed", Fields []);
            ("linked", Fields []);
            ("bound", Fields []);
          ] );
      ("work.event", Known_record (stamped "work.change"));
      ( "work.change",
        Known_variant
          [
            ("created", Under ("kind", String));
            ("set", Under ("field", Variant "work.field"));
            ("linked", Fields [ field "relation" (Variant "work.relation"); field "target" (Variant "work.target") ]);
            ("commented", Under ("text", String));
            ("imported", Under ("origin", Json));
          ] );
      ( "work.field",
        Known_variant
          [
            ("title", Under ("value", String));
            ("body", Under ("value", String));
            ("status", Fields []);
            ("assignee", Under ("value", Option String));
            ("labels", Under ("value", List String));
            ("columns", Under ("value", List String));
            ("card", Fields []);
          ] );
      ("work.relation", Known_variant [ ("named", Under ("name", String)) ]);
      ("work.target", Known_variant [ ("native", Under ("id", String)); ("foreign", Under ("origin", Json)) ]);
      ("access.event", Known_record [ field "change" (Variant "access.change") ]);
      ("access.change", Known_variant [ ("requested", Fields []); ("allowed", Fields []); ("denied", Fields []) ]);
      ("places.chat", Known_record [ field "session" (Variant "session_ref") ]);
      ("places.made", Known_record [ field "chat" (Variant "session_ref") ]);
      ( "places.entry",
        let chat = field "chat" (Record "places.chat") in
        Known_variant
          [
            ("checked_out", Fields [ chat ]);
            ("filed", Fields [ chat; field "filing" (Variant "chat_filing") ]);
            ("made", Under ("made", Record "places.made"));
            ("retired", Fields []);
            ("held", Fields [ chat; field "attachments" (List (Record "chat_attachment")) ]);
            ("released", Fields [ chat ]);
            ("deleted", Fields [ chat ]);
          ] );
      ("layers.stack", Known_record [ field "starter" layer; field "layers" (List layer); field "helpers" (List layer) ]);
      ("layers.layer", Known_record [ field "scope" (Variant "layer_scope") ]);
      ("layout.arrangements", Known_record [ field "forms" (List (Record "layout.form")); field "devices" (List (Record "layout.device")) ]);
      ("layout.form", Known_record [ field "form" (Variant "device_form"); field "sheets" (List (Record "layout_sheet")) ]);
      ("layout.device", Known_record [ field "documents" (Record "tab_documents") ]);
      ("projects.listing", Known_record [ field "project" (Record "chat_project"); field "chats" (List (Record "chat_row")) ]);
      ("model.settings", Known_record [ field "profiles" (List (Variant "configured_model")) ]);
    ]
  in
  let carried : Schema.carried -> carried = function Bare -> Bare | Value ty -> Under ("value", ty) | Fields (first, rest) -> Fields (first :: rest) in
  let table = Hashtbl.create 512 in
  List.iter (fun (name, known) -> Hashtbl.replace table name known) own;
  List.iter (fun (record : Schema.record) -> Hashtbl.replace table record.name (Known_record record.fields)) Schema.protocol.records;
  List.iter
    (fun (variant : Schema.variant) ->
      Hashtbl.replace table variant.name (Known_variant (List.map (fun (case : Schema.case) -> (case.tag, carried case.carries)) variant.cases)))
    Schema.protocol.variants;
  table

let chat_event = Schema.Record "chats.event"
let work_event = Schema.Record "work.event"
let access_event = Schema.Record "access.event"
let place = Schema.Variant "places.entry"
let stack = Schema.Record "layers.stack"
let arrangements = Schema.Record "layout.arrangements"
let listing = Schema.Record "projects.listing"
let model_settings = Schema.Record "model.settings"

let rec walked variant (ty : Schema.ty) (json : Yojson.Safe.t) : Yojson.Safe.t =
  match (ty, json) with
  | Option inner, _ -> walked variant inner json
  | List inner, `List items -> `List (List.map (walked variant inner) items)
  | (Record name | Variant name), _ -> (
      match (Hashtbl.find_opt known name, json) with
      | Some (Known_record fields), `Assoc members -> `Assoc (inside variant fields members)
      | Some (Known_variant cases), _ -> variant cases json
      | Some (Known_record _), _ | None, _ -> json)
  | (String | Int | Float | Id _ | Json | List _), _ -> json

and inside variant fields members =
  List.map
    (fun (key, value) ->
      (key, Option.fold ~none:value ~some:(fun (field : Schema.field) -> walked variant field.ty value) (List.find_opt (fun (field : Schema.field) -> field.name = key) fields)))
    members

let rec today cases (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Assoc members ->
      let carried tag = function
        | Bare -> `String tag
        | Under (key, ty) -> `List [ `String tag; walked today ty (Option.value ~default:`Null (List.assoc_opt key members)) ]
        | Fields fields -> `List [ `String tag; `Assoc (inside today fields (List.remove_assoc "tag" members)) ]
      in
      Option.value ~default:json
        (match List.assoc_opt "tag" members with
        | Some (`String tag) -> Option.map (carried tag) (List.assoc_opt tag cases)
        | Some _ | None -> None)
  | `List [ (`String tag as constructor); payload ] ->
      Option.fold ~none:json
        ~some:(function
          | Bare -> json
          | Under (_, ty) -> `List [ constructor; walked today ty payload ]
          | Fields fields -> (
              match payload with
              | `Assoc members -> `List [ constructor; `Assoc (inside today fields members) ]
              | _ -> json))
        (List.assoc_opt tag cases)
  | _ -> json

let rec earlier cases (json : Yojson.Safe.t) : Yojson.Safe.t =
  let tagged tag members = `Assoc (("tag", `String tag) :: members) in
  match json with
  | `String tag when List.mem_assoc tag cases -> tagged tag []
  | `List [ `String tag; payload ] ->
      Option.fold ~none:json
        ~some:(fun carried ->
          match (carried, payload) with
          | Under (key, ty), _ -> tagged tag [ (key, walked earlier ty payload) ]
          | Fields fields, `Assoc members -> tagged tag (inside earlier fields members)
          | (Bare | Fields _), _ -> json)
        (List.assoc_opt tag cases)
  | _ -> json

let value format json = walked today format json
let each format = function `Assoc members -> `Assoc (List.map (fun (key, member) -> (key, value format member)) members) | json -> json
let before format json = walked earlier format json

let told variant (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Assoc members ->
      let fields =
        Option.fold ~none:[]
          ~some:(fun (message : Schema.message) -> message.fields)
          (List.find_opt (fun (message : Schema.message) -> List.assoc_opt "kind" members = Some (`String message.kind)) Schema.protocol.events)
      in
      `Assoc
        (List.map
           (function
             | "payload", `Assoc payload -> ("payload", `Assoc (inside variant fields payload))
             | member -> member)
           members)
  | _ -> json

let event json = told today json
let event_before json = told earlier json

type 'a found = Current of 'a | Converted of { value : 'a; json : Yojson.Safe.t }

let read reader ~convert json =
  match reader json with
  | Ok value -> Ok (Current value)
  | Error refusal ->
      let json = convert json in
      Result.fold ~ok:(fun value -> Ok (Converted { value; json })) ~error:(fun _ -> Error refusal) (reader json)

let seen ~convert json =
  let today = convert json in
  match Yojson.Safe.equal today json with true -> Current json | false -> Converted { value = today; json = today }

let found = function Current value | Converted { value; json = _ } -> value

let replace ~path ~was text =
  let kept = path ^ ".before-variants" and fresh = path ^ ".part" in
  let written file mode text =
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] mode file (fun channel -> Out_channel.output_string channel text)
  in
  match
    let mode = (Unix.stat path).st_perm in
    written fresh mode text;
    match String.equal (In_channel.with_open_bin path In_channel.input_all) was with
    | false -> Sys.remove fresh
    | true ->
        if not (Sys.file_exists kept) then (
          written (kept ^ ".part") mode was;
          Sys.rename (kept ^ ".part") kept);
        Sys.rename fresh path
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error (`Older report)

let lines reader ~convert text =
  let tagged =
    let mark = "\"tag\"" in
    let size = String.length mark in
    let rec from at =
      Option.bind (String.index_from_opt text at '"') (fun at ->
          match at + size <= String.length text && String.equal (String.sub text at size) mark with
          | true -> Some at
          | false -> from (at + 1))
    in
    from 0
  in
  let converted line =
    match Yojson.Safe.from_string line with
    | exception Yojson.Json_error _ -> None
    | json -> ( match read reader ~convert json with Ok (Converted { json; value = _ }) -> Some (Yojson.Safe.to_string json) | Ok (Current _) | Error _ -> None)
  in
  Option.bind tagged (fun _ ->
      let read = List.map (fun line -> (line, converted line)) (String.split_on_char '\n' text) in
      Option.map
        (fun _ -> String.concat "\n" (List.map (fun (line, converted) -> Option.value ~default:line converted) read))
        (List.find_map snd read))

let replaced ~path ~was text =
  Result.iter_error (fun (`Older report) -> prerr_endline ("teaide: " ^ path ^ " stays as it was before: " ^ report)) (replace ~path ~was text)

let journal ~path reader ~convert text =
  Option.fold ~none:text
    ~some:(fun converted ->
      replaced ~path ~was:text converted;
      converted)
    (lines reader ~convert text)

let document ~printed ~path ~was found =
  match found with
  | Current value -> value
  | Converted { value; json } ->
      replaced ~path ~was (match printed with `On_a_line -> Yojson.Safe.to_string json | `Indented -> Yojson.Safe.pretty_to_string json ^ "\n");
      value

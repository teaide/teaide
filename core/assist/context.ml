open Jsonkit.Primitives

module Wire = struct
  module Line = struct
    type t = Line of int

    let of_json json =
      let number = match json with `Int number -> Some number | `String text -> int_of_string_opt (String.trim text) | _ -> None in
      match number with Some number when number >= 1 -> Line number | _ -> Jsonkit.of_json_error ~json "expected a positive line number"
  end

  module Read = struct
    open Derived.Lenient

    type t = {
      kind : Derived.Words.t option; [@option]
      path : Derived.Words.t option; [@option]
      first : Line.t option; [@option]
      last : Line.t option; [@option]
      line : Line.t option; [@option]
      text : string option; [@option]
      name : Derived.Words.t option; [@option]
      terminal : Derived.Words.t option; [@option]
      hash : Derived.Words.t option; [@option]
      message : Derived.Words.t option; [@option]
      url : Derived.Words.t option; [@option]
      integration : Derived.Words.t option; [@option]
      tool : Derived.Words.t option; [@option]
      arguments : Derived.Foreign.t; [@default Derived.Foreign.of_json (Derived.Empty.to_json Derived.Empty.Empty)]
      goal : Derived.Words.t option; [@option]
      conversation : Derived.Words.t option; [@option]
      file : Derived.Words.t option; [@option]
      media : Derived.Words.t option; [@option]
      item : Protocol.waiting_item option; [@option]
    }
    [@@deriving of_json]

    type screen = { scrollback : string list option; [@option] lines : string list option [@option] } [@@deriving of_json]
  end

  type terminal = { id : string; scrollback : int } [@@deriving to_json]
  type commit = { hash : string } [@@deriving to_json]
  type diff = { path : string } [@@deriving to_json]

  type error = {
    code : string;
    cause : string;
    index : int;
    url : string option; [@option] [@drop_default]
    path : string option; [@option] [@drop_default]
    lines : int option; [@option] [@drop_default]
    integration : string option; [@option] [@drop_default]
    tool : string option; [@option] [@drop_default]
    report : string option; [@option] [@drop_default]
    goal : string option; [@option] [@drop_default]
    conversation : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]
end

(** A context item's kind, as a client names it; [folder], [range], [result] and [thread] name four kinds a second way. *)
module Kind = struct
  type t =
    | File [@name "file"]
    | Folder [@name "folder"]
    | Lines [@name "lines"]
    | Range [@name "range"]
    | Selection [@name "selection"]
    | Symbol [@name "symbol"]
    | Terminal [@name "terminal"]
    | Output [@name "output"]
    | Commit [@name "commit"]
    | Diff [@name "diff"]
    | Problem [@name "problem"]
    | Url [@name "url"]
    | Tool_result [@name "result"]
    | Tool [@name "tool"]
    | Goal [@name "goal"]
    | Conversation [@name "conversation"]
    | Thread [@name "thread"]
    | Attachment [@name "attachment"]
  [@@deriving json] [@@compact_variants]
end

type item =
  | File of { path : string }
  | Lines of { path : string; first : int; last : int }
  | Selection of { path : string; first : int; last : int; text : string }
  | Symbol of { name : string; path : string; line : int }
  | Terminal of { terminal : string }
  | Output of { terminal : string; text : string }
  | Commit of { hash : string }
  | Diff of { path : string }
  | Problem of { path : string; line : int; message : string }
  | Url of { url : Capability.Url.t }
  | Tool of { integration : string; tool : string; arguments : Yojson.Safe.t }
  | Goal of { goal : Protocol.goal_id }
  | Conversation of { conversation : Protocol.conversation_id }
  | Attachment of { file : string; name : string; media : string; item : Protocol.waiting_item option }

type error =
  | Malformed of { index : int; report : string }
  | Outside of { index : int; path : string }
  | Unreadable of { index : int; path : string }
  | Beyond of { index : int; path : string; lines : int }
  | Refused of { index : int; integration : string; tool : string; report : string }
  | Changes of { index : int; integration : string; tool : string }
  | Unfetched of { index : int; url : string; report : string }
  | Unknown_goal of { index : int; goal : string }
  | Unknown_conversation of { index : int; conversation : string }

type resolved = { item : item; text : string; fit : Protocol.fit }

let item_cap = 12_000
let total_cap = 48_000

let parse json =
  let one index item =
    let ( let* ) = Result.bind in
    let malformed report = Error (`Context (Malformed { index; report })) in
    let given key value = Option.to_result ~none:(`Context (Malformed { index; report = "missing " ^ key })) value in
    let words key value = Result.map (fun (text : Derived.Words.t) -> (text :> string)) (given key value) in
    let number key value = Result.map (fun (Wire.Line.Line number) -> number) (given key value) in
    let* fields = Result.map_error (fun _ -> `Context (Malformed { index; report = "missing kind" })) (Derived.read Wire.Read.of_json item) in
    let path () =
      let* written = words "path" fields.path in
      let trimmed = String.trim written in
      let relative = match String.starts_with ~prefix:"./" trimmed with true -> String.sub trimmed 2 (String.length trimmed - 2) | false -> trimmed in
      match (Filename.is_relative relative, List.mem ".." (String.split_on_char '/' relative)) with
      | true, false -> Ok relative
      | false, _ | _, true -> Error (`Context (Outside { index; path = written }))
    in
    let span () =
      let* first = number "first" fields.first in
      let* last = number "last" fields.last in
      match compare first last with 1 -> malformed "first comes after last" | _ -> Ok (first, last)
    in
    let selection () = given "text" (Option.bind fields.text (fun text -> Option.map (fun _ -> text) (Derived.Words.of_string text))) in
    let* kind = words "kind" fields.kind in
    match Derived.Word.read Kind.of_json kind with
    | Some (File | Folder) -> Result.map (fun path -> File { path }) (path ())
    | Some (Lines | Range) ->
        let* path = path () in
        let* first, last = span () in
        Ok (Lines { path; first; last })
    | Some Selection ->
        let* path = path () in
        let* first, last = span () in
        let* text = selection () in
        Ok (Selection { path; first; last; text })
    | Some Symbol ->
        let* name = words "name" fields.name in
        let* path = path () in
        let* line = number "line" fields.line in
        Ok (Symbol { name; path; line })
    | Some Terminal -> Result.map (fun terminal -> Terminal { terminal }) (words "terminal" fields.terminal)
    | Some Output ->
        let* terminal = words "terminal" fields.terminal in
        let* text = selection () in
        Ok (Output { terminal; text })
    | Some Commit -> Result.map (fun hash -> Commit { hash = String.trim hash }) (words "hash" fields.hash)
    | Some Diff -> Result.map (fun path -> Diff { path }) (path ())
    | Some Problem ->
        let* path = path () in
        let* line = number "line" fields.line in
        let* message = words "message" fields.message in
        Ok (Problem { path; line; message })
    | Some Url ->
        let* url = words "url" fields.url in
        Option.fold ~none:(malformed "a URL starts with http:// or https://") ~some:(fun url -> Ok (Url { url })) (Capability.Url.of_string url)
    | Some (Tool_result | Tool) ->
        let* integration = words "integration" fields.integration in
        let* tool = words "tool" fields.tool in
        Ok (Tool { integration; tool; arguments = Derived.Foreign.given fields.arguments })
    | Some Goal -> Result.map (fun goal -> Goal { goal = Protocol.Goal_id (String.trim goal) }) (words "goal" fields.goal)
    | Some (Conversation | Thread) ->
        Result.map
          (fun conversation -> Conversation { conversation = Protocol.Conversation_id (String.trim conversation) })
          (words "conversation" fields.conversation)
    | Some Attachment ->
        let* file = words "file" fields.file in
        let* name = words "name" fields.name in
        let* media = words "media" fields.media in
        Ok (Attachment { file; name; media; item = fields.item })
    | None -> malformed ("unknown kind " ^ kind)
  in
  let listed =
    match json with
    | `Null -> Ok []
    | `List items -> Ok items
    | `String text when String.trim text = "" -> Ok []
    | `String text -> (
        match Yojson.Safe.from_string text with
        | exception Yojson.Json_error report -> Error (`Context (Malformed { index = 0; report }))
        | `List items -> Ok items
        | _ -> Error (`Context (Malformed { index = 0; report = "context is a list of items" })))
    | _ -> Error (`Context (Malformed { index = 0; report = "context is a list of items" }))
  in
  Result.bind listed (fun items ->
      Result.map List.rev
        (List.fold_left
           (fun parsed (index, item) -> Result.bind parsed (fun done_ -> Result.map (fun item -> item :: done_) (one index item)))
           (Ok [])
           (List.mapi (fun index item -> (index, item)) items)))

let capped raw =
  List.rev
    (snd
       (List.fold_left
          (fun (room, done_) (item, whole) ->
            let text, fit = Clip.cut ~room:(min item_cap room) whole in
            (room - String.length text, { item; text; fit } :: done_))
          (total_cap, []) raw))

let resolve ~project ~hub ~recall log items =
  let file path =
    let real path = match Unix.realpath path with found -> Some found | exception Unix.Unix_error _ -> None in
    Option.bind (real (Filename.concat project path)) (fun found ->
        Option.bind (real project) (fun root ->
            match String.starts_with ~prefix:(Filename.concat root "") found with
            | false -> None
            | true -> ( match In_channel.with_open_bin found In_channel.input_all with exception Sys_error _ -> None | text -> Some text)))
  in
  let slice index path first last =
    Option.fold
      ~none:(Error (`Context (Unreadable { index; path })))
      ~some:(fun text ->
        let lines = String.split_on_char '\n' text in
        match List.length lines with
        | count when first > count -> Error (`Context (Beyond { index; path; lines = count }))
        | _ -> Ok (String.concat "\n" (List.filteri (fun at _ -> at + 1 >= first && at + 1 <= last) lines)))
      (file path)
  in
  let called index integration tool arguments =
    match Integration.Hub.tool hub ~integration ~tool with
    | Error (`Hub _) -> Lwt.return (Error (`Context (Refused { index; integration; tool; report = "no such tool" })))
    | Ok { tool = { access = Changes; _ }; _ } -> Lwt.return (Error (`Context (Changes { index; integration; tool })))
    | Ok { tool = { access = Reads; _ }; _ } ->
        Lwt.map
          (Result.map_error (fun error ->
               `Context (Refused { index; integration; tool; report = Yojson.Basic.to_string (Integration.Hub.error_to_json error) })))
          (Integration.Hub.call hub ~integration ~tool arguments)
  in
  let read index item =
    match item with
    | File { path } -> (
        match Sys.is_directory (Filename.concat project path) with
        | exception Sys_error _ -> Lwt.return (Error (`Context (Unreadable { index; path })))
        | true ->
            let names = Sys.readdir (Filename.concat project path) in
            Array.sort compare names;
            Lwt.return (Ok (String.concat "\n" (Array.to_list names)))
        | false -> Lwt.return (Option.to_result ~none:(`Context (Unreadable { index; path })) (file path)))
    | Lines { path; first; last } -> Lwt.return (slice index path first last)
    | Selection { text; _ } | Output { text; _ } -> Lwt.return (Ok text)
    | Symbol { path; line; _ } -> Lwt.return (slice index path line (line + 39))
    | Problem { path; line; message } -> Lwt.return (Result.map (fun around -> message ^ "\n\n" ^ around) (slice index path (max 1 (line - 3)) (line + 3)))
    | Terminal { terminal } ->
        Lwt.map
          (Result.map (fun screen ->
               match Derived.read Wire.Read.screen_of_json screen with
               | Error _ -> ""
               | Ok { scrollback; lines } -> String.trim (String.concat "\n" (Option.value ~default:[] scrollback @ Option.value ~default:[] lines))))
          (called index "terminal" "pty_screen" (Wire.terminal_to_json { id = terminal; scrollback = 200 } :> Yojson.Safe.t))
    | Commit { hash } -> Lwt.map (Result.map Yojson.Safe.pretty_to_string) (called index "git" "git_show" (Wire.commit_to_json { hash } :> Yojson.Safe.t))
    | Diff { path } -> Lwt.map (Result.map Yojson.Safe.pretty_to_string) (called index "git" "git_diff" (Wire.diff_to_json { path } :> Yojson.Safe.t))
    | Tool { integration; tool; arguments } -> Lwt.map (Result.map Yojson.Safe.pretty_to_string) (called index integration tool arguments)
    | Url { url } ->
        Lwt.map
          (function
            | Ok (response : Integration.Http.response) -> (
                match Status.kind response.status with
                | Successful -> Ok response.body
                | Informational | Redirection | Client_error | Server_error | Nonstandard ->
                    Error (`Context (Unfetched { index; url = Capability.Url.to_string url; report = "HTTP " ^ string_of_int (Status.code response.status) })))
            | Error (`Http (Integration.Http.Unreachable report)) -> Error (`Context (Unfetched { index; url = Capability.Url.to_string url; report })))
          (Integration.Http.request Get (Capability.Url.to_string url))
    | Goal { goal = Goal_id key as goal } -> (
        let events = Log.since log 0 in
        let agents =
          List.filter_map
            (fun (event : Protocol.event) -> match event.body with Agent_spawned { agent; goal = owner; _ } when owner = goal -> Some agent | _ -> None)
            events
        in
        let concerned (event : Protocol.event) =
          match event.body with
          | Goal_created { goal = owner; _ } | Goal_contexted { goal = owner; _ } | Goal_ended { goal = owner; _ } | Diff_merged { goal = owner; _ } -> owner = goal
          | Agent_spawned { agent; _ } | Agent_finished { agent; _ } | Agent_faulted { agent; _ } | Agent_failed { agent; _ } | Agent_stopped { agent; _ } ->
              List.mem agent agents
          | _ -> false
        in
        match List.filter concerned events with
        | [] -> Lwt.return (Error (`Context (Unknown_goal { index; goal = key })))
        | found -> Lwt.return (Ok (String.concat "\n" (List.map (fun event -> Yojson.Safe.to_string (Protocol.event_to_json event)) found))))
    | Conversation { conversation = Conversation_id key as conversation } ->
        Lwt.return (Option.to_result ~none:(`Context (Unknown_conversation { index; conversation = key })) (recall conversation))
    | Attachment { name; media; _ } -> Lwt.return (Ok (Printf.sprintf "The person attached %s (%s) to this message." name media))
  in
  Lwt.map
    (Result.map (fun raw -> capped (List.rev raw)))
    (Lwt_list.fold_left_s
       (fun found (index, item) ->
         match found with
         | Error _ -> Lwt.return found
         | Ok done_ -> Lwt.map (Result.map (fun text -> (item, text) :: done_)) (read index item))
       (Ok [])
       (List.mapi (fun index item -> (index, item)) items))

let paths resolved =
  List.filter_map
    (fun { item; _ } ->
      match item with
      | File { path } | Lines { path; _ } | Selection { path; _ } | Symbol { path; _ } | Diff { path } | Problem { path; _ } -> Some path
      | Terminal _ | Output _ | Commit _ | Url _ | Tool _ | Goal _ | Conversation _ | Attachment _ -> None)
    resolved

let source item : Protocol.context_source =
  match item with
  | File { path } -> Of_file { path }
  | Lines { path; first; last } -> Of_lines { path; first; last }
  | Selection { path; first; last; _ } -> Of_selection { path; first; last }
  | Symbol { name; path; line } -> Of_symbol { name; path; line }
  | Terminal { terminal } -> Of_terminal { terminal }
  | Output { terminal; _ } -> Of_output { terminal }
  | Commit { hash } -> Of_commit { hash }
  | Diff { path } -> Of_diff { path }
  | Problem { path; line; message } -> Of_problem { path; line; message }
  | Url { url } -> Of_url { url = Capability.Url.to_string url }
  | Tool { integration; tool; _ } -> Of_tool { integration; tool }
  | Goal { goal } -> Of_goal { goal }
  | Conversation { conversation } -> Of_conversation { conversation }
  | Attachment { file; name; media; item } -> Of_attachment { file; name; media; item }

let to_protocol { item; text; fit } : Protocol.context_item = { source = source item; fit; bytes = String.length text }

let attachments items =
  List.filter_map
    (fun (item : Protocol.context_item) ->
      match item.source with Of_attachment { file; name; media; item } -> Some ({ file; name; media; item } : Protocol.chat_attachment) | _ -> None)
    items

let prompt resolved =
  let quoted text = String.concat "&quot;" (String.split_on_char '"' (String.concat " " (String.split_on_char '\n' text))) in
  match List.filter (fun { fit; _ } -> match fit with Protocol.Left_out -> false | Whole | Clipped _ -> true) resolved with
  | [] -> ""
  | shown ->
      String.concat "\n"
        (("<context>"
         :: List.map
              (fun { item; text; fit } ->
                let kind, fields =
                  let lines first last = [ ("first", string_of_int first); ("last", string_of_int last) ] in
                  match item with
                  | File { path } -> (Kind.File, [ ("path", path) ])
                  | Lines { path; first; last } -> (Lines, ("path", path) :: lines first last)
                  | Selection { path; first; last; _ } -> (Selection, ("path", path) :: lines first last)
                  | Symbol { name; path; line } -> (Symbol, [ ("name", name); ("path", path); ("line", string_of_int line) ])
                  | Terminal { terminal } -> (Terminal, [ ("terminal", terminal) ])
                  | Output { terminal; _ } -> (Output, [ ("terminal", terminal) ])
                  | Commit { hash } -> (Commit, [ ("hash", hash) ])
                  | Diff { path } -> (Diff, [ ("path", path) ])
                  | Problem { path; line; message } -> (Problem, [ ("path", path); ("line", string_of_int line); ("message", message) ])
                  | Url { url } -> (Url, [ ("url", Capability.Url.to_string url) ])
                  | Tool { integration; tool; _ } -> (Tool_result, [ ("integration", integration); ("tool", tool) ])
                  | Goal { goal = Goal_id goal } -> (Goal, [ ("goal", goal) ])
                  | Conversation { conversation = Conversation_id conversation } -> (Conversation, [ ("conversation", conversation) ])
                  | Attachment { file; name; media; _ } -> (Attachment, [ ("file", file); ("name", name); ("media", media) ])
                in
                let clipped = match fit with Protocol.Clipped { kept; total } -> [ ("clipped", Printf.sprintf "%d of %d bytes" kept total) ] | Whole | Left_out -> [] in
                Printf.sprintf "<item %s>\n%s\n</item>"
                  (String.concat " " (List.map (fun (key, value) -> Printf.sprintf "%s=\"%s\"" key (quoted value)) ((("kind", Derived.Word.said Kind.to_json kind) :: fields) @ clipped)))
                  text)
              shown)
        @ [ "</context>" ])

let json_of_error error =
  let coded cause index : Wire.error =
    {
      code = "context_unresolved"; cause; index; url = None; path = None; lines = None;
      integration = None; tool = None; report = None; goal = None; conversation = None;
    }
  in
  let wire =
    match error with
    | Malformed { index; report } -> { (coded "malformed" index) with report = Some report }
    | Outside { index; path } -> { (coded "path_outside" index) with path = Some path }
    | Unreadable { index; path } -> { (coded "unreadable" index) with path = Some path }
    | Beyond { index; path; lines } -> { (coded "beyond_end" index) with path = Some path; lines = Some lines }
    | Refused { index; integration; tool; report } ->
        { (coded "tool_refused" index) with integration = Some integration; tool = Some tool; report = Some report }
    | Changes { index; integration; tool } -> { (coded "tool_changes" index) with integration = Some integration; tool = Some tool }
    | Unfetched { index; url; report } -> { (coded "unfetched" index) with url = Some url; report = Some report }
    | Unknown_goal { index; goal } -> { (coded "unknown_goal" index) with goal = Some goal }
    | Unknown_conversation { index; conversation } -> { (coded "unknown_conversation" index) with conversation = Some conversation }
  in
  (Wire.error_to_json wire :> Yojson.Safe.t)

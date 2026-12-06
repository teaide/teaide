type question = Plain of Protocol.consent_call | Steered of { call : Protocol.consent_call; by : string * string list }

let steering ~untrusted sources call =
  let outside name = List.exists (fun named -> String.equal name named || String.starts_with ~prefix:(named ^ ".") name) ("fetch" :: untrusted) in
  match List.sort_uniq String.compare (List.filter_map (function Value.Driver name when outside name -> Some name | _ -> None) sources) with
  | [] -> Plain call
  | first :: rest -> Steered { call; by = (first, rest) }

let teagent : Device.question -> question = function
  | Plain question -> Plain (Teagent_question { question })
  | Steered { question; by = [] } -> Steered { call = Teagent_question { question }; by = ("text from outside", []) }
  | Steered { question; by = first :: rest } -> Steered { call = Teagent_question { question }; by = (first, rest) }

let reach = function
  | Protocol.Integration_call { integration = "terminal"; arguments; _ } -> (
      let rec words acc current quote = function
        | [] -> (match quote with `None -> Some (List.rev (match current with "" -> acc | word -> word :: acc)) | `Single | `Double -> None)
        | c :: rest -> (
            match (quote, c) with
            | `None, (';' | '&' | '|' | '<' | '>' | '`' | '$' | '(' | ')' | '\n' | '\\' | '*' | '?' | '~' | '{' | '}' | '!') -> None
            | `Double, ('`' | '$' | '\\') -> None
            | `None, ('\'' | '"') -> words acc current (match c with '\'' -> `Single | _ -> `Double) rest
            | `Single, '\'' | `Double, '"' -> words acc current `None rest
            | `None, (' ' | '\t') -> words (match current with "" -> acc | word -> word :: acc) "" `None rest
            | (`None | `Single | `Double), c -> words acc (current ^ String.make 1 c) quote rest)
      in
      let tokens text = words [] "" `None (List.of_seq (String.to_seq text)) in
      let fed command =
        match String.index_opt command '\n' with
        | None -> Option.map (fun line -> (line, [])) (tokens command)
        | Some at -> (
            let first = String.trim (String.sub command 0 at) and body = String.split_on_char '\n' (String.sub command (at + 1) (String.length command - at - 1)) in
            match String.rindex_opt first '<' with
            | Some before when before > 0 && first.[before - 1] = '<' && (before < 2 || first.[before - 2] <> '<') -> (
                let tag = String.trim (String.sub first (before + 1) (String.length first - before - 1)) in
                let delimiter =
                  match String.length tag >= 3 && (tag.[0] = '\'' || tag.[0] = '"') && tag.[String.length tag - 1] = tag.[0] with
                  | false -> None
                  | true -> (
                      let inner = String.sub tag 1 (String.length tag - 2) in
                      match String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) inner with
                      | true -> Some inner
                      | false -> None)
                in
                let rec split taken = function
                  | [] -> None
                  | line :: rest when Some line = delimiter -> (
                      match List.for_all (fun line -> String.trim line = "") rest with true -> Some (List.rev taken) | false -> None)
                  | line :: rest -> split (line :: taken) rest
                in
                match (delimiter, tokens (String.sub first 0 (before - 1))) with
                | Some _, Some line -> Option.map (fun lines -> (line, lines)) (split [] body)
                | None, _ | _, None -> None)
            | Some _ | None -> None)
      in
      let query text =
        let squeezed = String.concat "" (String.split_on_char ' ' (String.lowercase_ascii (String.concat "" (String.split_on_char '\t' text)))) in
        let holds needle =
          let n = String.length needle in
          let rec from at = at + n <= String.length squeezed && (String.sub squeezed at n = needle || from (at + 1)) in
          from 0
        in
        match String.split_on_char ' ' (String.trim text) with
        | dot :: _ when String.starts_with ~prefix:"." dot -> List.mem dot [ ".tables"; ".schema"; ".indexes"; ".databases" ]
        | _ -> not (List.exists holds [ "writefile("; "edit("; "load_extension("; "fts3_tokenizer("; "vacuum" ])
      in
      let reads stdin = function
        | ("ls" | "cat" | "head" | "tail" | "wc" | "pwd" | "which" | "file" | "stat" | "du" | "df" | "grep" | "rg") :: _ -> true
        | "git" :: ("status" | "log" | "diff" | "show" | "rev-parse" | "ls-files" | "blame") :: rest ->
            not (List.exists (fun word -> String.starts_with ~prefix:"--output" word || word = "-o") rest)
        | "sqlite3" :: rest -> (
            let rec split flags texts = function
              | [] -> (flags, List.rev texts)
              | ("-separator" | "-newline" | "-nullvalue") as flag :: _ :: more -> split (flag :: flags) texts more
              | word :: more when String.starts_with ~prefix:"-" word -> split (word :: flags) texts more
              | word :: more -> split flags (word :: texts) more
            in
            match split [] [] rest with
            | flags, _ :: queries ->
                List.mem "-readonly" flags
                && List.for_all
                     (fun flag ->
                       List.mem flag
                         [ "-readonly"; "-header"; "-noheader"; "-json"; "-csv"; "-column"; "-line"; "-list"; "-box"; "-table"; "-markdown"; "-batch"; "-bail"; "-tabs"; "-quote"; "-separator"; "-newline"; "-nullvalue" ])
                     flags
                && List.for_all query (queries @ stdin)
            | _, [] -> false)
        | _ -> false
      in
      match
        Option.map
          (fun (line, stdin) -> reads stdin line)
          (Option.bind (Yojson.Safe.Util.(to_string_option (member "command" arguments))) fed)
      with
      | Some true -> Protocol.Call_reads
      | Some false | None -> Call_changes)
  | Integration_call _ | Teagent_question _ | App_rights _ | Toolchain_switch _ | App_install _ -> Call_changes

type provenance = Shipped | Made | Foreign | Serving of string
type hand = Steers | Looks
type cause = Input of { by : Protocol.steerer; control : Yojson.Safe.t; hand : hand } | Unattended
type answerer = Person of Protocol.steerer | Card

let answerer provenance cause question =
  match (provenance, cause, question) with
  | Shipped, Input { by; hand = Steers; _ }, Plain _ -> Person by
  | Serving served, Input { by; hand = Steers; _ }, Plain (Integration_call { integration; _ }) when String.equal served integration -> Person by
  | (Shipped | Serving _), Input { hand = Looks; _ }, Plain _
  | (Shipped | Serving _), Input _, Steered _
  | (Shipped | Serving _), Unattended, _
  | Serving _, Input _, Plain _
  | (Made | Foreign), _, _ ->
      Card

type widget = { widget : Protocol.widget_id; title : string; provenance : provenance; cause : cause }

let named events = function
  | Protocol.For_agent agent ->
      "Agent "
      ^ Option.value ~default:(let (Protocol.Agent_id id) = agent in id)
          (List.find_map
             (fun (event : Protocol.event) ->
               match event.body with
               | Agent_spawned { agent = known; title; task; _ } when known = agent ->
                   Some
                     (Option.value title
                        ~default:
                          (let first = List.hd (String.split_on_char '\n' (String.trim task)) in
                           if String.length first > 60 then String.sub first 0 57 ^ "…" else first))
               | _ -> None)
             events)
  | For_widget (Widget_id widget) -> "Widget " ^ widget
  | For_review (Pull_id pull) -> "The review of " ^ pull
  | For_teaide -> "TeaIDE"

let offered log ~session asker ~who ~control call steered =
  let said =
    match call with
    | Protocol.Integration_call { integration; tool; arguments } -> (
        let field key = match arguments with `Assoc fields -> List.assoc_opt key fields | _ -> None in
        let text key = Option.value ~default:"" (Option.bind (field key) (function `String text -> Some text | _ -> None)) in
        let paths () =
          String.concat ", " (match field "paths" with Some (`List paths) -> List.filter_map (function `String path -> Some path | _ -> None) paths | _ -> [])
        in
        match (integration, tool) with
        | "git", "git_checkout" -> who ^ " wants to switch the branch to " ^ text "branch"
        | "git", ("git_create_branch" | "git_branch_create") -> who ^ " wants to create the branch " ^ text "name"
        | "git", "git_branch_delete" -> who ^ " wants to delete the branch " ^ text "name"
        | "git", "git_commit" -> (
            match (field "amend", text "message") with
            | Some (`Bool true), "" -> who ^ " wants to amend the last commit"
            | Some (`Bool true), message -> who ^ " wants to amend the last commit as “" ^ message ^ "”"
            | _, message -> who ^ " wants to commit “" ^ message ^ "”")
        | "git", "git_stage" -> who ^ " wants to stage " ^ paths ()
        | "git", "git_unstage" -> who ^ " wants to unstage " ^ paths ()
        | "git", "git_discard" -> who ^ " wants to discard the changes to " ^ paths ()
        | "git", ("git_push" | "git_pull" | "git_fetch") -> who ^ " wants to " ^ String.sub tool 4 (String.length tool - 4)
        | "git", _ ->
            who ^ " wants to run git " ^ String.map (function '_' -> ' ' | c -> c) (if String.starts_with ~prefix:"git_" tool then String.sub tool 4 (String.length tool - 4) else tool)
        | "terminal", _ -> who ^ " wants to run " ^ text "command"
        | _ -> who ^ " wants to call " ^ integration ^ "." ^ tool)
    | Teagent_question { question } -> who ^ " asks: " ^ question
    | App_rights { title; rights; _ } -> who ^ " wants the rights of " ^ title ^ ": " ^ String.concat ", " rights
    | Toolchain_switch { switch; _ } -> who ^ " wants to use the opam switch " ^ switch
    | App_install { title; step = Fresh_install; _ } -> who ^ " wants to install " ^ title
    | App_install { title; step = Grown_rights _; _ } -> who ^ " wants to update " ^ title
  in
  let consent = Protocol.Consent_id (Printf.sprintf "c%d" (Log.last log + 1)) in
  ignore (Log.append log ~session (Consent_asked { consent; asker; call; steered; reach = Some (reach call); said = Some said; control }));
  consent

let offer log ~session asker call = ignore (offered log ~session asker ~who:(named (Log.since log 0) asker) ~control:None call None)

let asked log ~session (asker : Protocol.asker) ~who ~control question =
  let events = Log.since log 0 in
  let scope = function
    | Protocol.For_widget (Widget_id widget) -> Some ("widget " ^ widget)
    | For_review _ | For_teaide -> None
    | For_agent agent ->
        List.find_map
          (fun (event : Protocol.event) ->
            match event.body with
            | Agent_spawned { agent = known; goal = Goal_id goal; _ } when known = agent -> Some ("goal " ^ goal)
            | _ -> None)
          events
  in
  let key = function
    | Protocol.Integration_call { integration = "terminal"; tool; arguments } ->
        `Command (tool, Yojson.Safe.to_string (Yojson.Safe.Util.member "command" arguments))
    | Protocol.Integration_call { integration; tool; _ } -> `Tool (integration, tool)
    | Teagent_question { question } -> `Question question
    | App_rights { app; rights; _ } -> `Rights (app, rights)
    | Toolchain_switch { switch; _ } -> `Switch switch
    | App_install { app; version; rights; _ } -> `Install (app, version, rights)
  in
  let granted =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Consent_answered { consent; grant = Always; _ } ->
            List.find_map
              (fun (asked : Protocol.event) ->
                match asked.body with
                | Consent_asked { consent = known; asker; call; steered = None; _ } when known = consent ->
                    Option.map (fun scope -> (scope, key call)) (scope asker)
                | _ -> None)
              events
        | _ -> None)
      events
  in
  let call, steered, remembered =
    match question with
    | Plain call -> (call, None, Option.bind (scope asker) (fun scope -> List.find_opt (( = ) (scope, key call)) granted))
    | Steered { call; by = first, rest } -> (call, Some { Protocol.by = first :: rest }, None)
  in
  match remembered with
  | Some _ -> Lwt.return Device.Agrees
  | None ->
      let from = Log.last log in
      let consent = offered log ~session asker ~who:(who events) ~control call steered in
      Log.awaited log ~from (function
        | Consent_answered { consent = answered; grant = Once | Always; _ } when answered = consent -> Some Device.Agrees
        | Consent_answered { consent = answered; grant = Deny; _ } when answered = consent -> Some Device.Declines
        | _ -> None)

let ask log ~session asker question = asked log ~session asker ~who:(fun events -> named events asker) ~control:None question

let widget_ask log ~session (widget : widget) question =
  asked log ~session (For_widget widget.widget) ~who:(fun _ -> widget.title)
    ~control:(match widget.cause with Input { control; _ } -> Some control | Unattended -> None)
    question

let performed log ~session asker by question run =
  let call = match question with Plain call | Steered { call; _ } -> call in
  ignore (Log.append log ~session (Integration_called { asker; call; by }));
  Lwt.map Result.ok (run ())

let gated log ~session asker question run =
  Lwt.bind (ask log ~session asker question) (function
    | Device.Declines -> Lwt.return_error `Declined
    | Agrees -> performed log ~session asker None question run)

let widget_gated log ~session (widget : widget) question run =
  match answerer widget.provenance widget.cause question with
  | Person by -> performed log ~session (For_widget widget.widget) (Some by) question run
  | Card ->
      Lwt.bind (widget_ask log ~session widget question) (function
        | Device.Declines -> Lwt.return_error `Declined
        | Agrees -> performed log ~session (For_widget widget.widget) None question run)

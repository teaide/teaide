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

let offered log ~session asker call steered =
  let consent = Protocol.Consent_id (Printf.sprintf "c%d" (Log.last log + 1)) in
  ignore (Log.append log ~session (Consent_asked { consent; asker; call; steered; reach = Some (reach call) }));
  consent

let offer log ~session asker call = ignore (offered log ~session asker call None)

let ask log ~session (asker : Protocol.asker) question =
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
      let consent = offered log ~session asker call steered in
      Log.awaited log ~from (function
        | Consent_answered { consent = answered; grant = Once | Always; _ } when answered = consent -> Some Device.Agrees
        | Consent_answered { consent = answered; grant = Deny; _ } when answered = consent -> Some Device.Declines
        | _ -> None)

let gated log ~session asker question run =
  Lwt.bind (ask log ~session asker question) (function
    | Device.Declines -> Lwt.return_error `Declined
    | Agrees ->
        let call = match question with Plain call | Steered { call; _ } -> call in
        ignore (Log.append log ~session (Integration_called { asker; call }));
        Lwt.map Result.ok (run ()))

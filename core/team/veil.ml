module Wire = struct
  open Jsonkit.Primitives

  type path = { path : string } [@@deriving of_json]
end

type reader = Owner | Guest

module Hidden = struct
  type t = string

  let of_path path =
    let name = String.lowercase_ascii (Filename.basename path) in
    let shared = List.exists (fun suffix -> String.ends_with ~suffix name) [ "example"; "sample"; "template"; ".dist"; ".pub" ] in
    let secrets =
      name = ".env"
      || String.starts_with ~prefix:".env." name
      || List.exists (fun suffix -> String.ends_with ~suffix name) [ ".pem"; ".key"; ".p12"; ".pfx"; ".jks"; ".keystore"; ".ppk" ]
      || List.exists (fun prefix -> String.starts_with ~prefix name) [ "id_rsa"; "id_dsa"; "id_ecdsa"; "id_ed25519"; "client_secret" ]
      || List.mem name [ ".npmrc"; ".pypirc"; ".netrc"; ".pgpass"; ".git-credentials"; ".htpasswd"; "credentials"; ".secrets"; "secrets.json"; "secrets.yml"; "secrets.yaml" ]
      || String.ends_with ~suffix:".json" name
         && List.exists
              (fun part ->
                let size = String.length part in
                let rec at from = from + size <= String.length name && (String.sub name from size = part || at (from + 1)) in
                at 0)
              [ "credentials"; "service-account"; "service_account" ]
    in
    match (secrets, shared) with true, false -> Some path | true, true | false, (true | false) -> None

  let path t = t
end

type t = {
  folder : string;
  mutable files : (string * Protocol.secret_kind list) list;  (** Every file a secret was found in, with what was found. *)
  mutable found : Chat.Redaction.secret list;  (** The values found in them. *)
  mutable own : Chat.Redaction.secret list;
  mutable scanned : float;
  said : (int, Protocol.secret_found list) Hashtbl.t;  (** What each event of the log, by its number, would let out. *)
  looked : (string, looked) Hashtbl.t;  (** What each file held when last read, by its path. *)
}

(** A file as last read: its change time and size, and what was found in it. *)
and looked = { changed : float; size : int; found : ((string * Protocol.secret_kind list) * string list) option }

let known value = if String.exists (fun c -> c = '[' || c = ']') value || String.equal value "redacted" then None else Chat.Redaction.secret value

let kind : Chat.Redaction.shape -> Protocol.secret_kind = function
  | Github_token -> Secret_github_token
  | Gitlab_token -> Secret_gitlab_token
  | Slack_token -> Secret_slack_token
  | Anthropic_key -> Secret_anthropic_key
  | Openai_key -> Secret_openai_key
  | Stripe_key -> Secret_stripe_key
  | Aws_key -> Secret_aws_key
  | Google_key -> Secret_google_key
  | Npm_token -> Secret_npm_token
  | Bearer_token -> Secret_bearer_token
  | Jwt -> Secret_jwt
  | Private_key -> Secret_private_key
  | Named_secret -> Secret_named_secret

let rescan t =
  let skipped = [ ".git"; "node_modules"; "_build"; "_opam"; ".teaide"; ".direnv"; ".venv"; "venv"; "__pycache__"; "target"; ".next"; ".cache" ] in
  let rec walk relative budget =
    match Sys.readdir (Filename.concat t.folder relative) with
    | exception Sys_error _ -> ([], budget)
    | names ->
        Array.sort String.compare names;
        Array.fold_left
          (fun (files, budget) name ->
            let path = if relative = "" then name else relative ^ "/" ^ name in
            let full = Filename.concat t.folder path in
            match (budget, Unix.lstat full) with
            | 0, _ -> (files, 0)
            | _, { Unix.st_kind = S_DIR; _ } when not (List.mem name skipped) ->
                let inner, left = walk path budget in
                (List.rev_append inner files, left)
            | _, { st_kind = S_REG; st_size; st_mtime; _ } when st_size <= 1_048_576 -> ((path, st_mtime, st_size) :: files, budget - 1)
            | _, _ -> (files, budget)
            | exception Unix.Unix_error _ -> (files, budget))
          ([], budget) names
  in
  let read path =
    match In_channel.with_open_bin (Filename.concat t.folder path) In_channel.input_all with
    | text when not (String.contains (String.sub text 0 (min 8192 (String.length text))) '\000') -> Some text
    | _ -> None
    | exception Sys_error _ -> None
  in
  let assigned text =
    List.filter_map
      (fun line ->
        let line = String.trim line in
        let line = if String.starts_with ~prefix:"export " line then String.sub line 7 (String.length line - 7) else line in
        Option.bind
          (match (String.index_opt line '=', String.index_opt line ':') with
          | Some equals, Some colon -> Some (min equals colon)
          | Some at, None | None, Some at -> Some at
          | None, None -> None)
          (fun at ->
            let value = String.trim (String.sub line (at + 1) (String.length line - at - 1)) in
            let unquoted =
              String.trim (String.concat "" (String.split_on_char '"' (String.concat "" (String.split_on_char '\'' value))))
            in
            match String.starts_with ~prefix:"#" line with true -> None | false -> Some unquoted))
      (String.split_on_char '\n' text)
  in
  let looked =
    List.filter_map
      (fun (path, changed, size) ->
        match Hashtbl.find_opt t.looked path with
        | Some before when before.changed = changed && before.size = size -> before.found
        | Some _ | None ->
        let text = read path in
        let spans = Option.fold ~none:[] ~some:Chat.Redaction.spans text in
        let values =
          Option.fold ~none:[]
            ~some:(fun text ->
              List.map (fun ({ first; last; _ } : Chat.Redaction.span) -> String.sub text first (last - first + 1)) spans
              @ Option.fold ~none:[] ~some:(fun _ -> assigned text) (Hidden.of_path path))
            text
        in
        let kinds = List.sort_uniq compare (List.map (fun ({ shape; _ } : Chat.Redaction.span) -> kind shape) spans) in
        let found =
          match (Hidden.of_path path, kinds) with
          | Some _, _ -> Some ((path, [ Protocol.Secret_secrets_file ]), values)
          | None, [] -> None
          | None, kinds -> Some ((path, kinds), values)
        in
        Hashtbl.replace t.looked path { changed; size; found };
        found)
      (List.rev (fst (walk "" 20_000)))
  in
  t.scanned <- Unix.gettimeofday ();
  t.files <- List.map fst looked;
  let found = List.filter_map known (List.sort_uniq String.compare (List.concat_map snd looked)) in
  if found <> t.found then Hashtbl.reset t.said;
  t.found <- found

let create ~folder =
  let t = { folder; files = []; found = []; own = []; scanned = 0.; said = Hashtbl.create 1024; looked = Hashtbl.create 1024 } in
  rescan t;
  t

let own t secrets =
  let own = List.filter_map known secrets in
  if own <> t.own then Hashtbl.reset t.said;
  t.own <- own

let hidden t text = Chat.Redaction.hidden (t.found @ t.own) text

let exposure t (event : Protocol.event) =
  let rec leaves (json : Yojson.Safe.t) =
    match json with
    | `String text -> [ text ]
    | `List items -> List.concat_map leaves items
    | value -> Option.fold ~none:[] ~some:(List.concat_map (fun (_, child) -> leaves child)) (Derived.Object.fields value)
  in
  let step (body : Protocol.body) =
    let quoted text =
      let words = List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) (hidden t text))) in
      let first = String.concat " " (List.filteri (fun at _ -> at < 6) words) in
      if List.length words > 6 then first ^ "…" else first
    in
    let acted : Protocol.chat_action -> string = function
      | Action_ran { command; _ } -> "Ran " ^ hidden t command
      | Action_called { call; _ } -> "Called " ^ call
      | Action_read { path; _ } -> "Read " ^ path
      | Action_web_read { url; _ } -> "Read " ^ hidden t url
      | Action_searched { pattern; _ } -> "Searched for " ^ hidden t pattern
      | Action_browsed { step; _ } -> hidden t step
      | Action_served { command; _ } -> "Started " ^ hidden t command
      | Action_web_searched { query; _ } -> "Searched the web for " ^ hidden t query
      | Action_looked _ | Action_listed _ | Action_cloned _ | Action_opened _ | Action_worktree_made _ | Action_model_switched _ | Action_failed _ | Action_calls_spent _ | Action_kept _ | Action_changes_shown | Action_pull_opened _ | Action_review_suggested -> "a step"
    in
    match body with
    | Agent_acted { action; _ } | Question_acted { action; _ } | Room_acted { action; _ } -> acted action
    | Agent_ran { command; _ } -> "Ran " ^ hidden t command
    | Question_asked { text; _ } | Room_said { text; _ } | Chat_queued { text; _ } | Question_message { text; _ } | Room_spoke { text; _ } | Agent_message { text; _ } ->
        quoted text
    | Question_answered { answer; _ } -> quoted answer
    | Question_helped { helpers; _ } -> quoted (String.concat ", " (List.map (fun (begun : Protocol.helper_begun) -> begun.name) helpers))
    | _ -> "a step"
  in
  match Hashtbl.find_opt t.said event.seq with
  | Some found -> found
  | None ->
      let texts = leaves (Protocol.event_to_json event) in
      let shapes = List.concat_map (fun text -> List.map (fun ({ shape; _ } : Chat.Redaction.span) -> kind shape) (Chat.Redaction.spans text)) texts in
      let values = List.exists (fun text -> not (String.equal (Chat.Redaction.scrub (t.found @ t.own) text) text)) texts in
      let found =
        List.map
          (fun kind -> { Protocol.kind; place = Secret_in_chat { step = step event.body } })
          (List.sort_uniq compare (shapes @ if values && shapes = [] then [ Protocol.Secret_named_secret ] else []))
      in
      Hashtbl.replace t.said event.seq found;
      found

let looked_again t = if Unix.gettimeofday () -. t.scanned > 30. then rescan t

let warmed t events =
  let open Lwt.Syntax in
  looked_again t;
  let rec from events =
    let until = Unix.gettimeofday () +. 0.01 in
    let rec chunk = function
      | event :: rest when Unix.gettimeofday () < until ->
          ignore (exposure t event);
          chunk rest
      | left -> left
    in
    match chunk events with
    | [] -> Lwt.return_unit
    | left ->
        let* () = Lwt.pause () in
        from left
  in
  from events

let check t events (scope : Invite.Scope.t) =
  looked_again t;
  let reader : Sight.reader = match scope with Project -> Guest (fun _ -> Anyones) | Chat room -> Held (Sight.hold room) in
  let shown = List.rev (snd (List.fold_left (fun (reader, kept) event -> let reader, shown = Sight.shown reader event in (reader, Option.fold ~none:kept ~some:(fun event -> event :: kept) shown)) (reader, []) events)) in
  let files =
    match scope with
    | Project -> t.files
    | Chat room ->
        let touched = List.map Sight.Touched.path (Sight.files (Sight.seen room events)) in
        List.filter (fun (path, _) -> List.mem path touched || Option.is_some (Hidden.of_path path)) t.files
  in
  let said = List.concat_map (exposure t) shown in
  let rec unique seen = function [] -> List.rev seen | found :: rest -> unique (if List.mem found seen then seen else found :: seen) rest in
  unique [] (said @ List.concat_map (fun (path, kinds) -> List.map (fun kind -> { Protocol.kind; place = Secret_in_file { path } }) kinds) files)

let drawn t reader json =
  match reader with
  | Owner -> json
  | Guest ->
      let picture text =
        List.find_map
          (fun prefix ->
            match String.starts_with ~prefix text with
            | true ->
                let body = String.sub text (String.length prefix) (String.length text - String.length prefix) in
                if String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '+' | '/' | '=' -> true | _ -> false) body then Some text else None
            | false -> None)
          [ "data:image/png;base64,"; "data:image/jpeg;base64,"; "data:image/webp;base64," ]
      in
      let rec mapped (json : Yojson.Safe.t) : Yojson.Safe.t =
        match json with
        | `String text -> `String (Option.value ~default:(hidden t text) (picture text))
        | `List items -> `List (List.map mapped items)
        | other -> Derived.Object.map (fun (key, value) -> (key, mapped value)) other
      in
      mapped json

let opens t reader path =
  match (reader, Hidden.of_path path, List.mem_assoc path t.files) with
  | Owner, _, _ | Guest, None, false -> Ok path
  | Guest, Some _, _ | Guest, None, true -> Error (Protocol.Hidden_from_guests { path })

let command reader (command : Protocol.command) =
  let refused path = Option.fold ~none:(Ok command) ~some:(fun _ -> Error (Protocol.Hidden_from_guests { path })) (Hidden.of_path path) in
  let named json =
    Option.bind (Result.to_option (Derived.read (Derived.Object.first Wire.path_of_json) json)) (fun given -> Some given.Wire.path)
  in
  let sourced source =
    Option.bind (String.index_opt source '?') (fun question ->
        match Yojson.Safe.from_string (String.sub source (question + 1) (String.length source - question - 1)) with
        | json -> named json
        | exception Yojson.Json_error _ -> None)
  in
  match (reader, command) with
  | Owner, _ -> Ok command
  | Guest, (File_open { path } | File_save { path; _ } | File_external { path } | Editor_focused { path = Some path }) -> refused path
  | Guest, Tool_call { arguments; _ } -> Option.fold ~none:(Ok command) ~some:refused (named arguments)
  | Guest, Comment_on_file { room; _ } ->
      Option.fold ~none:(Ok command)
        ~some:refused
        (match (String.index_opt room ':', String.rindex_opt room '@') with
        | Some colon, Some at when at > colon -> Some (String.sub room (colon + 1) (at - colon - 1))
        | Some _, (Some _ | None) | None, (Some _ | None) -> None)
  | Guest, Source_watch { sources } ->
      Ok (Source_watch { sources = List.filter (fun source -> Option.is_none (Option.bind (sourced source) Hidden.of_path)) sources })
  | Guest, _ -> Ok command

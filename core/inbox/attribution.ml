type account = Person | App

type metadata = {
  author : string;
  account : account;
  branch : string;
  body : string;
  labels : string list;
  messages : string list;
  apps : string list;
}

(** What gives one vendor's agent away, all in lower case. *)
type clues = {
  logins : string list;
  emails : string list;  (** A trailer's address, alone or after GitHub's [id+]. *)
  people : string list;  (** A trailer's name, alone or before a space. *)
  markers : string list;
  apps : string list;
  labels : string list;
  branches : string list;  (** Prefixes. *)
}

let vendors : Protocol.vendor list = [ Claude_code; Codex; Cursor; Copilot; Devin ]

let clues : Protocol.vendor -> clues = function
  | Claude_code ->
      {
        logins = [ "claude[bot]"; "claude-code[bot]" ];
        emails = [ "noreply@anthropic.com" ];
        people = [ "claude" ];
        markers = [ "generated with [claude code]"; "claude.com/claude-code"; "claude.ai/code" ];
        apps = [ "claude" ];
        labels = [ "claude"; "claude-code" ];
        branches = [ "claude/" ];
      }
  | Codex ->
      {
        logins = [ "chatgpt-codex-connector[bot]"; "codex[bot]"; "openai-codex[bot]" ];
        emails = [ "codex@openai.com" ];
        people = [ "codex" ];
        markers = [ "chatgpt.com/codex/tasks/"; "codex task:" ];
        apps = [ "chatgpt-codex-connector"; "openai-codex" ];
        labels = [ "codex" ];
        branches = [ "codex/" ];
      }
  | Cursor ->
      {
        logins = [ "cursor[bot]"; "cursor-agent[bot]" ];
        emails = [ "cursoragent@cursor.com" ];
        people = [ "cursor agent" ];
        markers = [ "cursor.com/background-agent"; "cursor.com/agents"; "open in cursor" ];
        apps = [ "cursor" ];
        labels = [ "cursor" ];
        branches = [ "cursor/" ];
      }
  | Copilot ->
      {
        logins = [ "copilot"; "copilot-swe-agent[bot]"; "copilot[bot]" ];
        emails = [ "copilot@users.noreply.github.com"; "copilot-swe-agent[bot]@users.noreply.github.com" ];
        people = [ "copilot"; "copilot-swe-agent[bot]" ];
        markers = [ "gh.io/copilot-coding-agent"; "copilot coding agent" ];
        apps = [ "copilot-swe-agent" ];
        labels = [ "copilot" ];
        branches = [ "copilot/" ];
      }
  | Devin ->
      {
        logins = [ "devin-ai-integration[bot]"; "devin[bot]" ];
        emails = [ "devin-ai-integration[bot]@users.noreply.github.com" ];
        people = [ "devin ai"; "devin-ai-integration[bot]" ];
        markers = [ "app.devin.ai/sessions/"; "link to devin run" ];
        apps = [ "devin-ai-integration" ];
        labels = [ "devin" ];
        branches = [ "devin/" ];
      }
  | Other_bot | Human -> { logins = []; emails = []; people = []; markers = []; apps = []; labels = []; branches = [] }

let label : Protocol.vendor -> string = function
  | Claude_code -> "Claude Code"
  | Codex -> "Codex"
  | Cursor -> "Cursor"
  | Copilot -> "Copilot"
  | Devin -> "Devin"
  | Other_bot -> "Another bot"
  | Human -> "A person"

let names (signal : Protocol.signal) =
  let lower = String.lowercase_ascii in
  let fits =
    match signal with
    | By_author { login } -> Some (fun clues -> List.mem (lower login) clues.logins)
    | By_trailer { trailer } ->
        let line = String.trim (lower trailer) and key = "co-authored-by:" in
        Option.map
          (fun given ->
            let name, email =
              match (String.index_opt given '<', String.index_opt given '>') with
              | Some opening, Some closing when closing > opening ->
                  (String.trim (String.sub given 0 opening), String.sub given (opening + 1) (closing - opening - 1))
              | _ -> (given, "")
            in
            fun clues ->
              List.exists (fun known -> email = known || String.ends_with ~suffix:("+" ^ known) email) clues.emails
              || List.exists (fun known -> name = known || String.starts_with ~prefix:(known ^ " ") name) clues.people)
          (if String.starts_with ~prefix:key line then Some (String.trim (String.sub line (String.length key) (String.length line - String.length key))) else None)
    | By_marker { marker } -> Some (fun clues -> List.mem (lower marker) clues.markers)
    | By_check { app } -> Some (fun clues -> List.mem (lower app) clues.apps)
    | By_label { label } -> Some (fun clues -> List.mem (lower label) clues.labels)
    | By_branch { branch } -> Some (fun clues -> List.exists (fun prefix -> String.starts_with ~prefix (lower branch)) clues.branches)
  in
  Option.bind fits (fun fits -> List.find_opt (fun vendor -> fits (clues vendor)) vendors)

let detect metadata : Protocol.attribution =
  let strength : Protocol.signal -> int = function
    | By_author _ -> 0
    | By_trailer _ -> 1
    | By_marker _ -> 2
    | By_check _ -> 3
    | By_label _ -> 4
    | By_branch _ -> 5
  in
  let position vendor =
    let rec from at = function [] -> at | known :: rest -> if known = vendor then at else from (at + 1) rest in
    from 0 vendors
  in
  let contains text part =
    let length = String.length part in
    let rec from at = at + length <= String.length text && (String.sub text at length = part || from (at + 1)) in
    length = 0 || from 0
  in
  let body = String.lowercase_ascii metadata.body in
  let signals : Protocol.signal list =
    (Protocol.By_author { login = metadata.author } :: By_branch { branch = metadata.branch } :: List.map (fun label : Protocol.signal -> By_label { label }) metadata.labels)
    @ List.map (fun app : Protocol.signal -> By_check { app }) metadata.apps
    @ List.concat_map
        (fun message ->
          List.filter_map
            (fun line ->
              let trailer = String.trim line in
              if String.starts_with ~prefix:"co-authored-by:" (String.lowercase_ascii trailer) then Some (Protocol.By_trailer { trailer }) else None)
            (String.split_on_char '\n' message))
        metadata.messages
    @ List.concat_map
        (fun vendor -> List.filter_map (fun marker -> if contains body marker then Some (Protocol.By_marker { marker }) else None) (clues vendor).markers)
        vendors
  in
  let named = List.sort_uniq compare (List.filter_map (fun signal -> Option.map (fun vendor -> (strength signal, position vendor, signal, vendor)) (names signal)) signals) in
  match named with
  | (_, _, signal, vendor) :: _ ->
      { vendor; signal; also = List.filter_map (fun (_, _, other, by) -> if by = vendor && other <> signal then Some other else None) named }
  | [] ->
      {
        vendor = (match metadata.account with App -> Other_bot | Person when String.ends_with ~suffix:"[bot]" metadata.author -> Other_bot | Person -> Human);
        signal = By_author { login = metadata.author };
        also = [];
      }

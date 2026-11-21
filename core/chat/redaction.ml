type secret = { needles : string list }
type refusal = Token_shaped of string | Secret_remains

let unbroken text = String.concat "" (String.split_on_char '\n' (String.concat "" (String.split_on_char '\r' text)))

let secret value =
  let plain = unbroken value in
  let escaped = unbroken (let quoted = Yojson.Safe.to_string (`String value) in String.sub quoted 1 (String.length quoted - 2)) in
  if String.length plain < 8 then None else Some { needles = List.sort_uniq String.compare [ plain; escaped ] }

let occurrences needle text =
  let size = String.length needle and length = String.length text in
  List.filter (fun at -> String.sub text at size = needle) (if size > length then [] else List.init (length - size + 1) Fun.id)

let scrub secrets text =
  let kept = List.filter (fun at -> text.[at] <> '\r' && text.[at] <> '\n') (List.init (String.length text) Fun.id) in
  let positions = Array.of_list kept in
  let stripped = String.init (Array.length positions) (fun at -> text.[positions.(at)]) in
  let spans =
    List.sort compare
      (List.concat_map
         (fun { needles } ->
           List.concat_map
             (fun needle -> List.map (fun at -> (positions.(at), positions.(at + String.length needle - 1))) (occurrences needle stripped))
             needles)
         secrets)
  in
  let merged =
    List.rev
      (List.fold_left
         (fun merged (first, last) ->
           match merged with
           | (start, finish) :: rest when first <= finish + 1 -> (start, max finish last) :: rest
           | _ -> (first, last) :: merged)
         [] spans)
  in
  let buffer = Buffer.create (String.length text) in
  let ended =
    List.fold_left
      (fun from (first, last) ->
        Buffer.add_string buffer (String.sub text from (first - from));
        Buffer.add_string buffer "[redacted]";
        last + 1)
      0 merged
  in
  Buffer.add_string buffer (String.sub text ended (String.length text - ended));
  Buffer.contents buffer

let shapes text =
  let length = String.length text in
  let alnum c = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') in
  let word c = alnum c || c = '_' || c = '-' in
  let upper c = (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') in
  let rec run allowed at = if at < length && allowed text.[at] then run allowed (at + 1) else at in
  let at_prefix at prefix = at + String.length prefix <= length && String.sub text at (String.length prefix) = prefix in
  let rules =
    List.concat_map
      (fun (prefixes, allowed, least, kind) -> List.map (fun prefix -> (prefix, allowed, least, kind)) prefixes)
      [
        ([ "ghp_"; "gho_"; "ghu_"; "ghs_"; "ghr_" ], alnum, 30, "github_token");
        ([ "github_pat_" ], (fun c -> alnum c || c = '_'), 30, "github_token");
        ([ "glpat-" ], word, 20, "gitlab_token");
        ([ "xoxb-"; "xoxp-"; "xoxa-"; "xoxr-"; "xoxs-" ], (fun c -> alnum c || c = '-'), 10, "slack_token");
        ([ "sk-ant-" ], word, 20, "anthropic_key");
        ([ "sk-" ], word, 32, "api_key");
        ([ "sk_live_"; "rk_live_"; "sk_test_"; "rk_test_" ], alnum, 16, "stripe_key");
        ([ "AKIA"; "ASIA" ], upper, 16, "aws_key");
        ([ "AIza" ], word, 35, "google_key");
        ([ "npm_" ], alnum, 36, "npm_token");
        ([ "Bearer " ], (fun c -> alnum c || String.contains "._~+/-=" c), 20, "bearer_token");
      ]
  in
  let jwt at =
    at_prefix at "eyJ"
    &&
    let first = run word at in
    first - at >= 10 && first < length && text.[first] = '.'
    &&
    let second = run word (first + 1) in
    second - first > 10 && second < length && text.[second] = '.' && run word (second + 1) - second > 10
  in
  let found =
    List.concat_map
      (fun at ->
        if at > 0 && word text.[at - 1] then []
        else
          List.filter_map
            (fun (prefix, allowed, least, kind) ->
              if at_prefix at prefix && run allowed (at + String.length prefix) - (at + String.length prefix) >= least then Some kind else None)
            rules
          @ if jwt at then [ "jwt" ] else [])
      (List.init length Fun.id)
  in
  let pem =
    List.exists (fun at -> at_prefix at "-----BEGIN") (List.init length Fun.id)
    && List.exists (fun at -> at_prefix at "PRIVATE KEY-----") (List.init length Fun.id)
  in
  List.sort_uniq String.compare (found @ if pem then [ "private_key" ] else [])

let published secrets (event : Event.t) =
  let fixed = [ "id"; "conversation"; "tag"; "reply_to"; "source"; "through"; "quoted" ] in
  let rec mapped key (json : Yojson.Safe.t) : Yojson.Safe.t =
    match json with
    | `String text when not (List.mem key fixed) -> `String (scrub secrets text)
    | `Assoc fields -> `Assoc (List.map (fun (key, value) -> (key, mapped key value)) fields)
    | `List items -> `List (List.map (mapped key) items)
    | other -> other
  in
  let rec leaves (json : Yojson.Safe.t) =
    match json with
    | `String text -> [ text ]
    | `Assoc fields -> List.concat_map (fun (_, value) -> leaves value) fields
    | `List items -> List.concat_map leaves items
    | `Null | `Bool _ | `Int _ | `Intlit _ | `Float _ -> []
  in
  let scrubbed = mapped "" (Event.to_json event) in
  let texts = leaves scrubbed in
  match
    ( List.concat_map shapes texts,
      List.exists (fun text -> List.exists (fun { needles } -> List.exists (fun needle -> occurrences needle (unbroken text) <> []) needles) secrets) texts,
      Event.of_json scrubbed )
  with
  | shape :: _, _, _ -> Error (`Redaction (Token_shaped shape))
  | [], true, _ | [], false, Error (`Event _) -> Error (`Redaction Secret_remains)
  | [], false, Ok event -> Ok event

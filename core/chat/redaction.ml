type secret = { needles : string list }
type refusal = Token_shaped of string | Secret_remains

type shape =
  | Github_token
  | Gitlab_token
  | Slack_token
  | Anthropic_key
  | Openai_key
  | Stripe_key
  | Aws_key
  | Google_key
  | Npm_token
  | Bearer_token
  | Jwt
  | Private_key
  | Named_secret

type span = { first : int; last : int; shape : shape }

let unbroken text = String.concat "" (String.split_on_char '\n' (String.concat "" (String.split_on_char '\r' text)))

let secret value =
  let plain = unbroken value in
  let escaped = unbroken (let quoted = Yojson.Safe.to_string (`String value) in String.sub quoted 1 (String.length quoted - 2)) in
  if String.length plain < 8 then None else Some { needles = List.sort_uniq String.compare [ plain; escaped ] }

let occurrences needle text =
  let size = String.length needle and length = String.length text in
  let rec matches at k = k = size || (Char.equal text.[at + k] needle.[k] && matches at (k + 1)) in
  let rec from at found = if at > length - size then List.rev found else from (at + 1) (if matches at 0 then at :: found else found) in
  if size = 0 then [] else from 0 []

let replaced text spans =
  let merged =
    List.rev
      (List.fold_left
         (fun merged (first, last) ->
           match merged with
           | (start, finish) :: rest when first <= finish + 1 -> (start, max finish last) :: rest
           | _ -> (first, last) :: merged)
         [] (List.sort compare spans))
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

let scrub secrets text =
  let positions = Dynarray.create () in
  String.iteri (fun at c -> if c <> '\r' && c <> '\n' then Dynarray.add_last positions at) text;
  let positions = Dynarray.to_array positions in
  let stripped = if Array.length positions = String.length text then text else String.init (Array.length positions) (fun at -> text.[positions.(at)]) in
  replaced text
    (List.concat_map
       (fun { needles } ->
         List.concat_map
           (fun needle -> List.map (fun at -> (positions.(at), positions.(at + String.length needle - 1))) (occurrences needle stripped))
           needles)
       secrets)

let spans text =
  let length = String.length text in
  let alnum c = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') in
  let word c = alnum c || c = '_' || c = '-' in
  let upper c = (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') in
  let rec run allowed at = if at < length && allowed text.[at] then run allowed (at + 1) else at in
  let at_prefix at prefix =
    let size = String.length prefix in
    let rec same i = i = size || (Char.equal text.[at + i] prefix.[i] && same (i + 1)) in
    at >= 0 && at + size <= length && same 0
  in
  let rec find_before needle at limit =
    if at + String.length needle > limit then None else if at_prefix at needle then Some at else find_before needle (at + 1) limit
  in
  let find needle at = find_before needle at length in
  let rules =
    List.concat_map
      (fun (prefixes, allowed, least, shape) -> List.map (fun prefix -> (prefix, allowed, least, shape)) prefixes)
      [
        ([ "ghp_"; "gho_"; "ghu_"; "ghs_"; "ghr_" ], alnum, 30, Github_token);
        ([ "github_pat_" ], (fun c -> alnum c || c = '_'), 30, Github_token);
        ([ "glpat-" ], word, 20, Gitlab_token);
        ([ "xoxb-"; "xoxp-"; "xoxa-"; "xoxr-"; "xoxs-"; "xapp-" ], (fun c -> alnum c || c = '-'), 10, Slack_token);
        ([ "sk-ant-" ], word, 20, Anthropic_key);
        ([ "sk-" ], word, 32, Openai_key);
        ([ "sk_live_"; "rk_live_"; "sk_test_"; "rk_test_" ], alnum, 16, Stripe_key);
        ([ "AKIA"; "ASIA" ], upper, 16, Aws_key);
        ([ "AIza" ], word, 35, Google_key);
        ([ "npm_" ], alnum, 36, Npm_token);
      ]
  in
  let prefixed at =
    List.filter_map
      (fun (prefix, allowed, least, shape) ->
        let body = at + String.length prefix in
        match at_prefix at prefix with
        | true when run allowed body - body >= least -> Some { first = at; last = run allowed body - 1; shape }
        | true | false -> None)
      rules
  in
  let bearer at =
    let body = at + 7 in
    match at_prefix at "Bearer " with
    | true when run (fun c -> alnum c || String.contains "._~+/-=" c) body - body >= 20 ->
        [ { first = body; last = run (fun c -> alnum c || String.contains "._~+/-=" c) body - 1; shape = Bearer_token } ]
    | true | false -> []
  in
  let jwt at =
    match at_prefix at "eyJ" with
    | true ->
        let first = run word at in
        let second = run word (first + 1) in
        let third = run word (second + 1) in
        if first - at >= 10 && first < length && text.[first] = '.' && second - first > 10 && second < length && text.[second] = '.' && third - second > 10 then
          [ { first = at; last = third - 1; shape = Jwt } ]
        else []
    | false -> []
  in
  let pem at =
    let block closed =
      [
        {
          first = at;
          last =
            Option.fold ~none:(length - 1)
              ~some:(fun ending -> Option.fold ~none:(length - 1) ~some:(fun dashes -> dashes + 4) (find "-----" (ending + 8)))
              (find "-----END" (closed + 5));
          shape = Private_key;
        };
      ]
    in
    match at_prefix at "-----BEGIN" with
    | false -> []
    | true -> (
        match find "-----" (at + 10) with
        | Some closed when Option.is_some (find_before "PRIVATE KEY" (at + 10) closed) -> block closed
        | Some _ | None -> [])
  in
  let named at =
    let quiet c = c = ' ' || c = '\t' || c = '"' || c = '\'' || c = '\\' in
    let rec back k = if k >= 0 && quiet text.[k] then back (k - 1) else k in
    let rec ahead k = if k < length && quiet text.[k] then ahead (k + 1) else k in
    let rec start k = if k >= 0 && (word text.[k] || text.[k] = '.') then start (k - 1) else k + 1 in
    let valued c = not (String.contains " \t\r\n\"'\\,;(){}[]<>`" c) in
    match
      (text.[at] = '=' || text.[at] = ':')
      && (at + 1 >= length || not (String.contains "=:/" text.[at + 1]))
      && (at = 0 || not (String.contains "=!<>:" text.[at - 1]))
    with
    | false -> []
    | true -> (
        let named_end = back (at - 1) in
        let name_start = start named_end in
        let first = ahead (at + 1) in
        let ended = run valued first in
        let value = String.sub text first (ended - first) in
        let name = if named_end >= name_start then String.uppercase_ascii (String.sub text name_start (named_end - name_start + 1)) else "" in
        match
          String.length value >= 8
          && String.exists (fun c -> c >= '0' && c <= '9') value
          && String.exists (fun c -> (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) value
          && List.exists (fun suffix -> String.ends_with ~suffix name) [ "TOKEN"; "KEY"; "SECRET"; "PASSWORD"; "PASSWD"; "PAT"; "CREDENTIAL"; "CREDENTIALS" ]
        with
        | true -> [ { first; last = ended - 1; shape = Named_secret } ]
        | false -> [])
  in
  let rec scan at found =
    if at >= length then List.rev found
    else
      let here = (if at > 0 && word text.[at - 1] then [] else prefixed at @ jwt at) @ bearer at @ pem at @ named at in
      scan (at + 1) (List.rev_append here found)
  in
  scan 0 []

let shapes text =
  let named = function
    | Github_token -> Some "github_token"
    | Gitlab_token -> Some "gitlab_token"
    | Slack_token -> Some "slack_token"
    | Anthropic_key -> Some "anthropic_key"
    | Openai_key -> Some "api_key"
    | Stripe_key -> Some "stripe_key"
    | Aws_key -> Some "aws_key"
    | Google_key -> Some "google_key"
    | Npm_token -> Some "npm_token"
    | Bearer_token -> Some "bearer_token"
    | Jwt -> Some "jwt"
    | Private_key -> Some "private_key"
    | Named_secret -> None
  in
  let length = String.length text in
  let occurs needle =
    let size = String.length needle in
    let rec same at i = i = size || (Char.equal text.[at + i] needle.[i] && same at (i + 1)) in
    let rec from at = at + size <= length && (same at 0 || from (at + 1)) in
    from 0
  in
  let pem = occurs "-----BEGIN" && occurs "PRIVATE KEY-----" in
  List.sort_uniq String.compare (List.filter_map (fun { shape; _ } -> named shape) (spans text) @ if pem then [ "private_key" ] else [])

let hidden secrets text =
  let rec settled rounds text =
    let scrubbed = scrub secrets text in
    let next = replaced scrubbed (List.map (fun { first; last; _ } -> (first, last)) (spans scrubbed)) in
    if String.equal next text || rounds = 0 then next else settled (rounds - 1) next
  in
  settled 6 text

module Schema_node = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type t = {
    any_of : Derived.Foreign.t list option; [@key "anyOf"] [@option]
    prefix_items : Derived.Foreign.t list option; [@key "prefixItems"] [@option]
    const : string option; [@option]
    format : string option; [@option]
    properties : Derived.Foreign.t Derived.Keyed.t option; [@option]
    items : Derived.Foreign.t option; [@option]
  }
  [@@deriving of_json]

  type tag = { const : string } [@@deriving of_json] [@@disallow_extra_fields]
end

let published secrets (event : Event.t) =
  let rec plain schema =
    match Derived.Foreign.read Schema_node.of_json schema with
    | Ok { any_of = Some cases; _ } -> List.concat_map plain cases
    | Ok node -> [ node ]
    | Error _ -> []
  in
  let rec mapped schema (json : Yojson.Safe.t) : Yojson.Safe.t =
    let cases = Option.fold ~none:[] ~some:plain schema in
    let field pick = List.find_map pick cases in
    let carried constructor =
      List.find_map
        (fun (node : Schema_node.t) ->
          match node.prefix_items with
          | Some (tag :: carried) -> (
              match Derived.Foreign.read Schema_node.tag_of_json tag with
              | Ok { const } when String.equal const constructor -> Some carried
              | Ok _ | Error _ -> None)
          | Some [] | None -> None)
        cases
    in
    let fixed text = List.find_opt (fun (node : Schema_node.t) -> node.const = Some text || node.format = Some "ulid") cases in
    match json with
    | `String text -> Option.fold ~none:(`String (scrub secrets text)) ~some:(fun _ -> json) (fixed text)
    | `List items -> (
        match Option.bind (match items with `String name :: rest -> Some (name, rest) | _ -> None) (fun (name, rest) -> Option.map (fun schemas -> (name, schemas, rest)) (carried name)) with
        | Some (name, schemas, rest) when List.compare_lengths schemas rest = 0 -> `List (`String name :: List.map2 (fun schema -> mapped (Some schema)) schemas rest)
        | Some _ | None -> `List (List.map (mapped (field (fun node -> node.items))) items))
    | other ->
        Derived.Object.map
          (fun (key, value) ->
            let schema = field (fun node -> Option.bind node.properties (fun (Derived.Keyed.Keyed properties) -> List.assoc_opt key properties)) in
            (key, mapped schema value))
          other
  in
  let rec leaves (json : Yojson.Safe.t) =
    match json with
    | `String text -> [ text ]
    | `List items -> List.concat_map leaves items
    | value -> Option.fold ~none:[] ~some:(List.concat_map (fun (_, child) -> leaves child)) (Derived.Object.fields value)
  in
  let scrubbed = mapped (Some (Derived.Foreign.of_json Event.Line.t_jsonschema)) (Event.to_json event) in
  let texts = leaves scrubbed in
  match
    ( List.concat_map shapes texts,
      List.exists (fun text -> List.exists (fun { needles } -> List.exists (fun needle -> occurrences needle (unbroken text) <> []) needles) secrets) texts,
      Event.of_json scrubbed )
  with
  | shape :: _, _, _ -> Error (`Redaction (Token_shaped shape))
  | [], true, _ | [], false, Error (`Event _) -> Error (`Redaction Secret_remains)
  | [], false, Ok event -> Ok event

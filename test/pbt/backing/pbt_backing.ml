open QCheck2

(** A backing as a test can see it: the evidence stays abstract. *)
type seen = Planned of Backing.plan | Keyed

let seen = function Backing.Plan plan -> Planned plan | Key _ -> Keyed
let shown = function Planned Claude -> "Plan Claude" | Planned Chatgpt -> "Plan Chatgpt" | Planned Program -> "Plan Program" | Keyed -> "Key"

(** A field of Codex's auth.json as a generated file has it. *)
type 'a field = Absent | Null | Given of 'a

(** Codex's sign-in mode as written. *)
type mode = Chatgpt_mode | Api_key_mode | Other_mode of string

type auth = { mode : mode field; tokens : (string * string) list field; key : string field; extra : (string * Yojson.Basic.t) list }

let blank text = String.length (String.trim text) = 0

let expected_codex = function
  | None -> Planned Chatgpt
  | Some { mode = Given Api_key_mode; _ } -> Keyed
  | Some { mode = Given (Chatgpt_mode | Other_mode _); _ } -> Planned Chatgpt
  | Some { mode = Absent | Null; tokens = Given _; _ } -> Planned Chatgpt
  | Some { mode = Absent | Null; tokens = Absent | Null; key = Given key; _ } when not (blank key) -> Keyed
  | Some { mode = Absent | Null; tokens = Absent | Null; key = Given _ | Absent | Null; _ } -> Planned Chatgpt

let written { mode; tokens; key; extra } =
  let field name value = function Absent -> [] | Null -> [ (name, `Null) ] | Given given -> [ (name, value given) ] in
  Yojson.Basic.to_string
    (`Assoc
       (extra
       @ field "auth_mode" (function Chatgpt_mode -> `String "chatgpt" | Api_key_mode -> `String "apikey" | Other_mode other -> `String other) mode
       @ field "tokens" (fun pairs -> `Assoc (List.map (fun (name, value) -> (name, `String value)) pairs)) tokens
       @ field "OPENAI_API_KEY" (fun key -> `String key) key))

let word = Gen.(string_size ~gen:(oneof_list [ 'a'; 'k'; '-'; ' '; '0'; 'X' ]) (int_range 0 8))
let field gen = Gen.(oneof_weighted [ (2, pure Absent); (1, pure Null); (3, map (fun given -> Given given) gen) ])

let auth =
  Gen.(
    map4
      (fun mode tokens key extra -> { mode; tokens; key; extra })
      (field (oneof_weighted [ (3, pure Chatgpt_mode); (3, pure Api_key_mode); (1, map (fun other -> Other_mode other) word) ]))
      (field (list_size (int_range 0 3) (pair (oneof_list [ "access_token"; "refresh_token"; "account_id"; "id_token" ]) word)))
      (field (oneof [ word; pure "sk-proj-fake"; pure ""; pure "  " ]))
      (list_size (int_range 0 2) (pair (oneof_list [ "last_refresh"; "agent_identity" ]) (oneof_list [ `Null; `String "x"; `Int 1 ]))))

let codex_case = Gen.(oneof_weighted [ (1, pure `Missing); (1, map (fun text -> `Garbled text) word); (8, map (fun auth -> `Written auth) auth) ])

let codex_text = function `Missing -> None | `Garbled text -> Some ("{" ^ text) | `Written auth -> Some (written auth)
let codex_expected = function `Missing | `Garbled _ -> expected_codex None | `Written auth -> expected_codex (Some auth)
let codex_print case = Option.value ~default:"(no file)" (codex_text case)

let variables = [ "ANTHROPIC_API_KEY"; "ANTHROPIC_AUTH_TOKEN"; "CLAUDE_CODE_USE_BEDROCK"; "CLAUDE_CODE_USE_VERTEX"; "CLAUDE_CODE_OAUTH_TOKEN"; "ANTHROPIC_BASE_URL" ]

let environment =
  Gen.(
    map
      (List.filter_map Fun.id)
      (flatten_list
         (List.map
            (fun name ->
              oneof_weighted
                [
                  (3, pure None);
                  (4, map (fun value -> Some (name, value)) (oneof [ oneof_list [ ""; " "; "0"; "1"; "true"; "TRUE"; " yes "; "on"; "false"; "no"; "sk-ant-fake" ]; word ]));
                ])
            variables)))

let expected_claude environment =
  let value name = List.assoc_opt name environment in
  let given name = Option.fold ~none:false ~some:(fun value -> not (blank value)) (value name) in
  let on name = Option.fold ~none:false ~some:(fun value -> List.mem (String.lowercase_ascii (String.trim value)) [ "1"; "true"; "yes"; "on" ]) (value name) in
  match given "ANTHROPIC_API_KEY" || given "ANTHROPIC_AUTH_TOKEN" || on "CLAUDE_CODE_USE_BEDROCK" || on "CLAUDE_CODE_USE_VERTEX" with
  | true -> Keyed
  | false -> Planned Claude

let print_environment environment = String.concat "; " (List.map (fun (name, value) -> name ^ "=" ^ String.escaped value) environment)

(** A model a project sets up, as [.teaide/model.json] names it. *)
type provider = Codex_on of [ `Missing | `Garbled of string | `Written of auth ] | Claude_on of (string * string) list | Command_on | Anthropic_on | Openai_on | Replay_on

let provider =
  Gen.(
    oneof_weighted
      [
        (4, map (fun case -> Codex_on case) codex_case);
        (4, map (fun environment -> Claude_on environment) environment);
        (1, pure Command_on);
        (1, pure Anthropic_on);
        (1, pure Openai_on);
        (1, pure Replay_on);
      ])

let print_provider = function
  | Codex_on case -> "codex, auth.json " ^ codex_print case
  | Claude_on environment -> "claude, " ^ print_environment environment
  | Command_on -> "command"
  | Anthropic_on -> "anthropic"
  | Openai_on -> "openai"
  | Replay_on -> "replay"

let () =
  let scratch = Filename.temp_dir "teaide-pbt-backing-" "" in
  Unix.putenv "TEAIDE_CONFIG" (Filename.concat scratch "config");
  Unix.putenv "ANTHROPIC_API_KEY" "";
  let project = Filename.concat scratch "project" in
  let codex_home = Filename.concat scratch "codex" in
  List.iter (fun folder -> Sys.mkdir folder 0o755) [ project; Filename.concat project ".teaide"; codex_home ];
  Unix.putenv "CODEX_HOME" codex_home;
  let put file text = Out_channel.with_open_bin file (fun output -> output_string output text) in
  Out_channel.with_open_bin (Filename.concat project "replay.json") (fun output -> output_string output "{}");
  Pbt.run
    [
      Test.make ~name:"Codex's auth.json reads as a plan unless it says an API key, for any file" ~count:(Pbt.count 3000) ~print:codex_print codex_case (fun case ->
          let got = seen (Backing.of_codex_auth (codex_text case)) in
          got = codex_expected case || Test.fail_reportf "read %s, expected %s" (shown got) (shown (codex_expected case)));
      Test.make ~name:"Claude Code reads as a key only by its API key, gateway token, Bedrock or Vertex, for any environment" ~count:(Pbt.count 3000)
        ~print:print_environment environment (fun environment ->
          let got = seen (Backing.of_claude_environment (fun name -> List.assoc_opt name environment)) in
          got = expected_claude environment || Test.fail_reportf "read %s, expected %s" (shown got) (shown (expected_claude environment)));
      Test.make ~name:"a plan answers only its owner: someone else's turn on it is refused, and only a key lets one through" ~count:(Pbt.count 3000)
        ~print:(fun (case, environment, asker) ->
          Printf.sprintf "%s | %s | %s" (codex_print case) (print_environment environment) (match asker with `Owner -> "owner" | `Someone_else -> "someone else"))
        Gen.(triple codex_case environment (oneof_list [ `Owner; `Someone_else ]))
        (fun (case, environment, asker) ->
          List.for_all
            (fun backing ->
              match (seen backing, asker, Backing.answering backing ~asker) with
              | _, `Owner, Ok Its_owner -> true
              | Keyed, `Someone_else, Ok (Others _) -> true
              | Planned plan, `Someone_else, Error refused -> plan = refused && String.length (Backing.owner_only plan ~owner:"Gleb") > 0
              | _, _, (Ok (Its_owner | Others _) | Error _) -> false)
            [ Backing.of_codex_auth (codex_text case); Backing.of_claude_environment (fun name -> List.assoc_opt name environment); Backing.Plan Program; Backing.api ]);
      Test.make ~name:"a model's backing is read where it runs: a plan never yields the key that lets it answer others" ~count:(Pbt.count 400)
        ~print:print_provider provider (fun provider ->
          List.iter (fun name -> Unix.putenv name "") variables;
          (try Sys.remove (Filename.concat codex_home "auth.json") with Sys_error _ -> ());
          let model_json, expected =
            match provider with
            | Codex_on case ->
                Option.iter (put (Filename.concat codex_home "auth.json")) (codex_text case);
                ({|{"provider": "codex"}|}, codex_expected case)
            | Claude_on environment ->
                List.iter (fun (name, value) -> Unix.putenv name value) environment;
                ({|{"provider": "claude"}|}, expected_claude environment)
            | Command_on -> ({|{"provider": "command", "command": "/usr/local/bin/my-model"}|}, Planned Program)
            | Anthropic_on ->
                Unix.putenv "ANTHROPIC_API_KEY" "sk-ant-fake";
                ({|{"provider": "anthropic"}|}, Keyed)
            | Openai_on -> ({|{"provider": "openai", "base_url": "http://localhost:11434/v1", "model": "qwen"}|}, Keyed)
            | Replay_on -> ({|{"provider": "replay", "script": "replay.json"}|}, Keyed)
          in
          put (Filename.concat project ".teaide/model.json") model_json;
          ignore (Trust.grant ~project);
          match Model.read ~project with
          | Error _ -> Test.fail_report "the model did not read"
          | Ok model -> (
              match (Model.backing model, expected) with
              | Key _, Keyed -> true
              | Plan plan, Planned wanted when plan = wanted -> String.length (Backing.only_yours plan) > 0
              | got, _ -> Test.fail_reportf "read %s, expected %s" (shown (seen got)) (shown expected)));
    ]

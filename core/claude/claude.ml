type t = { program : string; model : string option; fallback : string option; effort : string option; off : string list }
type prefix = { file : string; text : string }
type run = { argv : string list; environment : string array; prefix : prefix; input : string }

let of_args ~program args =
  let chosen t flag value =
    match (value, flag) with
    | "", _ -> t
    | value, _ when value.[0] = '-' -> t
    | value, "--model" -> { t with model = Some value }
    | value, "--fallback-model" -> { t with fallback = Some value }
    | value, "--effort" -> { t with effort = Some value }
    | _, _ -> t
  in
  let rec kept t = function
    | (("--model" | "--fallback-model" | "--effort") as flag) :: value :: rest when not (String.starts_with ~prefix:"-" value) -> kept (chosen t flag value) rest
    | arg :: rest ->
        kept
          (Option.fold ~none:t ~some:(fun at -> chosen t (String.sub arg 0 at) (String.sub arg (at + 1) (String.length arg - at - 1))) (String.index_opt arg '='))
          rest
    | [] -> t
  in
  kept { program; model = None; fallback = None; effort = None; off = [] } args

let named t chosen = { t with model = Some chosen }
let without_skills t names = { t with off = names }
let off t = t.off
let model t = t.model
let program t = t.program

let choices t =
  List.concat_map
    (fun (flag, value) -> Option.fold ~none:[] ~some:(fun value -> [ flag; value ]) value)
    [ ("--model", t.model); ("--fallback-model", t.fallback); ("--effort", t.effort) ]

let shown t = (t.program :: "-p" :: choices t)

let transcript history =
  let words (message : Llm.message) =
    String.concat "" (List.map (function Llm.Text text -> text | Image { media; _ } -> "(an image, " ^ media ^ ")") message.parts)
  in
  match history with
  | [ ({ Llm.role = User; _ } as message) ] -> words message
  | history ->
      String.concat "\n\n"
        (List.map (fun (message : Llm.message) -> (match message.role with User -> "## The harness\n\n" | Assistant -> "## You\n\n") ^ words message) history
        @ [ "## You" ])

let argv t file =
  (t.program
   :: [
        "-p";
        "--safe-mode";
        "--setting-sources";
        "";
        "--strict-mcp-config";
        "--disable-slash-commands";
        "--tools";
        "";
        "--no-session-persistence";
        "--exclude-dynamic-system-prompt-sections";
      ])
  @ choices t
  @ [ "--system-prompt-file"; file ]
  @ Streaming.Claude_code.flags

let command t = argv t "<TeaIDE's system prompt>"

let prefix_of ~folder text =
  let text = match text with "" -> "You answer TeaIDE's harness." | text -> text in
  { file = Filename.concat folder (Digest.to_hex (Digest.string text) ^ ".md"); text }

let filtered ~switched environment =
  let passed =
    [
      "PATH"; "HOME"; "USER"; "LOGNAME"; "TMPDIR"; "LANG"; "LANGUAGE"; "TZ";
      "ANTHROPIC_API_KEY"; "ANTHROPIC_AUTH_TOKEN"; "ANTHROPIC_BASE_URL"; "ANTHROPIC_CUSTOM_HEADERS"; "CLAUDE_CODE_OAUTH_TOKEN"; "CLAUDE_CONFIG_DIR";
      "CLAUDE_CODE_USE_BEDROCK"; "CLAUDE_CODE_USE_VERTEX"; "AWS_PROFILE"; "AWS_REGION"; "AWS_ACCESS_KEY_ID"; "AWS_SECRET_ACCESS_KEY"; "AWS_SESSION_TOKEN";
      "ANTHROPIC_VERTEX_PROJECT_ID"; "CLOUD_ML_REGION"; "GOOGLE_APPLICATION_CREDENTIALS";
      "HTTP_PROXY"; "HTTPS_PROXY"; "NO_PROXY"; "ALL_PROXY"; "http_proxy"; "https_proxy"; "no_proxy"; "all_proxy"; "NODE_EXTRA_CA_CERTS"; "SSL_CERT_FILE"; "SSL_CERT_DIR";
    ] in
  Array.of_list
    (List.filter
       (fun binding ->
         let name = Option.fold ~none:binding ~some:(fun at -> String.sub binding 0 at) (String.index_opt binding '=') in
         String.starts_with ~prefix:"LC_" name || List.mem name passed)
       (Array.to_list environment)
    @ List.map (fun name -> name ^ "=1") switched)

let content (message : Llm.message) =
  List.map
    (function
      | Llm.Text text -> `Assoc [ ("type", `String "text"); ("text", `String text) ]
      | Image { media; data } ->
          `Assoc [ ("type", `String "image"); ("source", `Assoc [ ("type", `String "base64"); ("media_type", `String media); ("data", `String data) ]) ])
    message.parts

let run t ~folder ~environment ?stable ~system history =
  let images = List.concat_map (fun (message : Llm.message) -> List.filter (function `Assoc (("type", `String "image") :: _) -> true | _ -> false) (content message)) history in
  let prefix = prefix_of ~folder (Option.value stable ~default:system) in
  {
    argv = (argv t prefix.file @ match images with [] -> [] | _ :: _ -> [ "--input-format"; "stream-json" ]);
    environment = filtered ~switched:[ "CLAUDE_CODE_DISABLE_CLAUDE_MDS"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY" ] environment;
    prefix;
    input =
      (let text = String.concat "\n\n" (List.filter (fun part -> part <> "") [ Option.fold ~none:"" ~some:(fun _ -> system) stable; transcript history ]) in
       match images with
       | [] -> text
       | _ :: _ ->
           Yojson.Safe.to_string
             (`Assoc
               [
                 ("type", `String "user");
                 ("message", `Assoc [ ("role", `String "user"); ("content", `List (`Assoc [ ("type", `String "text"); ("text", `String text) ] :: images)) ]);
               ])
           ^ "\n");
  }

type session =
  | Opening of Native_session.Id.t
  | Resuming of Native_session.Id.t
  | Forking of { parent : Native_session.Id.t; at : string; session : Native_session.Id.t }

type live = { argv : string list; environment : string array; prefix : prefix }

let live t ~folder ~environment ~system ~tools:(command, args) session =
  let prefix = prefix_of ~folder system in
  let id = Native_session.Id.to_string in
  {
    argv =
    (t.program
     :: [
          "-p";
          "--setting-sources";
          "user,project,local";
          "--settings";
          Yojson.Safe.to_string
            (`Assoc
              ([ ("disableAllHooks", `Bool true); ("disableSkillShellExecution", `Bool true) ]
              @ match t.off with [] -> [] | names -> [ ("skillOverrides", `Assoc (List.map (fun name -> (name, `String "off")) names)) ]));
          "--strict-mcp-config";
          "--tools";
          "Skill";
          "--mcp-config";
          Yojson.Safe.to_string
            (`Assoc
              [
                ( "mcpServers",
                  `Assoc [ ("teaide", `Assoc [ ("type", `String "stdio"); ("command", `String command); ("args", `List (List.map (fun arg -> `String arg) args)) ]) ] );
              ]);
          "--allowedTools";
          "mcp__teaide";
          "--permission-prompts";
          "none";
        ])
    @ choices t
    @ [ "--system-prompt-file"; prefix.file; "--input-format"; "stream-json"; "--replay-user-messages" ]
    @ Streaming.Claude_code.flags
    @ (match session with
      | Opening session -> [ "--session-id"; id session ]
      | Resuming session -> [ "--resume"; id session ]
      | Forking { parent; at; session } -> [ "--resume"; id parent; "--fork-session"; "--session-id"; id session; "--resume-session-at"; at ]);
    environment = filtered ~switched:[ "CLAUDE_CODE_DISABLE_AUTO_MEMORY"; "CLAUDE_CODE_DISABLE_BUNDLED_SKILLS" ] environment;
    prefix;
  }

let said history = `Assoc [ ("type", `String "user"); ("message", `Assoc [ ("role", `String "user"); ("content", `List (List.concat_map content history)) ]) ]

open Jsonkit.Primitives
open Derived.Lenient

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

(** Which of the environment a process gets: what Claude Code itself needs, or also what the person's MCP servers may read. *)
type passing = Needed | With_servers

let filtered ?(passing = Needed) ~switched environment =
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
         String.starts_with ~prefix:"LC_" name || List.mem name passed
         ||
         match passing with
         | Needed -> false
         | With_servers -> not (List.exists (fun prefix -> String.starts_with ~prefix name) [ "ANTHROPIC_"; "CLAUDE"; "TEAIDE_" ]))
       (Array.to_list environment)
    @ List.map (fun name -> name ^ "=1") switched)

(** A message on the stdin of a process that reads stream-json. *)
type user = User [@name "user"] [@@deriving to_json] [@@compact_variants]

type line = { type_ : user; [@key "type"] message : Streaming.Block.message } [@@deriving to_json]

let content (message : Llm.message) =
  List.map (function Llm.Text text -> Streaming.Block.text text | Image { media; data } -> Streaming.Block.image ~media data) message.parts

let line blocks = line_to_json { type_ = User; message = { role = User; content = Blocks blocks } }

let run t ~development:(_ : Build.development) ~folder ~environment ?stable ~system history =
  let images =
    List.concat_map
      (fun (message : Llm.message) -> content { message with parts = List.filter (function Llm.Image _ -> true | Text _ -> false) message.parts })
      history
  in
  let prefix = prefix_of ~folder (Option.value stable ~default:system) in
  {
    argv = (argv t prefix.file @ match images with [] -> [] | _ :: _ -> [ "--input-format"; "stream-json" ]);
    environment = filtered ~switched:[ "CLAUDE_CODE_DISABLE_CLAUDE_MDS"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY" ] environment;
    prefix;
    input =
      (let text = String.concat "\n\n" (List.filter (fun part -> part <> "") [ Option.fold ~none:"" ~some:(fun _ -> system) stable; transcript history ]) in
       match images with
       | [] -> text
       | _ :: _ -> Yojson.Basic.to_string (line (Streaming.Block.text text :: images)) ^ "\n");
  }

type session =
  | Opening of Native_session.Id.t
  | Resuming of Native_session.Id.t
  | Forking of { parent : Native_session.Id.t; at : string; session : Native_session.Id.t }

type off = Off [@name "off"] [@@deriving to_json] [@@compact_variants]

module Repository = struct
  type server = { command : string option; [@option] args : string list option; [@option] url : string option [@option] } [@@deriving of_json]
  type file = { servers : server Derived.Keyed.t option [@key "mcpServers"] [@option] } [@@deriving of_json]

  let servers folder =
    let rec folders at =
      match (Sys.file_exists (Filename.concat at ".git"), Filename.dirname at) with
      | true, _ -> [ at ]
      | false, parent when String.equal parent at -> [ at ]
      | false, parent -> at :: folders parent
    in
    let named at =
      match Yojson.Safe.from_file (Filename.concat at ".mcp.json") with
      | exception (Sys_error _ | Yojson.Json_error _) -> []
      | json -> (
          match Derived.read file_of_json json with
          | Ok { servers = Some (Keyed servers) } ->
              List.map
                (fun (name, { command; args; url }) ->
                  (name, String.concat " " (Option.to_list command @ Option.value ~default:[] args @ Option.to_list url)))
                servers
          | Ok { servers = None } | Error _ -> [])
    in
    let within = folders folder in
    List.concat_map named (match Sys.file_exists (Filename.concat (List.hd (List.rev within)) ".git") with true -> within | false -> [ folder ])
end

type sources = Persons_own | Folders_too
type source = User [@name "user"] | Project [@name "project"] | Local [@name "local"] [@@deriving to_json] [@@compact_variants]
type servers = Ours_only | Theirs | Theirs_barring of string list
type hands = Skills_only | Its_own of { secret : string list; fixed : string list }

(** How Claude Code answers for a call no rule covers; the person's own settings may name another. *)
type mode = Asking [@name "default"] [@@deriving to_json] [@@compact_variants]

(** Rules of Claude Code's own on what a call needs. *)
type rules = { ask : string list; mode : mode [@key "defaultMode"] } [@@deriving to_json]

(** The tools of Claude Code's own a live process can have. *)
type tool =
  | Bash [@name "Bash"]
  | Read [@name "Read"]
  | Edit [@name "Edit"]
  | Write [@name "Write"]
  | Notebook_edit [@name "NotebookEdit"]
  | Web_fetch [@name "WebFetch"]
  | Web_search [@name "WebSearch"]
  | Skill [@name "Skill"]
[@@deriving to_json, enumerate] [@@compact_variants]

(** Claude Code's own sandbox for the commands of its shell. *)

type closed = { unread : string list; [@key "denyRead"] unwritten : string list [@key "denyWrite"] } [@@deriving to_json]
type sandbox = { enabled : bool; required : bool; [@key "failIfUnavailable"] unasked : bool; [@key "autoAllowBashIfSandboxed"] filesystem : closed } [@@deriving to_json]

type settings = {
  hooks_off : bool; [@key "disableAllHooks"]
  skill_shells_off : bool; [@key "disableSkillShellExecution"]
  skills : off Derived.Keyed.t option; [@key "skillOverrides"] [@option] [@drop_default]
  barred : string list option; [@key "disabledMcpjsonServers"] [@option] [@drop_default]
  permissions : rules option; [@option] [@drop_default]
  sandbox : sandbox option; [@option] [@drop_default]
}
[@@deriving to_json]

let telling ~environment =
  ( [ "-p"; "--input-format"; "stream-json"; "--output-format"; "stream-json"; "--verbose"; "--setting-sources"; ""; "--strict-mcp-config"; "--tools"; "" ]
    @ [ "--no-session-persistence"; "--settings"; Yojson.Basic.to_string (settings_to_json { hooks_off = true; skill_shells_off = true; skills = None; barred = None; permissions = None; sandbox = None }) ],
    filtered ~switched:[ "CLAUDE_CODE_DISABLE_CLAUDE_MDS"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY" ] environment )

type stdio = Stdio [@name "stdio"] [@@deriving to_json] [@@compact_variants]
type server = { type_ : stdio; [@key "type"] command : string; args : string list } [@@deriving to_json]
type hosted = { teaide : server } [@@deriving to_json]
type mcp = { servers : hosted [@key "mcpServers"] } [@@deriving to_json]
type live = { argv : string list; environment : string array; prefix : prefix }

let live t ~folder ~settings ~environment ~system ~servers ~hands ~tools:(command, args) session =
  let prefix = prefix_of ~folder system in
  let id = Native_session.Id.to_string in
  {
    argv =
    (t.program
     :: [
          "-p";
          "--setting-sources";
          String.concat "," (List.map (fun source -> Derived.Word.said source_to_json source) (match settings with Persons_own -> [ User ] | Folders_too -> [ User; Project; Local ]));
          "--settings";
          Yojson.Basic.to_string
            (settings_to_json
               {
                 hooks_off = true;
                 skill_shells_off = true;
                 skills = (match t.off with [] -> None | names -> Some (Keyed (List.map (fun name -> (name, Off)) names)));
                 barred = (match servers with Ours_only | Theirs -> None | Theirs_barring names -> Some names);
                 permissions =
                   (match
                      ((match servers with Ours_only | Theirs -> [] | Theirs_barring _ -> [ "mcp__*" ])
                      @ (match hands with Skills_only -> [] | Its_own { secret; _ } -> List.concat_map (fun path -> [ "Read(/" ^ path ^ ")"; "Read(/" ^ path ^ "/**)" ]) secret), servers, hands)
                    with
                   | [], Ours_only, Skills_only -> None
                   | ask, _, _ -> Some { ask; mode = Asking });
                 sandbox =
                   (match hands with
                   | Skills_only -> None
                   | Its_own { secret; fixed } -> Some { enabled = true; required = true; unasked = true; filesystem = { unread = secret; unwritten = fixed } });
               });
          "--tools";
          String.concat "," (List.map (Derived.Word.said tool_to_json) (match hands with Skills_only -> [ Skill ] | Its_own _ -> all_of_tool));
          "--mcp-config";
          Yojson.Basic.to_string (mcp_to_json { servers = { teaide = { type_ = Stdio; command; args } } });
          "--allowedTools";
          "mcp__teaide";
        ])
    @ (match servers with Ours_only -> [ "--strict-mcp-config" ] | Theirs | Theirs_barring _ -> [])
    @ (match (servers, hands) with Ours_only, Skills_only -> [] | (Theirs | Theirs_barring _), _ | Ours_only, Its_own _ -> [ "--permission-prompt-tool"; "stdio" ])
    @ choices t
    @ [ "--system-prompt-file"; prefix.file; "--input-format"; "stream-json"; "--replay-user-messages" ]
    @ Streaming.Claude_code.flags
    @ (match session with
      | Opening session -> [ "--session-id"; id session ]
      | Resuming session -> [ "--resume"; id session ]
      | Forking { parent; at; session } -> [ "--resume"; id parent; "--fork-session"; "--session-id"; id session; "--resume-session-at"; at ]);
    environment =
      filtered
        ~passing:(match (servers, hands) with Ours_only, Skills_only -> Needed | (Theirs | Theirs_barring _), _ | Ours_only, Its_own _ -> With_servers)
        ~switched:([ "CLAUDE_CODE_DISABLE_AUTO_MEMORY"; "CLAUDE_CODE_DISABLE_BUNDLED_SKILLS" ] @ match hands with Skills_only -> [] | Its_own _ -> [ "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS" ])
        environment;
    prefix;
  }

let own_tool name =
  let prefix = "mcp__teaide__" in
  if String.starts_with ~prefix name then String.sub name (String.length prefix) (String.length name - String.length prefix) else name

let said history = line (List.concat_map content history)

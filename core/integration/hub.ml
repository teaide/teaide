open Jsonkit.Primitives

type problem =
  | Unknown_integration of string [@name "unknown_integration"]
  | Unavailable of string [@name "unavailable"]
  | Untrusted of string [@name "untrusted"]
  | Needs_login of { integration : string; url : string } [@name "needs_login"]
  | Needs_secrets of { integration : string; variables : string list } [@name "needs_secrets"]
  | Not_waiting of string [@name "not_waiting"]
  | Unknown_call of string [@name "unknown_call"]
  | Bad_argument of string [@name "bad_argument"]
  | Not_built of string [@name "not_built"]
  | Not_listening [@name "not_listening"]
  | Not_opened of int [@name "not_opened"]
  | Unwritable of string [@name "unwritable"]
  | Crashed of string [@name "crashed"]
  | Not_needed of { integration : string; variable : string } [@name "not_needed"]
[@@deriving to_json] [@@compact_variants]

type error =
  [ `Config of Config.error [@name "config"]
  | `Client of Client.error [@name "client"]
  | `Http of Http.error [@name "http"]
  | `Oauth of Oauth.error [@name "oauth"]
  | `Keychain of Keychain.error [@name "keychain"]
  | `Vault of Vault.error [@name "vault"]
  | `Openapi of Openapi.error [@name "openapi"]
  | `Yaml of Yaml.error [@name "yaml"]
  | `Hub of problem [@name "hub"] ]
[@@deriving to_json] [@@compact_variants]

(** An integration as its source [integrations] gives it to a widget. *)
module Summary = struct
  type link =
    | Off [@name "off"]
    | Starting [@name "starting"]
    | Needs_secrets of { variables : string list } [@name "needs_secrets"]
    | Needs_auth of { url : string } [@name "needs_auth"]
    | Authorizing of { url : string } [@name "authorizing"]
    | Ready [@name "ready"]
    | Failed of { error : error } [@name "failed"]
    | Restarting of { error : error; tries : int; retry_in : float } [@name "restarting"]
  [@@deriving to_json] [@@compact_variants]

  (** A tool as the summary lists it. *)
  type tool = { name : string; about : string; access : string; form : Derived.Foreign.t list } [@@deriving to_json]

  type t = {
    name : string;
    title : string;
    category : string;
    mode : string;
    modes : string list;
    link : link;
    module_ : string; [@key "module"]
    notes : string list;
    needs : string list;
    reach : string;
    docs : string;
    tools : tool list;
  }
  [@@deriving to_json]
end

(** What a core's tools answer when asked for a tool they do not have. *)
type unknown = Unknown_tool [@name "unknown_tool"] | Not_allowed [@name "not_allowed"] [@@deriving to_json] [@@compact_variants]

type unknown_tool = { code : unknown; tool : string } [@@deriving to_json]

(** What a tool's server said went wrong, where it is one of ours. *)
module Failure = struct
  type code = Version_conflict [@name "version_conflict"] [@@deriving of_json] [@@compact_variants]
  type file = { path : string; version : string } [@@deriving of_json] [@@disallow_extra_fields]
  type conflict = { code : code; id : file } [@@deriving of_json] [@@disallow_extra_fields]
  type problem = { problem : Derived.Foreign.t } [@@deriving json] [@@disallow_extra_fields]
end

(** A source's value when it has none: why. *)
type unread = { error : Derived.Foreign.t } [@@deriving to_json]

(** What other programs write, read for what fits. *)
module Theirs = struct
  open Derived.Lenient

  (** What a tool takes, as its JSON Schema says it, read for the tool's own page. *)
  type taken = { required : string list option; [@option] properties : Derived.Foreign.t Derived.Keyed.t option [@option] } [@@deriving of_json]

  (** One argument of a tool, as its JSON Schema says it. *)
  type argument = { type_ : string option; [@key "type"] [@option] description : string option [@option] } [@@deriving of_json]

  (** The tokens of a login, which nothing the core reports may contain. *)
  type tokens = { access_token : string option; [@option] refresh_token : string option; [@option] client_secret : string option [@option] }
  [@@deriving of_json]
end

(** The pictures of an answer, which a model is told the size of instead of their bytes. *)
type pictured = { images : Derived.Foreign.t list } [@@deriving json]

(** A picture's bytes, in base64. *)
type picture = { data : string } [@@deriving of_json]

(** How large a picture is. *)
type sized = { bytes : int } [@@deriving to_json]

(** What a connected integration offers. *)
type service =
  | Mcp of { client : Client.t; tools : Client.tool list }
  | Rest of Openapi.t  (** An HTTP API from its OpenAPI description. *)
  | Core of {
      tools : Client.tool list;
      touches : string -> Yojson.Safe.t -> Touch.t;
      serve : string -> Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t;
    }
      (** Tools the core answers itself, in this process. *)

(** Where one integration's connection stands. *)
type link =
  | Off
  | Starting
  | Needs_secrets of string list  (** Variables set neither in the environment nor in the Keychain. *)
  | Needs_auth of { login : Oauth.flow; server : string }  (** [server] is the MCP URL the tokens are for. *)
  | Authorizing of { login : Oauth.flow; server : string }  (** The browser was opened at the login. *)
  | Ready of { service : service; device : Device.t }
  | Failed of error
  | Restarting of { error : error; tries : int; retry_in : float }
      (** Its server ended; it starts again in [retry_in] s, the [tries]th time in a row. *)

(** Where an integration comes from: the project's integrations file (or the core itself), or an installed app that
    brings its server, which starts in the app's own folder. *)
type origin = Configured | Brought of { folder : string; keeps : string }

(** One integration: its configuration, where it comes from, its link, the attempt that may change it, its restarts in
    a row, and what the core says on its card. *)
type entry = {
  mutable config : Config.t;
  origin : origin;
  mutable link : link;
  mutable attempt : int;
  mutable tries : int;
  mutable notes : string list;
}

(** A server an installed app brings: the integration it serves as, its title, how it is reached, the secrets it
    needs, the folder it starts in and the folder its secrets are kept in. *)
type brought = { name : string; title : string; transport : Config.transport; needs : string list; folder : string; keeps : string }

let vault entry = match entry.origin with Configured -> Vault.Keychain | Brought { keeps; _ } -> Vault.Folder keeps

type absent = Connecting of string | Switched_off of string | Held of string | Unlinked of { title : string; report : string }

(** A call of a program bound to the integration that answers it: what the consent card shows, and the call itself. *)
type bound = {
  integration : string;
  tool : string;
  arguments : Yojson.Safe.t;
  access : Client.access;
  side : [ `Demo | `Live ];  (** A demo integration answers from made-up data. *)
  answered_by : [ `Core | `Server ];
      (** The core answers the call on this machine ([Hub.host]), or an integration's own server (MCP, OpenAPI). *)
  touches : Touch.t;  (** What the call opens of the person's files, checked by {!gated} when it runs. *)
  run : unit -> (Value.t, Value.t) result Lwt.t;
}

(** A tool the core answers itself: what it offers, what a call opens of the person's files, and how it answers. *)
type served = { tool : Client.tool; touches : Yojson.Safe.t -> Touch.t; serve : Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t }

let served tool ~touches serve = { tool; touches; serve }
let offered (served : served) = served.tool

let typed ?answer ~name ~about ~touches access (arguments : _ Derived.arguments) serve =
  {
    tool =
      { name; about; access; schema = Derived.declared arguments.schema; answer = Option.map (fun schema -> Schema.of_json (Derived.declared schema)) answer };
    touches = (fun given -> Result.fold ~ok:touches ~error:(fun _ -> Touch.Nothing) (Refusal.given name arguments given));
    serve = (fun given -> Result.fold ~ok:(fun read -> serve read ~given) ~error:Lwt.return_error (Refusal.given name arguments given));
  }

(** Who a call runs for: where its paths are placed, and how the person is asked before a private read. *)
type guard = { ground : Shell_reach.ground; ask : Touch.asked -> Touch.answer Lwt.t }

let guarding = Lwt.new_key ()
let guarded guard run = Lwt.with_value guarding (Some guard) run

(** The folder a tool runs in, as one that takes [cwd] declares and is given it. *)
type sited = { cwd : string option [@option] [@drop_default] } [@@deriving json]

type placeable = { cwd : Derived.Foreign.t option [@option] } [@@deriving of_json]
type taking = { properties : placeable } [@@deriving of_json]

let siting = Lwt.new_key ()
let working_in folder run = Lwt.with_value siting (Some folder) run

(** Whether the owner's own call is still running: work it leaves behind is no longer theirs. *)
type lasting = Calling | Answered

let owning = Lwt.new_key ()

let owners_own run =
  let lasting = ref Calling in
  Lwt.finalize (fun () -> Lwt.with_value owning (Some lasting) run) (fun () ->
      lasting := Answered;
      Lwt.return_unit)

let checked ~project touch ~refused run =
  let guard =
    Option.value (Lwt.get guarding)
      ~default:{ ground = { home = Option.value ~default:Filename.dir_sep (Sys.getenv_opt "HOME"); projects = [ project ] }; ask = (fun _ -> Lwt.return Touch.Declined) }
  in
  Option.fold ~none:run
    ~some:(fun asked () -> Lwt.bind (guard.ask asked) (function Touch.Allowed -> run () | Declined -> Lwt.return_error refused))
    (Touch.asked guard.ground touch) ()

let gated ~project (served : served) arguments =
  let refused = (unknown_tool_to_json { code = Not_allowed; tool = served.tool.name } :> Yojson.Safe.t) in
  match (served.touches arguments, Option.map ( ! ) (Lwt.get owning), Lwt.get guarding) with
  | Touch.(Ssh_hosts | Host_place _), Some Calling, _ -> served.serve arguments
  | Touch.(Ssh_hosts | Host_place _), (None | Some Answered), None ->
      Lwt.return_error (Failure.problem_to_json { problem = Foreign (Protocol.problem_to_json Owner_only) } :> Yojson.Safe.t)
  | touch, _, _ -> checked ~project touch ~refused (fun () -> served.serve arguments)

(** A source a widget listens to: one tool of one integration, with its arguments. *)
type source = { integration : string; tool : string; arguments : Yojson.Safe.t }

(** Why a tool cannot be reached, with what was asked for. *)
type missing = No_integration of string | Not_connected of string | No_tool of { integration : string; tool : string }

(** A tool as a widget reaches it: its integration's title, the module and function it is called through, and what MCP says of it. *)
type reach = { title : string; module_name : string; call : string; tool : Client.tool }

type unconnected = { name : string; title : string; category : string; module_name : string; standing : standing }
and standing = Demo_double | No_calls

(** How a source's reading stands: under way, or done and due again at a time. *)
type reading = Under_way | Due of float

(** Whether anyone is there to see what the sources say. *)
type attention = Watched | Unwatched

type t = {
  project : string;
  path : string list;
  file : string;
  mutable entries : entry list;
  control : Device.t list;
  cache : (string, Yojson.Safe.t) Hashtbl.t;
  wanted : (string, source) Hashtbl.t;
  readings : (string, reading) Hashtbl.t;
  mutable attention : attention;
  generation : int ref;
  signal : unit Lwt_condition.t;
  origin : string Lwt.t;
  listening : string Lwt.u;
}

let said (error : error) =
  match error with
  | `Config (Config.Unset_variables variables) -> "set " ^ String.concat ", " variables ^ " first, in the environment or the Keychain."
  | `Config (Config.Unknown_transport transport) -> Printf.sprintf "TeaIDE does not know the transport %s." transport
  | `Config (Config.Unknown_auth auth) -> Printf.sprintf "TeaIDE does not know the sign-in kind %s." auth
  | `Config Config.No_transport -> "its entry says no way to run it."
  | `Config Config.No_list -> "the integrations file has no list of integrations."
  | `Config (Config.Unknown_integration name) | `Hub (Unknown_integration name) -> Printf.sprintf "there is no integration %s." name
  | `Config (Config.Unknown_use side) -> Printf.sprintf "TeaIDE does not know the side %s." side
  | `Client (Client.Missing_program program) -> Printf.sprintf "the program %s is neither on the PATH nor next to TeaIDE." program
  | `Client Client.Closed -> "its server stopped."
  | `Client Client.Silent -> "its server did not answer in time."
  | `Client (Client.Unauthorized _) -> "its server asks you to sign in again: open Integrations and press Connect."
  | `Client Client.Forbidden -> "its server refused access."
  | `Client (Client.Status status) -> Printf.sprintf "its server answered HTTP %d." status
  | `Client Client.Malformed -> "its server answered something TeaIDE cannot read."
  | `Client (Client.Server { code; message }) -> Printf.sprintf "its server said: %s (error %d)." message code
  | `Client Client.No_endpoint -> "its server never said where to send calls."
  | `Client (Client.Tool_failed { text; _ }) -> Option.fold ~none:"the tool failed." ~some:(Printf.sprintf "the tool said: %s") (Derived.Words.spoken (Some text))
  | `Client (Client.Exited { code; said }) ->
      Option.fold
        ~none:(Printf.sprintf "its server's program ended with code %d." code)
        ~some:(Printf.sprintf "its server's program ended with code %d: %s" code)
        (Derived.Words.spoken (Some said))
  | `Http (Http.Unreachable reason) -> Printf.sprintf "the network request failed: %s" reason
  | `Oauth (Oauth.No_server issuer) -> Printf.sprintf "%s names no sign-in server." issuer
  | `Oauth (Oauth.No_pkce issuer) -> Printf.sprintf "%s offers no secure sign-in (PKCE with S256)." issuer
  | `Oauth (Oauth.No_client issuer) -> Printf.sprintf "%s registers no apps on the fly, and none is set up for it." issuer
  | `Oauth (Oauth.Refused { endpoint; status; code }) ->
      Printf.sprintf "%s refused the sign-in (HTTP %d%s)." endpoint status (Option.fold ~none:"" ~some:(fun code -> ", " ^ code) code)
  | `Oauth (Oauth.Malformed url) -> Printf.sprintf "%s answered something TeaIDE cannot read." url
  | `Oauth (Oauth.Denied code) -> Printf.sprintf "the sign-in was denied (%s)." code
  | `Oauth (Oauth.Wrong_issuer issuer) -> Printf.sprintf "the sign-in came back from %s, not from the server asked." issuer
  | `Keychain (Keychain.Unavailable reason) -> Printf.sprintf "the Keychain tool did not start: %s" reason
  | `Keychain (Keychain.Missing place) -> Printf.sprintf "there is no login Keychain at %s." place
  | `Keychain Keychain.Turned_off -> "the Keychain is turned off on this machine (TEAIDE_KEYCHAIN=off)."
  | `Keychain (Keychain.Refused code) -> Printf.sprintf "the Keychain refused it (security exited with %d)." code
  | `Keychain (Keychain.Unsafe_account account) -> Printf.sprintf "the account name %s cannot be given to the Keychain." account
  | `Vault (Vault.Unreadable { path; report }) -> Printf.sprintf "%s could not be read: %s" path report
  | `Vault (Vault.Unwritable { path; report }) -> Printf.sprintf "%s could not be written: %s" path report
  | `Openapi (Openapi.Unreadable path) -> Printf.sprintf "the API description %s could not be read." path
  | `Openapi (Openapi.Not_fetched { url; status }) -> Printf.sprintf "%s answered HTTP %d." url status
  | `Openapi (Openapi.Unsupported version) -> Printf.sprintf "the API description is neither OpenAPI 3 nor Swagger 2.0 (it says %s)." version
  | `Openapi (Openapi.Rejected reason) -> Printf.sprintf "teagent refused the API description: %s" reason
  | `Yaml (Yaml.Unclosed line) -> Printf.sprintf "the YAML on line %d never closes." line
  | `Yaml (Yaml.Unexpected line) -> Printf.sprintf "the YAML on line %d does not fit where it stands." line
  | `Yaml (Yaml.Unknown_alias alias) -> Printf.sprintf "the YAML alias %s names no anchor before it." alias
  | `Hub (Unavailable integration) -> Printf.sprintf "%s is not connected." integration
  | `Hub (Untrusted integration) -> Printf.sprintf "%s waits until its owner lets TeaIDE run code from this folder." integration
  | `Hub (Needs_login { integration; _ }) -> Printf.sprintf "%s needs you to sign in: open Integrations and press Connect." integration
  | `Hub (Needs_secrets { integration; variables }) -> Printf.sprintf "%s needs %s: set them in Integrations." integration (String.concat ", " variables)
  | `Hub (Not_waiting integration) -> Printf.sprintf "%s is not waiting for a sign-in." integration
  | `Hub (Unknown_call call) -> Printf.sprintf "there is no call %s." call
  | `Hub (Bad_argument reason) -> Printf.sprintf "the call got an argument of another shape: %s" reason
  | `Hub (Not_built reason) -> Printf.sprintf "teagent refused the generated module: %s" reason
  | `Hub Not_listening -> "TeaIDE does not know where it listens, so the sign-in cannot come back."
  | `Hub (Not_opened code) -> Printf.sprintf "the browser did not open (open exited with %d)." code
  | `Hub (Unwritable reason) -> Printf.sprintf "the integrations file could not be read or written: %s" reason
  | `Hub (Crashed reason) -> Printf.sprintf "TeaIDE failed: %s" reason
  | `Hub (Not_needed { integration; variable }) -> Printf.sprintf "%s does not need %s." integration variable

let problem ~integration ~tool (error : error) : Protocol.problem =
  let told text = Option.value (Derived.Words.spoken (Some text)) ~default:(said error) in
  match error with
  | `Hub (Unknown_integration integration) -> Integration_unknown { integration }
  | `Hub (Unavailable integration) -> Integration_unavailable { integration }
  | `Hub (Untrusted integration) -> Folder_untrusted { integration }
  | `Hub (Needs_login { integration; url }) -> Integration_needs_login { integration; url }
  | `Hub (Needs_secrets { integration; variables }) -> Integration_needs_secrets { integration; variables }
  | `Client (Client.Tool_failed { error = `Null; text }) -> Tool_failed { integration; tool; report = told text }
  | `Client (Client.Tool_failed { error = detail; text }) -> (
      match (Derived.read Failure.conflict_of_json detail, Derived.read Failure.problem_of_json detail) with
      | Ok { code = Version_conflict; id = { path; version } }, _ -> Version_conflict { path; version }
      | Error _, Ok { problem } ->
          Result.value ~default:(Protocol.Tool_failed { integration; tool; report = told text }) (Protocol.problem_parsed (Derived.Foreign.given problem))
      | Error _, Error _ -> Tool_failed { integration; tool; report = told text })
  | other -> Tool_failed { integration; tool; report = said other }

let near executable =
  let rec build dir =
    if String.starts_with ~prefix:"_build" (Filename.basename dir) then Some (List.fold_left Filename.concat dir [ "install"; "default"; "bin" ])
    else if Filename.dirname dir = dir then None
    else build (Filename.dirname dir)
  in
  let real = match Unix.realpath executable with real -> real | exception Unix.Unix_error _ -> executable in
  List.fold_left
    (fun kept dir -> if List.mem dir kept then kept else kept @ [ dir ])
    []
    (List.concat_map (fun program -> let dir = Filename.dirname program in dir :: Option.to_list (build dir)) [ executable; real ])

let reserved =
  [
    "Bus"; "Widget"; "Feed"; "Auto"; "GitHubKit"; "Action"; "Desktop"; "Layer"; "Scheme"; "Canvas"; "Live"; "Main"; "Agent"; "Basics"; "List"; "Maybe"; "Result"; "String"; "Char"; "Tuple"; "Dict";
    "Set"; "Array"; "Platform"; "Task"; "Json"; "Debug"; "Time"; "Random"; "Http"; "Html"; "Svg"; "Browser"; "Url"; "Parser"; "Bitwise";
  ]

let module_name name =
  let joined =
    String.concat "" (List.map String.capitalize_ascii (String.split_on_char '_' (String.map (fun c -> if c = '-' then '_' else c) name)))
  in
  if List.mem joined reserved then joined ^ "Tools" else joined

let function_name tool =
  let words =
    List.filter (fun word -> word <> "") (String.split_on_char '_' (String.map (fun c -> if c = '-' || c = '.' then '_' else c) tool))
  in
  let joined = String.concat "" (List.mapi (fun i word -> if i = 0 then String.uncapitalize_ascii word else String.capitalize_ascii word) words) in
  match Elm_source.Lower.of_string joined with Error (`Lower (Reserved _)) -> joined ^ "_" | Ok _ | Error (`Lower (Misshaped _)) -> joined

let relinked t entry link =
  entry.link <- link;
  incr t.generation;
  Lwt_condition.broadcast t.signal ()

let called ~project client ~integration ~tool ~cause arguments =
  let attributes = [ ("teaide.integration", `String integration); ("teaide.tool", `String tool) ] in
  let refused = (unknown_tool_to_json { code = Not_allowed; tool } :> Yojson.Safe.t) in
  checked ~project (Touch.named arguments)
    ~refused:(`Client (Client.Tool_failed { text = "the person did not allow " ^ integration ^ "." ^ tool ^ " to read this"; error = refused }))
    (fun () ->
      Telemetry.Span.lwt ~measure:{ histogram = Integration_call; attributes } Nested
        ("integration.call " ^ integration ^ "." ^ tool)
        (("teaide.cause", `String cause) :: attributes)
        (fun span ->
          Lwt.map (Telemetry.Span.outcome span (fun error -> Yojson.Basic.to_string (error_to_json error))) (Client.call client tool arguments)))

let fetch t name (source : source) =
  let kept value =
    if Hashtbl.find_opt t.cache name <> Some value then begin
      Hashtbl.replace t.cache name value;
      Lwt_condition.broadcast t.signal ()
    end
  in
  let access tools = List.find_map (fun (known : Client.tool) -> if known.name = source.tool then Some known.access else None) tools in
  match List.find_opt (fun entry -> entry.config.name = source.integration) t.entries with
  | Some { link = Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ }; _ } when access tools <> Some Client.Reads ->
      Lwt.return (kept (unread_to_json { error = Foreign (string_to_json "not_readable") } :> Yojson.Safe.t))
  | Some { link = Ready { service = Mcp { client; _ }; _ }; _ } ->
      Lwt.map
        (fun result ->
          kept
            (Result.fold ~ok:Fun.id
               ~error:(fun error ->
                 (unread_to_json
                    {
                      error =
                        (match error with
                        | `Client (Client.Tool_failed { error = `Null; text }) -> Foreign (string_to_json text)
                        | `Client (Client.Tool_failed { error; _ }) -> Derived.Foreign.taken error
                        | other -> Foreign (error_to_json other));
                    }
                   :> Yojson.Safe.t))
               result))
        (called ~project:t.project client ~integration:source.integration ~tool:source.tool ~cause:"feed" source.arguments)
  | Some { link = Ready { service = Core { serve; _ }; _ }; _ } ->
      Lwt.map (fun result -> kept (Result.fold ~ok:Fun.id ~error:(fun error -> (unread_to_json { error = Derived.Foreign.taken error } :> Yojson.Safe.t)) result)) (serve source.tool source.arguments)
  | Some { link = Off | Failed _; _ } | None ->
      Lwt.return (kept (unread_to_json { error = Foreign (error_to_json (`Hub (Unavailable source.integration))) } :> Yojson.Safe.t))
  | Some { link = Starting | Restarting _ | Needs_secrets _ | Needs_auth _ | Authorizing _ | Ready { service = Rest _; _ }; _ } -> Lwt.return_unit

let taken t name source =
  match Hashtbl.find_opt t.readings name with
  | Some Under_way -> Lwt.return_unit
  | Some (Due _) | None ->
      let started = Unix.gettimeofday () in
      Hashtbl.replace t.readings name Under_way;
      Lwt.finalize
        (fun () -> fetch t name source)
        (fun () ->
          let ended = Unix.gettimeofday () in
          Hashtbl.replace t.readings name (Due (ended +. (9. *. (ended -. started))));
          Lwt.return_unit)

let reread t =
  let now = Unix.gettimeofday () in
  List.iter
    (fun (name, source) ->
      match Hashtbl.find_opt t.readings name with
      | Some (Due at) when at > now -> ()
      | Some (Under_way | Due _) | None -> Lwt.async (fun () -> taken t name source))
    (List.of_seq (Hashtbl.to_seq t.wanted))

let attention t = t.attention

let attend t attention =
  match (t.attention, attention) with
  | Unwatched, Watched ->
      t.attention <- Watched;
      reread t
  | (Watched | Unwatched), _ -> t.attention <- attention

let own =
  [ "workspace"; "files"; "git"; "lsp"; "terminal"; "tests"; "ocaml"; "http"; "debug"; "telemetry"; "agents"; "code"; "design"; "layout"; "os"; "node"; "onboarding"; "capabilities" ]

let admitted ~project (configs : Config.t list) =
  let built (config : Config.t) =
    match (Build.current, config.use) with
    | Release, Demo _ when not (List.mem config.name own) -> { config with use = Off }
    | Release, (Demo _ | Live _ | Off | Held) | Development _, _ -> config
  in
  let configs = List.map built configs in
    (match Trust.standing ~project with
    | Trusted -> configs
    | Untrusted _ ->
        List.map
          (fun (config : Config.t) ->
            match config.use with
            | (Demo (Ok (Stdio { command = "teaide-mcp"; args = [ name ]; _ })) | Live (Ok (Stdio { command = "teaide-mcp"; args = [ name ]; _ })))
              when name = config.name && List.mem name Trust.inert ->
                config
            | Demo _ | Live _ -> { config with use = Held }
            | Off | Held -> config)
          configs)

let environment ~project name =
  Option.fold
    ~none:(match name with "WORKSPACE_DIR" -> Some project | _ -> None)
    ~some:Option.some
    (Option.bind (Sys.getenv_opt name) (function "" -> None | value -> Some value))

let configured t =
  match Yojson.Safe.from_file t.file with
  | exception (Sys_error _ | Yojson.Json_error _) -> Lwt.return []
  | json ->
      let unset =
        List.sort_uniq compare
          (List.concat_map
             (fun (config : Config.t) ->
               match config.use with
               | Demo (Error (`Config (Unset_variables names))) | Live (Error (`Config (Unset_variables names))) -> names
               | Demo (Ok (Http { credential = Unset name; _ } | Sse { credential = Unset name; _ }))
               | Live (Ok (Http { credential = Unset name; _ } | Sse { credential = Unset name; _ })) ->
                   [ name ]
               | Demo _ | Live _ | Off | Held -> [])
             (Result.value ~default:[] (Config.parse ~lookup:(environment ~project:t.project) json)))
      in
      Lwt.map
        (fun found ->
          admitted ~project:t.project
          @@ Result.value ~default:[]
               (Config.parse
               ~lookup:(fun name -> Option.fold ~none:(Option.join (List.assoc_opt name found)) ~some:Option.some (environment ~project:t.project name))
               json))
        (Lwt_list.map_s
           (fun name -> Lwt.map (fun found -> (name, Result.value ~default:None found)) (Keychain.find ("secret:" ^ name)))
           unset)

let resolved t vault (env : (string * Config.piece list) list) =
  let named = List.sort_uniq compare (List.concat_map (fun (_, pieces) -> List.filter_map (function Config.Secret name -> Some name | Text _ -> None) pieces) env) in
  Lwt.map
    (fun found ->
      let missing = List.filter_map (function name, Ok None -> Some name | _, (Ok (Some _) | Error _) -> None) found in
      match (List.find_map (function _, Error error -> Some error | _, Ok _ -> None) found, missing) with
      | Some error, _ -> Error error
      | None, _ :: _ -> Error (`Missing missing)
      | None, [] ->
          let secret name = Option.bind (List.assoc_opt name found) (fun found -> Option.join (Result.to_option found)) in
          Ok
            (List.map
               (fun (key, pieces) ->
                 let text = String.concat "" (List.map (function Config.Text text -> text | Secret name -> Option.value ~default:"" (secret name)) pieces) in
                 (key, match List.filter_map (function Config.Secret name -> Some name | Text _ -> None) pieces with [] -> Client.Plain text | _ :: _ -> Client.Hidden text))
               env))
    (Lwt_list.map_s
       (fun name ->
         Option.fold
           ~none:(Lwt.map (fun found -> (name, found)) (Vault.find vault ("secret:" ^ name)))
           ~some:(fun value -> Lwt.return (name, Ok (Some value)))
           (environment ~project:t.project name))
       named)

let withheld t = List.sort_uniq compare (List.concat_map (fun entry -> entry.config.live.needs) t.entries)

let clipped text limit =
  if String.length text <= limit then text
  else
    let rec boundary i = if i > 0 && Char.code text.[i] land 0xC0 = 0x80 then boundary (i - 1) else i in
    String.sub text 0 (boundary limit) ^ "…"

let generated (config : Config.t) (tools : (Client.tool * Yojson.Safe.t option) list) =
  let described ((tool : Client.tool), example) =
    let taken = Result.value ~default:{ Theirs.required = None; properties = None } (Derived.read Theirs.taken_of_json tool.schema) in
    let required = Option.value ~default:[] taken.required in
    let fields =
      List.map
        (fun (key, field) ->
          let field = Result.value ~default:{ Theirs.type_ = None; description = None } (Derived.read Theirs.argument_of_json (Schema.bare (Derived.Foreign.given field))) in
          Printf.sprintf "    %s : %s%s%s" key (Option.value ~default:"any" field.type_)
            (if List.mem key required then "" else " (optional)")
            (Option.fold ~none:"" ~some:(fun about -> " - " ^ about) field.description))
        (Option.fold ~none:[] ~some:(fun (Derived.Keyed.Keyed properties) -> properties) taken.properties)
    in
    String.concat "\n"
      ([
         tool.about;
         "";
         (match tool.access with Reads -> "Only reads." | Changes -> "Changes data: a person confirms the call.");
         "Arguments (Encode.object):";
       ]
      @ (match fields with [] -> [ "    none" ] | _ :: _ -> fields)
      @ Option.fold ~none:[] ~some:(fun example -> [ "Example answer (Decode.Value):"; "    " ^ clipped (Yojson.Safe.to_string example) 900 ]) example)
  in
  let open Elm_source in
  let functions =
    List.concat_map
      (fun (((tool : Client.tool), _) as described_tool) ->
        Result.fold ~error:(fun _ -> [])
          ~ok:(fun name ->
                let named suffix = Lower.known (Lower.to_string name ^ suffix) in
                let encode_value = Build.named ~qualifier:"Encode" "Value" [] and decode_value = Build.named ~qualifier:"Decode" "Value" [] in
                let action =
                  Declaration.Value
                    {
                      doc = Some (described described_tool);
                      annotation = Some (Type.Function (encode_value, Build.named "Task" [ Build.named "String" []; decode_value ]));
                      name;
                      arguments = [ Build.bound "arguments" ];
                      body =
                        Build.apply (Build.value "Elm.Kernel.Agent" "call")
                          [ String (Surface.call_name ~module_name:(module_name config.name) tool.name); Build.variable "arguments" ];
                    }
                and message = Type.Variable (Lower.known "msg") in
                let feed =
                  Declaration.Value
                    {
                      doc = Some ("Live data of " ^ Lower.to_string name ^ ": it arrives again whenever it changes.");
                      annotation = Some (Build.arrows [ encode_value; Type.Function (decode_value, message) ] (Build.named "Sub" [ message ]));
                      name = named "Feed";
                      arguments = [ Build.bound "arguments"; Build.bound "toMsg" ];
                      body =
                        Build.apply (Build.value "Live" "listen")
                          [
                            Append
                              ( String ("mcp:" ^ config.name ^ "/" ^ tool.name ^ "?"),
                                Build.apply (Build.value "Encode" "encode") [ Int 0; Build.variable "arguments" ] );
                            Build.variable "toMsg";
                          ];
                    }
                in
                match tool.access with Reads -> [ (name, action); (named "Feed", feed) ] | Changes -> [ (name, action) ])
          (Lower.of_string (function_name tool.name)))
      tools
  in
  let typed =
    Typed.declared
      (List.filter_map
         (fun ((tool : Client.tool), _) -> Option.map (fun answer -> { Typed.call = function_name tool.name; access = tool.access; answer }) tool.answer)
         tools)
  in
  Result.bind
    (Result.map_error (fun (`Module_name error) -> Module_name.show_error error) (Module_name.of_string (module_name config.name)))
    (fun name ->
              Device.hosted ~name:(module_name config.name)
                ~source:
                  (File.print
                     {
                       name;
                       exposing =
                         (match List.map (fun (name, _) -> Exposing.Value name) functions @ typed.exposed with
                         | [] -> Everything
                         | first :: rest -> Only (first, rest));
                       doc = Some (config.title ^ " (" ^ config.category ^ "): the integration's calls over MCP.");
                       imports =
                         [ Build.import ~exposing:(Only (Build.exposed_type "Task", [])) "Agent" ]
                         @ (match typed.exposed with [] -> [] | _ :: _ -> [ Build.import ~exposing:(Only (Build.exposed_type "Feed", [])) "Feed" ])
                         @ [ Build.import ~alias:"Decode" "Json.Decode"; Build.import ~alias:"Encode" "Json.Encode"; Build.import "Live" ];
                       declarations =
                         List.map snd functions
                         @ (match typed.exposed with [] -> [] | _ :: _ -> (Declaration.Comment "Typed answers" :: typed.outline) @ typed.coders);
                     })
                ~calls:
                  (List.map
                     (fun ((tool : Client.tool), _) ->
                       ( Surface.call_name ~module_name:(module_name config.name) tool.name,
                         match tool.access with
                         | Reads -> Value.Pure
                         | Changes -> Value.Irreversible { question = config.name ^ ": " ^ tool.name; declined = Value.V_string "The person did not allow the call." } ))
                     tools))

let rec connect t entry =
  entry.attempt <- entry.attempt + 1;
  let attempt = entry.attempt and config = entry.config in
  let restarting error =
    entry.tries <- entry.tries + 1;
    Restarting { error; tries = entry.tries; retry_in = Float.min 60. (2. ** float_of_int (entry.tries - 1)) }
  in
  let rec settle link =
    match (entry.attempt = attempt, link) with
    | true, Restarting { retry_in; _ } ->
        relinked t entry link;
        Lwt.async (fun () -> Lwt.bind (Lwt_unix.sleep retry_in) (fun () -> if entry.attempt = attempt then connect t entry else Lwt.return_unit))
    | true, Ready { service = Mcp { client; _ }; _ } ->
        relinked t entry link;
        let began = Unix.gettimeofday () in
        Lwt.async (fun () ->
            Lwt.map
              (fun ended ->
                if Unix.gettimeofday () -. began > 30. then entry.tries <- 0;
                if entry.attempt = attempt then settle (restarting (`Client ended)))
              (Client.ended client))
    | true, link -> relinked t entry link
    | false, Ready { service = Mcp { client; _ }; _ } -> Lwt.async (fun () -> Client.close client)
    | false, _ -> ()
  in
  let opened endpoint =
    Lwt_result.bind (Client.connect endpoint) (fun (client, tools) ->
        let rec shortened json =
          match json with
          | `List items -> `List (List.map shortened (List.filteri (fun i _ -> i < 2) items))
          | `String text -> `String (clipped text 80)
          | other -> Derived.Object.map (fun (key, value) -> (key, shortened value)) other
        in
        let sampled (tool : Client.tool) =
          match (tool.access, tool.answer, Result.map (fun (taken : Theirs.taken) -> taken.required) (Derived.read Theirs.taken_of_json tool.schema)) with
          | Reads, None, Ok (None | Some []) -> Lwt.map (fun result -> (tool, Option.map shortened (Result.to_option result))) (Client.call client tool.name Derived.no_fields)
          | Reads, None, (Ok (Some (_ :: _)) | Error _) | Reads, Some _, _ | Changes, _, _ -> Lwt.return (tool, None)
        in
        Lwt.bind (Lwt_list.map_p sampled tools) (fun sampled ->
            match generated config sampled with
            | Ok device -> Lwt.return_ok (Ready { service = Mcp { client; tools }; device })
            | Error reason -> Lwt.map (fun () -> Error (`Hub (Not_built reason))) (Client.close client)))
  in
  let remote endpoint server (credential : Config.credential) =
    let anonymous () = opened (endpoint None) in
    match credential with
    | Anonymous -> anonymous ()
    | Bearer token -> opened (endpoint (Some token))
    | Unset variable ->
        Lwt.map
          (function Error (`Client (Client.Unauthorized _ | Client.Forbidden)) -> Ok (Needs_secrets [ variable ]) | other -> other)
          (anonymous ())
    | Kept variable ->
        Lwt.bind (Vault.find (vault entry) ("secret:" ^ variable)) (function
          | Ok (Some token) ->
              Lwt.map
                (function Error (`Client (Client.Unauthorized _ | Client.Forbidden)) -> Ok (Needs_secrets [ variable ]) | other -> other)
                (opened (endpoint (Some token)))
          | Ok None -> Lwt.return_ok (Needs_secrets [ variable ])
          | Error error -> Lwt.return_error error)
    | Oauth client ->
        let account = "oauth:" ^ server in
        let login challenge =
          Lwt_result.bind (Oauth.discover ~resource:server challenge) (fun discovery ->
              Lwt.bind
                (Lwt.pick [ Lwt.map Result.ok t.origin; Lwt.map (fun () -> Error (`Hub Not_listening)) (Lwt_unix.sleep 15.) ])
                (function
                  | Error _ as failed -> Lwt.return failed
                  | Ok origin ->
                      Lwt_result.map
                        (fun login -> Needs_auth { login; server })
                        (Oauth.authorize discovery client ~redirect:(origin ^ "/oauth/callback"))))
        in
        let open Lwt.Syntax in
        let rec tried grant renewal =
          let* answer = opened (endpoint (Option.bind grant (Oauth.access ~now:(Unix.gettimeofday ())))) in
          match answer with
          | Error (`Client (Client.Unauthorized challenge)) -> (
              match (Option.bind grant Oauth.refreshed, renewal) with
              | Some refreshing, `Renewable -> (
                  let* refreshed = refreshing in
                  match refreshed with
                  | Ok fresh ->
                      let* _ = Vault.store (vault entry) account (Yojson.Safe.to_string (Oauth.json_of_grant fresh)) in
                      tried (Some fresh) `Final
                  | Error _ -> login challenge)
              | (Some _ | None), (`Renewable | `Final) -> login challenge)
          | other -> Lwt.return other
        in
        let* found = Vault.find (vault entry) account in
        tried
          (Option.bind (Result.value ~default:None found) (fun text ->
               match Yojson.Safe.from_string text with exception Yojson.Json_error _ -> None | json -> Oauth.grant_of_json json))
          `Renewable
  in
  let linked (transport : Config.transport) =
    match transport with
    | Stdio { command; args; env } ->
        Lwt.bind (resolved t (vault entry) env) (function
          | Error (`Missing names) -> Lwt.return_ok (Needs_secrets names)
          | Error ((`Keychain _ | `Vault _) as error) -> Lwt.return_error error
          | Ok env ->
              Lwt.map
                (function
                  | Error (`Client (Client.Closed | Client.Silent | Client.Exited _) as error) -> Ok (restarting error)
                  | other -> other)
                (opened
                   (Client.Process
                      { command; args; env; withheld = withheld t; cwd = (match entry.origin with Configured -> t.project | Brought { folder; _ } -> folder); path = t.path })))
    | Http { url; credential } -> remote (fun bearer -> Client.Streamable { url; bearer }) url credential
    | Sse { url; credential } -> remote (fun bearer -> Client.Events { url; bearer }) url credential
    | Openapi { spec; base; token } ->
        Lwt_result.map
          (fun api -> Ready { service = Rest api; device = Openapi.device api })
          (Openapi.load ~name:(module_name config.name) ~spec ~base ~token)
  in
  Lwt.catch
    (fun () ->
      Lwt.map
        (fun result -> settle (Result.fold ~ok:Fun.id ~error:(fun error -> Failed error) result))
        (match config.use with
        | Off | Held -> Lwt.return_ok Off
        | Demo (Error (`Config (Unset_variables names))) | Live (Error (`Config (Unset_variables names))) ->
            Lwt.return_ok (Needs_secrets names)
        | Demo (Error error) | Live (Error error) -> Lwt.return_error (error :> error)
        | Demo (Ok transport) | Live (Ok transport) -> linked transport))
    (fun exn -> Lwt.return (settle (Failed (`Hub (Crashed (Printexc.to_string exn))))))

let restart t entry =
  (match entry.link with
  | Ready { service = Mcp { client; _ }; _ } -> Lwt.async (fun () -> Client.close client)
  | Ready { service = Rest _ | Core _; _ } | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _ -> ());
  entry.tries <- 0;
  relinked t entry Starting;
  Lwt.async (fun () -> connect t entry)

let restarted t names =
  List.iter
    (fun entry ->
      match entry.link with
      | Off -> ()
      | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Ready _ | Failed _ | Restarting _ ->
          if List.mem entry.config.name names then restart t entry)
    t.entries

let noted t ~integration notes =
  List.iter
    (fun entry ->
      if String.equal entry.config.name integration && entry.notes <> notes then begin
        entry.notes <- notes;
        Lwt_condition.broadcast t.signal ()
      end)
    t.entries

let reload t =
  Lwt.map
    (fun configs ->
      List.iter
        (fun entry ->
          Option.iter
            (fun (config : Config.t) ->
              if config <> entry.config then begin
                entry.config <- config;
                restart t entry
              end)
            (match entry.origin with
            | Configured -> List.find_opt (fun (config : Config.t) -> config.name = entry.config.name) configs
            | Brought _ -> None))
        t.entries)
    (configured t)

let stirred t integration =
  Lwt.async (fun () ->
      Lwt_list.iter_p
        (fun (name, (source : source)) -> if source.integration = integration then fetch t name source else Lwt.return_unit)
        (List.of_seq (Hashtbl.to_seq t.wanted)))

let call t ~integration ~tool arguments : (Yojson.Safe.t, error) result Lwt.t =
  match List.find_opt (fun entry -> entry.config.name = integration) t.entries with
  | None -> Lwt.return_error (`Hub (Unknown_integration integration))
  | Some { config = { use = Held; _ }; _ } -> Lwt.return_error (`Hub (Untrusted integration))
  | Some ({ link = Ready { service = Mcp { client; tools }; _ }; _ } as entry) ->
      Lwt.map
        (fun result ->
          (match (result, List.find_opt (fun (known : Client.tool) -> known.name = tool) tools) with
          | Error (`Client (Client.Unauthorized _)), _ -> restart t entry
          | _, Some { access = Changes; _ } -> stirred t integration
          | _, (Some { access = Reads; _ } | None) -> ());
          result)
        (called ~project:t.project client ~integration ~tool ~cause:"call"
           (Option.value ~default:arguments
              (Option.bind (Lwt.get siting) (fun folder ->
                   Option.bind (List.find_opt (fun (known : Client.tool) -> known.name = tool) tools) (fun (known : Client.tool) ->
                       match (Derived.read taking_of_json known.schema, Derived.read sited_of_json arguments) with
                       | Ok { properties = { cwd = Some _ } }, Ok { cwd } ->
                           let cwd = Option.fold ~none:folder ~some:(fun cwd -> if Filename.is_relative cwd then Filename.concat folder cwd else cwd) (Derived.Words.spoken cwd) in
                           Some (Derived.merged ~own:[ "cwd" ] (sited_to_json { cwd = Some cwd }) arguments)
                       | (Ok _ | Error _), _ -> None)))))
  | Some { link = Ready { service = Core { tools; serve; _ }; _ }; _ } -> (
      match List.find_opt (fun (known : Client.tool) -> known.name = tool) tools with
      | None -> Lwt.return_error (`Hub (Unknown_call (integration ^ "." ^ tool)))
      | Some known ->
          Lwt.map
            (fun result ->
              (match (result, known.access) with
              | Ok _, Changes -> stirred t integration
              | Ok _, Reads | Error _, (Reads | Changes) -> ());
              Result.map_error
                (fun error -> `Client (Client.Tool_failed { text = Refusal.shown error; error }))
                result)
            (Telemetry.Span.lwt Nested
               ("integration.call " ^ integration ^ "." ^ tool)
               [ ("teaide.integration", `String integration); ("teaide.tool", `String tool); ("teaide.cause", `String "call") ]
               (fun _ -> serve tool arguments)))
  | Some { link = Needs_auth { login; _ } | Authorizing { login; _ }; _ } ->
      Lwt.return_error (`Hub (Needs_login { integration; url = Oauth.url login }))
  | Some { link = Needs_secrets variables; _ } -> Lwt.return_error (`Hub (Needs_secrets { integration; variables } : problem))
  | Some { link = Ready { service = Rest _; _ } | Off | Starting | Failed _ | Restarting _; _ } -> Lwt.return_error (`Hub (Unavailable integration))

let call_as t ~integration ~secret:(variable, value) ~tool arguments : (Yojson.Safe.t, error) result Lwt.t =
  match List.find_opt (fun entry -> entry.config.name = integration) t.entries with
  | None -> Lwt.return_error (`Hub (Unknown_integration integration))
  | Some entry -> (
      let endpoint =
        match entry.config.use with
        | Demo (Ok (Stdio { command; args; env })) | Live (Ok (Stdio { command; args; env })) ->
            Some
              (Lwt_result.map
                 (fun env -> Client.Process { command; args; env = (variable, Client.Hidden value) :: env; withheld = withheld t; cwd = t.project; path = t.path })
                 (resolved t (vault entry) (List.remove_assoc variable env)))
        | Demo (Ok (Http { url; _ })) | Live (Ok (Http { url; _ })) -> Some (Lwt.return_ok (Client.Streamable { url; bearer = Some value }))
        | Demo (Ok (Sse { url; _ })) | Live (Ok (Sse { url; _ })) -> Some (Lwt.return_ok (Client.Events { url; bearer = Some value }))
        | Demo (Ok (Openapi _) | Error _) | Live (Ok (Openapi _) | Error _) | Off | Held -> None
      in
      match endpoint with
      | None -> Lwt.return_error (`Hub (Unavailable integration))
      | Some endpoint -> (
          Lwt.bind endpoint @@ function
          | Error (`Missing variables) -> Lwt.return_error (`Hub (Needs_secrets { integration; variables } : problem))
          | Error ((`Keychain _ | `Vault _) as error) -> Lwt.return_error error
          | Ok endpoint ->
          Lwt.bind (Client.connect endpoint) (function
            | Error error -> Lwt.return_error (error :> error)
            | Ok (client, _) ->
                Lwt.finalize
                  (fun () ->
                    Lwt.map
                      (fun result ->
                        stirred t integration;
                        result)
                      (called ~project:t.project client ~integration ~tool ~cause:"call_as" arguments))
                  (fun () -> Client.close client))))

let start ~project ~path =
  Sys.set_signal Sys.sigpipe (Sys.Signal_handle ignore);
  Lwt_preemptive.set_bounds (0, 32);
  let file = List.fold_left Filename.concat project [ ".teaide"; "integrations.json" ] in
  if not (Sys.file_exists file) then
    Option.iter
      (fun text ->
        if not (Sys.file_exists (Filename.dirname file)) then Sys.mkdir (Filename.dirname file) 0o755;
        Trust.rewrite ~project (fun () -> Out_channel.with_open_bin file (fun channel -> output_string channel text)))
      (List.find_map
         (fun dir ->
           let program = Filename.concat dir "teaide-mcp" in
           if Sys.file_exists program then begin
             let channel = Unix.open_process_args_in program [| program; "catalog" |] in
             let text = In_channel.input_all channel in
             ignore (Unix.close_process_in channel);
             Some text
           end
           else None)
         path);
  let origin, listening = Lwt.wait () in
  let configs =
    match Yojson.Safe.from_file file with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> admitted ~project (Result.value ~default:[] (Config.parse ~lookup:(environment ~project) json))
  in
  let t =
    {
      project;
      path;
      file;
      entries =
        List.map
          (fun (config : Config.t) -> { config; origin = Configured; link = (match config.use with Off | Held -> Off | Demo _ | Live _ -> Starting); attempt = 0; tries = 0; notes = [] })
          configs;
      control =
        Result.fold ~ok:(fun device -> [ device ]) ~error:(fun _ -> [])
          (Device.hosted ~name:"Integration"
             ~source:
               (let open Elm_source in
                let task = Build.named "Task" [ Build.named "String" []; Type.Unit ] and text = Build.named "String" [] in
                File.print
                  {
                    name = Module_name.known "Integration";
                    exposing = Only (Build.exposed_open "Use", [ Build.exposed_value "set"; Build.exposed_value "connect" ]);
                    doc =
                      Some
                        "The project's integrations: switching them between demo, live and off, and signing in to them. Their secrets never pass through a program: the person types them into the shell's own field.";
                    imports = [ Build.import ~exposing:(Only (Build.exposed_type "Task", [])) "Agent" ];
                    declarations =
                      [
                        Custom
                          {
                            doc = Some "Which server an integration runs: the demo double, the real one, or none.";
                            name = Upper.known "Use";
                            constructors =
                              ( { name = Upper.known "Demo"; arguments = [] },
                                [ { name = Upper.known "Live"; arguments = [] }; { name = Upper.known "Off"; arguments = [] } ] );
                          };
                        Value
                          {
                            doc = None;
                            annotation = Some (Build.arrows [ text; Build.named "Use" [] ] task);
                            name = Lower.known "set";
                            arguments = [ Build.bound "name"; Build.bound "use" ];
                            body =
                              Build.apply (Build.value "Elm.Kernel.Agent" "call")
                                [
                                  String "integration.set";
                                  Record
                                    [
                                      (Lower.known "name", Build.variable "name");
                                      ( Lower.known "use",
                                        Case
                                          ( Build.variable "use",
                                            (Build.matching "Demo" [], String "demo"),
                                            [ (Build.matching "Live" [], String "live"); (Build.matching "Off" [], String "off") ] ) );
                                    ];
                                ];
                          };
                        Value
                          {
                            doc = None;
                            annotation = Some (Type.Function (text, task));
                            name = Lower.known "connect";
                            arguments = [ Build.bound "name" ];
                            body = Build.apply (Build.value "Elm.Kernel.Agent" "call") [ String "integration.connect"; Build.variable "name" ];
                          };
                      ];
                  })
             ~calls:[ ("integration.set", Value.Pure); ("integration.connect", Value.Pure) ]);
      cache = Hashtbl.create 32;
      wanted = Hashtbl.create 32;
      readings = Hashtbl.create 32;
      attention = Watched;
      generation = ref 0;
      signal = Lwt_condition.create ();
      origin;
      listening;
    }
  in
  List.iter (fun entry -> Lwt.async (fun () -> connect t entry)) t.entries;
  Lwt.async (fun () -> reload t);
  let rec refresh () =
    Lwt.bind (Duration.sleep (Duration.of_seconds 3.)) (fun () ->
        (match t.attention with Watched -> reread t | Unwatched -> ());
        refresh ())
  in
  Lwt.async refresh;
  t

let serving t ~origin = match Lwt.state t.origin with Lwt.Sleep -> Lwt.wakeup_later t.listening origin | Lwt.Return _ | Lwt.Fail _ -> ()

let callback t query =
  let escaped text =
    String.concat ""
      (List.map
         (function '<' -> "&lt;" | '>' -> "&gt;" | '&' -> "&amp;" | '"' -> "&quot;" | c -> String.make 1 c)
         (List.of_seq (String.to_seq text)))
  in
  let page text =
    "<!doctype html><meta charset=\"utf-8\"><title>TeaIDE</title><body style=\"font: 16px system-ui; margin: 3em\"><p>"
    ^ escaped text ^ "</p></body>"
  in
  match
    List.find_map
      (fun entry ->
        match entry.link with
        | Needs_auth { login; server } | Authorizing { login; server } ->
            Option.map (fun answer -> (entry, server, answer)) (Oauth.answered login query)
        | Off | Starting | Needs_secrets _ | Ready _ | Failed _ | Restarting _ -> None)
      t.entries
  with
  | None -> Lwt.return (page "This sign-in belongs to no integration that is waiting for one.")
  | Some (entry, server, answer) ->
      Lwt.map
        (function
          | Ok () ->
              restart t entry;
              page (entry.config.title ^ " is connected to TeaIDE. You can close this tab.")
          | Error error ->
              relinked t entry (Failed error);
              page (entry.config.title ^ " was not connected: " ^ said error))
        (Lwt_result.bind (Oauth.finish answer) (fun grant ->
             Vault.store (vault entry) ("oauth:" ^ server) (Yojson.Safe.to_string (Oauth.json_of_grant grant))))

let devices t =
  t.control @ List.filter_map (fun entry -> match entry.link with Ready { device; _ } -> Some device | _ -> None) t.entries

let absent t ~module_name:imported =
  Option.bind
    (List.find_opt (fun entry -> String.equal (module_name entry.config.name) imported) t.entries)
    (fun entry ->
      let title = entry.config.title in
      match entry.link with
      | Ready _ -> None
      | Starting | Restarting _ | Needs_secrets _ | Needs_auth _ | Authorizing _ -> Some (Connecting title)
      | Off -> Some (match entry.config.use with Held -> Held title | Demo _ | Live _ | Off -> Switched_off title)
      | Failed error -> Some (Unlinked { title; report = said error }))

let generation t = !(t.generation)

let summaries t =
  List.map
    (fun entry : Summary.t ->
      {
        name = entry.config.name;
        title = entry.config.title;
        category = entry.config.category;
        mode = (match (entry.link, entry.config.use) with Ready { service = Core _; _ }, _ | _, Live _ -> "live" | _, Demo _ -> "demo" | _, (Off | Held) -> "off");
        modes =
          List.map (fun side -> match side with `Demo -> "demo" | `Live -> "live") entry.config.sides
          @ (match entry.link with Ready { service = Core _; _ } -> [] | _ -> [ "off" ]);
        link =
          (match entry.link with
          | Off -> Off
          | Starting -> Starting
          | Needs_secrets variables -> Needs_secrets { variables }
          | Needs_auth { login; _ } -> Needs_auth { url = Oauth.url login }
          | Authorizing { login; _ } -> Authorizing { url = Oauth.url login }
          | Ready _ -> Ready
          | Failed error -> Failed { error }
          | Restarting { error; tries; retry_in } -> Restarting { error; tries; retry_in });
        module_ = module_name entry.config.name;
        notes = entry.notes;
        needs = entry.config.live.needs;
        reach = entry.config.live.reach;
        docs = entry.config.live.docs;
        tools =
          (match entry.link with
          | Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ } ->
              List.map
                (fun (tool : Client.tool) : Summary.tool ->
                  {
                    name = tool.name;
                    about = tool.about;
                    access = (match tool.access with Reads -> "reads" | Changes -> "changes");
                    form = List.map (fun field -> Derived.Foreign.taken (Form.json field)) (Form.of_schema tool.schema);
                  })
                tools
          | Ready { service = Rest api; _ } ->
              List.map
                (fun (operation : Api.operation) : Summary.tool ->
                  {
                    name = operation.key;
                    about = operation.summary;
                    access = (match operation.meth with Get | Head -> "reads" | Post | Put | Patch | Delete -> "changes");
                    form = [];
                  })
                (Api.operations (Openapi.api api))
          | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _ -> []);
      })
    t.entries

let read t names =
  let parsed name =
    match String.index_opt name ':' with
    | Some 3 when String.sub name 0 3 = "mcp" ->
        let rest = String.sub name 4 (String.length name - 4) in
        Option.map
          (fun slash ->
            let integration = String.sub rest 0 slash and after = String.sub rest (slash + 1) (String.length rest - slash - 1) in
            let tool, arguments =
              Option.fold ~none:(after, Derived.no_fields)
                ~some:(fun q ->
                  ( String.sub after 0 q,
                    match Yojson.Safe.from_string (String.sub after (q + 1) (String.length after - q - 1)) with
                    | exception Yojson.Json_error _ -> Derived.no_fields
                    | json -> json ))
                (String.index_opt after '?')
            in
            { integration; tool; arguments })
          (String.index_opt rest '/')
    | _ -> None
  in
  List.filter_map
    (fun name ->
      match (name, parsed name) with
      | "integrations", _ -> Some (name, (list_to_json Summary.to_json (summaries t) : Yojson.Basic.t :> Yojson.Safe.t))
      | _, Some source ->
          if not (Hashtbl.mem t.wanted name) then begin
            Hashtbl.replace t.wanted name source;
            Lwt.async (fun () -> taken t name source)
          end;
          Some (name, Option.value ~default:`Null (Hashtbl.find_opt t.cache name))
      | _, None -> None)
    names

let keep t names =
  Hashtbl.filter_map_inplace (fun name source -> if List.mem name names then Some source else None) t.wanted;
  Hashtbl.filter_map_inplace (fun name value -> if Hashtbl.mem t.wanted name then Some value else None) t.cache;
  Hashtbl.filter_map_inplace
    (fun name reading -> match (reading, Hashtbl.mem t.wanted name) with Due _, false -> None | (Under_way | Due _), _ -> Some reading)
    t.readings

let tool t ~integration ~tool =
  match List.find_opt (fun entry -> entry.config.name = integration) t.entries with
  | None -> Error (`Hub (No_integration integration))
  | Some { config; link = Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ }; _ } ->
      Option.to_result ~none:(`Hub (No_tool { integration; tool }))
        (Option.map
           (fun (found : Client.tool) ->
             { title = config.title; module_name = module_name config.name; call = function_name found.name; tool = found })
           (List.find_opt (fun (known : Client.tool) -> known.name = tool) tools))
  | Some { link = Ready { service = Rest _; _ } | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _; _ } ->
      Error (`Hub (Not_connected integration))

let changing t source =
  let within piece =
    let n = String.length piece in
    let rec at i = i + n <= String.length source && (String.sub source i n = piece || at (i + 1)) in
    at 0
  in
  List.concat_map
    (fun entry ->
      match entry.link with
      | Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ } ->
          List.filter_map
            (fun (found : Client.tool) ->
              let reached = { title = entry.config.title; module_name = module_name entry.config.name; call = function_name found.name; tool = found } in
              match (found.access, within (reached.module_name ^ "." ^ reached.call)) with
              | Changes, true -> Some reached
              | (Changes | Reads), (true | false) -> None)
            tools
      | Ready { service = Rest _; _ } | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _ -> [])
    t.entries

let choose t ~integration choice =
  match Yojson.Safe.from_file t.file with
  | exception (Sys_error reason | Yojson.Json_error reason) -> Lwt.return_error (`Hub (Unwritable reason))
  | json ->
      Result.fold
        ~error:(fun error -> Lwt.return_error (error :> error))
        ~ok:(fun json ->
          match Trust.rewrite ~project:t.project (fun () -> Out_channel.with_open_bin t.file (fun channel -> output_string channel (Yojson.Safe.pretty_to_string json ^ "\n"))) with
          | () -> Lwt.map Result.ok (reload t)
          | exception Sys_error reason -> Lwt.return_error (`Hub (Unwritable reason)))
        (Config.chosen ~name:integration choice json)

let keep_secret t ~integration ~variable value =
  match (List.find_opt (fun entry -> entry.config.name = integration) t.entries, String.trim value) with
  | None, _ -> Lwt.return_error (`Hub (Unknown_integration integration))
  | Some _, "" -> Lwt.return_error (`Hub (Bad_argument variable))
  | Some entry, value ->
      Option.fold
        ~none:(Lwt.return_error (`Hub (Not_needed { integration; variable })))
        ~some:(fun need ->
          Lwt_result.bind (Vault.store (vault entry) ("secret:" ^ need) value) (fun () ->
              match entry.config.use with
              | Live _ ->
                  restart t entry;
                  Lwt.return_ok ()
              | Demo _ | Off | Held -> choose t ~integration `Live))
        (List.find_opt (String.equal variable) entry.config.live.needs)

let answer t ~name argument =
  let plain = snd (Value.plain argument) in
  let refused (error : error) = Value.V_string (Yojson.Basic.to_string (error_to_json error)) in
  let done_ task = Some (Lwt.map (Result.fold ~ok:(fun () -> Ok Value.V_unit) ~error:(fun error -> Error (refused error))) task) in
  let text key = match plain with Value.V_record fields -> ( match List.assoc_opt key fields with Some (Value.V_string text) -> Some text | _ -> None) | _ -> None in
  let entry name = List.find_opt (fun entry -> entry.config.name = name) t.entries in
  match (name, plain) with
  | "integration.set", _ ->
      done_
        (match (text "name", Option.map Config.choice (text "use")) with
        | Some integration, Some (Ok choice) -> choose t ~integration choice
        | Some _, Some (Error error) -> Lwt.return_error (error :> error)
        | _, (Some _ | None) -> Lwt.return_error (`Hub (Bad_argument name)))
  | "integration.connect", Value.V_string integration ->
      done_
        (match entry integration with
        | None -> Lwt.return_error (`Hub (Unknown_integration integration))
        | Some ({ link = Needs_auth { login; server } | Authorizing { login; server }; _ } as entry) ->
            Lwt.map
              (function
                | Unix.WEXITED 0 ->
                    relinked t entry (Authorizing { login; server });
                    Ok ()
                | (Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _) as status -> Error (`Hub (Not_opened (Exit_status.code (Exit_status.of_unix status)))))
              (if String.starts_with ~prefix:"https://" (Oauth.url login) then Lwt_process.exec ("open", [| "open"; Oauth.url login |])
               else Lwt.return (Unix.WEXITED 64))
        | Some _ -> Lwt.return_error (`Hub (Not_waiting integration)))
  | "integration.connect", _ -> done_ (Lwt.return_error (`Hub (Bad_argument name)))
  | _ when String.starts_with ~prefix:"api." name ->
      List.find_map
        (fun entry -> match entry.link with Ready { service = Rest api; _ } -> Openapi.answer api ~name argument | _ -> None)
        t.entries
  | _ ->
      Option.bind (String.index_opt name '.') (fun dot ->
          let lower = String.sub name 0 dot and tool = String.sub name (dot + 1) (String.length name - dot - 1) in
          Option.map
            (fun entry ->
              let arguments = match plain with Value.V_json json -> json | _ -> Derived.no_fields in
              Lwt.map
                (Result.fold ~ok:(fun json -> Ok (Value.V_json json)) ~error:(fun error -> Error (refused error)))
                (call t ~integration:entry.config.name ~tool arguments))
            (List.find_opt (fun entry -> String.lowercase_ascii (module_name entry.config.name) = lower) t.entries))

let apis t =
  List.filter_map
    (fun entry ->
      match entry.link with
      | Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ } ->
          Result.to_option (Bridge.api ~module_name:(module_name entry.config.name) ~integration:entry.config.name tools)
      | Ready { service = Rest api; _ } -> Some (Openapi.api api)
      | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _ -> None)
    t.entries

let surface t ~skipped =
  Surface.of_integrations
    (List.filter_map
       (fun entry ->
         match (List.mem entry.config.name skipped, entry.link) with
         | false, Ready { service = Mcp { tools; _ } | Core { tools; _ }; _ } -> Some (module_name entry.config.name, tools)
         | true, _ | false, (Ready { service = Rest _; _ } | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _) -> None)
       t.entries)

let unconnected t =
  List.filter_map
    (fun entry ->
      let named standing =
        Some { name = entry.config.name; title = entry.config.title; category = entry.config.category; module_name = module_name entry.config.name; standing }
      in
      match (List.mem entry.config.name own, entry.origin, entry.config.use, entry.link) with
      | true, _, _, _ | false, Brought _, _, _ | false, Configured, _, Ready { service = Core _; _ } -> None
      | false, Configured, Demo _, Ready { service = Mcp _ | Rest _; _ } -> named Demo_double
      | false, Configured, (Live _ | Off | Held), Ready { service = Mcp _ | Rest _; _ } -> None
      | false, Configured, _, (Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _) -> named No_calls)
    t.entries

let untrusted t =
  List.concat_map
    (fun entry ->
      match List.mem entry.config.name own with
      | true -> []
      | false -> [ String.lowercase_ascii (module_name entry.config.name); "api." ^ module_name entry.config.name ])
    t.entries

let bound t ~name argument =
  let side entry = match entry.config.use with Demo _ -> `Demo | Live _ | Off | Held -> `Live in
  let refused (error : error) = Value.V_string (Yojson.Basic.to_string (error_to_json error)) in
  match String.split_on_char '.' name with
  | [ "api"; module_called; key ] ->
      List.find_map
        (fun entry ->
          match (module_name entry.config.name = module_called, entry.link) with
          | true, Ready { service = (Mcp { tools; _ } | Core { tools; _ }) as service; _ } ->
              Option.bind (Result.to_option (Bridge.api ~module_name:module_called ~integration:entry.config.name tools)) (fun api ->
                  Option.bind (Api.operation api key) (fun operation ->
                      let tool = String.sub operation.path 1 (String.length operation.path - 1) in
                      Option.map
                        (fun (found : Client.tool) ->
                          let arguments = Bridge.arguments api operation argument in
                          let failed constructor arguments =
                            Value.V_constr { constructor = { module_name = module_called; name = constructor }; arguments }
                          in
                          ({
                            integration = entry.config.name;
                            tool;
                            arguments;
                            access = found.access;
                            side = side entry;
                            answered_by = (match service with Core _ -> `Core | Mcp _ | Rest _ -> `Server);
                            touches = (match service with Core { touches; _ } -> touches tool arguments | Mcp _ -> Touch.named arguments | Rest _ -> Touch.Nothing);
                            run =
                              (fun () ->
                                Lwt.map
                                  (function
                                    | Ok json ->
                                        let sized image =
                                          Result.fold
                                            ~ok:(fun { data } -> Derived.Foreign.taken (Derived.merged ~own:[ "data" ] (sized_to_json { bytes = String.length data * 3 / 4 }) (Derived.Foreign.given image)))
                                            ~error:(fun _ -> image) (Derived.Foreign.read picture_of_json image)
                                        in
                                        Ok
                                          (Value.V_string
                                             (Yojson.Safe.to_string
                                                (Result.fold
                                                   ~ok:(fun { images } -> Derived.merged ~own:[ "images" ] (pictured_to_json { images = List.map sized images }) json)
                                                   ~error:(fun _ -> json) (Derived.read pictured_of_json json))))
                                    | Error (`Client (Client.Tool_failed { text; _ })) -> Error (failed "Failed" [ V_number 422.; V_string text ])
                                    | Error error -> Error (failed "Unreachable" [ refused error ]))
                                  (call t ~integration:entry.config.name ~tool arguments));
                          } : bound))
                        (List.find_opt (fun (known : Client.tool) -> known.name = tool) tools)))
          | true, Ready { service = Rest api; _ } ->
              Option.map
                (fun (operation : Api.operation) : bound ->
                  {
                    integration = entry.config.name;
                    tool = operation.key;
                    arguments = Bridge.arguments (Openapi.api api) operation argument;
                    access = (match operation.meth with Get | Head -> Client.Reads | Post | Put | Patch | Delete -> Client.Changes);
                    side = side entry;
                    answered_by = `Server;
                    touches = Touch.Nothing;
                    run =
                      (fun () ->
                        Option.value
                          ~default:(Lwt.return_error (Device.refused ~name "unknown_operation"))
                          (Openapi.answer api ~name argument));
                  })
                (Api.operation (Openapi.api api) key)
          | _, _ -> None)
        t.entries
  | [ lower; tool ] ->
      List.find_map
        (fun entry ->
          match (String.lowercase_ascii (module_name entry.config.name) = lower, entry.link) with
          | true, Ready { service = (Mcp { tools; _ } | Core { tools; _ }) as service; _ } ->
              Option.map
                (fun (found : Client.tool) : bound ->
                  let arguments = match snd (Value.plain argument) with Value.V_json json -> json | _ -> Derived.no_fields in
                  {
                    integration = entry.config.name;
                    tool;
                    arguments;
                    access = found.access;
                    side = side entry;
                    answered_by = (match service with Core _ -> `Core | Mcp _ | Rest _ -> `Server);
                    touches = (match service with Core { touches; _ } -> touches tool arguments | Mcp _ -> Touch.named arguments | Rest _ -> Touch.Nothing);
                    run =
                      (fun () ->
                        Lwt.map
                          (Result.fold ~ok:(fun json -> Ok (Value.V_json json)) ~error:(fun error -> Error (refused error)))
                          (call t ~integration:entry.config.name ~tool arguments));
                  })
                (List.find_opt (fun (known : Client.tool) -> known.name = tool) tools)
          | _, _ -> None)
        t.entries
  | _ -> None

let host t ~name ~title ~category ~changed tools =
  let config : Config.t =
    { name; title; category; use = Off; sides = [ `Live ]; live = { needs = []; reach = "core"; docs = "" } }
  in
  let found tool = List.find_opt (fun (served : served) -> served.tool.name = tool) tools in
  let touches tool arguments = Option.fold ~none:Touch.Nothing ~some:(fun (served : served) -> served.touches arguments) (found tool) in
  let serve tool arguments =
    Option.fold
      ~none:(Lwt.return_error (unknown_tool_to_json { code = Unknown_tool; tool } :> Yojson.Safe.t))
      ~some:(fun served -> gated ~project:t.project served arguments)
      (found tool)
  in
  let offered = List.map (fun (served : served) -> served.tool) tools in
  Result.map
    (fun device ->
      t.entries <-
        List.filter (fun entry -> entry.config.name <> name) t.entries
        @ [ { config; origin = Configured; link = Ready { service = Core { tools = offered; touches; serve }; device }; attempt = 0; tries = 0; notes = [] } ];
      incr t.generation;
      Lwt_condition.broadcast t.signal ();
      let rec follow () = Lwt.bind (changed ()) (fun () -> stirred t name; follow ()) in
      Lwt.async follow)
    (Result.map_error (fun reason -> `Hub (Not_built reason)) (generated config (List.map (fun tool -> (tool, None)) offered)))

let stopped entry =
  entry.attempt <- entry.attempt + 1;
  match entry.link with
  | Ready { service = Mcp { client; _ }; _ } -> Lwt.async (fun () -> Client.close client)
  | Ready { service = Rest _ | Core _; _ } | Off | Starting | Needs_secrets _ | Needs_auth _ | Authorizing _ | Failed _ | Restarting _ -> ()

let bring t (brought : brought) =
  let config : Config.t =
    {
      name = brought.name;
      title = brought.title;
      category = "Apps";
      use = Live (Ok brought.transport);
      sides = [ `Live ];
      live =
        {
          needs = brought.needs;
          reach =
            "Brought by the app " ^ brought.title ^ ": "
            ^ (match brought.transport with
              | Stdio { command; args; _ } -> String.concat " " (command :: args)
              | Http { url; _ } | Sse { url; _ } -> url
              | Openapi { spec; _ } -> spec);
          docs = "";
        };
    }
  in
  match List.find_opt (fun entry -> entry.config.name = brought.name) t.entries with
  | Some ({ origin = Brought { folder; keeps }; _ } as entry) when entry.config = config && folder = brought.folder && keeps = brought.keeps -> ()
  | found ->
      Option.iter stopped found;
      let entry = { config; origin = Brought { folder = brought.folder; keeps = brought.keeps }; link = Starting; attempt = 0; tries = 0; notes = [] } in
      t.entries <- List.filter (fun entry -> entry.config.name <> brought.name) t.entries @ [ entry ];
      relinked t entry Starting;
      Lwt.async (fun () -> connect t entry)

let dropped t (entry : entry) =
  stopped entry;
  t.entries <- List.filter (fun other -> other.config.name <> entry.config.name) t.entries;
  incr t.generation;
  Lwt_condition.broadcast t.signal ()

let unhosted t ~name =
  Option.iter (dropped t)
    (List.find_opt (fun entry -> entry.config.name = name && match entry.link with Ready { service = Core _; _ } -> true | _ -> false) t.entries)

let withdraw t name =
  match List.find_opt (fun entry -> entry.config.name = name) t.entries with
  | Some ({ origin = Brought _; _ } as entry) ->
      dropped t entry;
      Lwt.async (fun () ->
          Lwt.map
            (fun configs ->
              Option.iter
                (fun (config : Config.t) ->
                  let entry = { config; origin = Configured; link = (match config.use with Off | Held -> Off | Demo _ | Live _ -> Starting); attempt = 0; tries = 0; notes = [] } in
                  t.entries <- t.entries @ [ entry ];
                  relinked t entry entry.link;
                  match config.use with Off | Held -> () | Demo _ | Live _ -> Lwt.async (fun () -> connect t entry))
                (List.find_opt (fun (config : Config.t) -> config.name = name && not (List.exists (fun entry -> entry.config.name = name) t.entries)) configs))
            (configured t))
  | Some { origin = Configured; _ } | None -> ()

let changed t = Lwt_condition.wait t.signal

let connected t =
  let rec wait () =
    if List.exists (fun entry -> match entry.link with Starting -> true | _ -> false) t.entries then
      Lwt.bind (Lwt_condition.wait t.signal) wait
    else Lwt.return_unit
  in
  Lwt.pick [ wait (); Lwt_unix.sleep 10. ]

let secrets t =
  let named name =
    let upper = String.uppercase_ascii name in
    List.exists
      (fun word ->
        let size = String.length word in
        List.exists (fun at -> String.sub upper at size = word) (List.init (max 0 (String.length upper - size + 1)) Fun.id))
      [ "TOKEN"; "KEY"; "SECRET"; "PASSWORD"; "PAT"; "CREDENTIAL" ]
  in
  let given vault (config : Config.t) =
    match config.use with
    | Demo (Ok transport) | Live (Ok transport) -> (
        match transport with
        | Stdio { env; _ } ->
            List.concat_map
              (fun (name, pieces) ->
                List.filter_map
                  (function
                    | Config.Secret variable -> Some (`Secret (vault, variable))
                    | Text value -> if named name then Some (`Value value) else None)
                  pieces)
              env
        | Http { credential = Bearer token; _ } | Sse { credential = Bearer token; _ } -> [ `Value token ]
        | Http { credential = Kept variable; _ } | Sse { credential = Kept variable; _ } -> [ `Secret (vault, variable) ]
        | Http { credential = Oauth _; url } | Sse { credential = Oauth _; url } -> [ `Account (vault, "oauth:" ^ url) ]
        | Http { credential = Anonymous | Unset _; _ } | Sse { credential = Anonymous | Unset _; _ } -> []
        | Openapi { token = Some { value; _ }; _ } -> [ `Value value ]
        | Openapi { token = None; _ } -> [])
    | Demo (Error _) | Live (Error _) | Off | Held -> []
  in
  Lwt.bind (configured t) (fun configs ->
      Lwt_list.fold_left_s
        (fun found -> function
          | `Account (vault, account) ->
            Lwt.map
              (function
                | Ok (Some text) -> (
                    Result.fold
                      ~error:(fun _ -> found)
                      ~ok:(fun (tokens : Theirs.tokens) -> found @ List.filter_map Fun.id [ tokens.access_token; tokens.refresh_token; tokens.client_secret ])
                      (Derived.parsed Theirs.tokens_of_json text))
                | Ok None | Error (`Keychain _ | `Vault _) -> found)
              (Vault.find vault account)
          | `Value value -> Lwt.return (found @ [ value ])
          | `Secret (vault, variable) ->
              Lwt.map
                (fun known -> found @ Option.to_list known)
                (Option.fold
                   ~none:(Lwt.map (fun found -> Option.join (Result.to_option found)) (Vault.find vault ("secret:" ^ variable)))
                   ~some:Lwt.return_some
                   (environment ~project:t.project variable)))
        []
        (List.concat_map (given Vault.Keychain) configs
        @ List.concat_map (fun (entry : entry) -> match entry.origin with Brought _ -> given (vault entry) entry.config | Configured -> []) t.entries
        @ List.filter_map
            (fun binding ->
              match String.index_opt binding '=' with
              | Some at when named (String.sub binding 0 at) -> Some (`Value (String.sub binding (at + 1) (String.length binding - at - 1)))
              | Some _ | None -> None)
            (Array.to_list (Unix.environment ()))))

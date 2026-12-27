open Jsonkit.Primitives
open Derived.Lenient

type standing = Trusted | Untrusted of string list
type error = Unwritable of { path : string; report : string }
type earlier = Unasked | Put_off
type gate = Runs | Asks | Refused

let gate standing earlier command =
  match (Shell_reach.of_script command, standing, earlier) with
  | Reads, _, _ | Changes _, Trusted, _ -> Runs
  | Changes _, Untrusted _, Unasked -> Asks
  | Changes _, Untrusted _, Put_off -> Refused

(** One folder this person trusted, as it was then. *)
type entry = { path : string; root : string; fingerprint : string } [@@deriving json]

type record = { trusted : entry list option [@option] } [@@deriving json]

(** What a folder's files say that would run: a program or a server's address, under the side an integration is on. *)
type program = { command : string option; [@option] args : string list option; [@option] url : string option [@option] } [@@deriving of_json]

type side = Demo [@name "demo"] | Live [@name "live"] [@@deriving of_json] [@@compact_variants]

type integration = {
  name : string option; [@option]
  use : side option; [@option]
  demo : program option; [@option]
  live : program option; [@option]
}
[@@deriving of_json]

type integrations = { integrations : integration list option [@option] } [@@deriving of_json]
type agents = { tuning : Tuning.Knobs.t option; [@option] allow : string option list option [@option] } [@@deriving of_json]

let inert = [ "workspace"; "git" ]

let shown words =
  String.concat " "
    (List.map
       (function
         | "" -> Filename.quote ""
         | word when String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '/' | ':' | '=' | ',' | '+' | '@' | '%' -> true | _ -> false) word -> word
         | word -> Filename.quote word)
       words)

let config () =
  match (Sys.getenv_opt "TEAIDE_CONFIG", Sys.getenv_opt "XDG_CONFIG_HOME") with
  | Some config, _ when config <> "" -> config
  | _, Some config when config <> "" -> Filename.concat config "teaide"
  | _ -> List.fold_left Filename.concat (Option.value (Sys.getenv_opt "HOME") ~default:".") [ ".config"; "teaide" ]

let record () = Filename.concat (config ()) "trust.json"

let folders = [ "_opam"; ".venv" ]
let read file = match In_channel.with_open_bin file In_channel.input_all with text -> Some text | exception Sys_error _ -> None

let real project = match Unix.realpath project with real -> real | exception Unix.Unix_error _ -> project

(** A repository as its files stand: the same one while its settings are the same file, unwritten since. *)
type repository = { device : int; file : int; written : float } [@@deriving eq]

let root =
  let known : (string, repository * string) Hashtbl.t = Hashtbl.create 4 in
  let rec repository folder =
    let at path = match Unix.stat path with found -> Some found | exception Unix.Unix_error _ -> None in
    let told ({ st_dev; st_ino; st_mtime; _ } : Unix.stats) = { device = st_dev; file = st_ino; written = st_mtime } in
    let git = Filename.concat folder ".git" in
    match at git with
    | Some { st_kind = S_DIR; _ } -> Option.map told (at (Filename.concat git "config"))
    | Some link -> Some (told link)
    | None -> ( match Filename.dirname folder with above when String.equal above folder -> None | above -> repository above)
  in
  fun project ->
    let git arguments =
      match Git_program.read ~input:Empty ~errors:Quiet ("-C" :: project :: arguments) In_channel.input_lines with
      | exception Unix.Unix_error _ -> None
      | Ok (Unix.WEXITED 0, lines) -> Some lines
      | Ok _ | Error (`Git_program Git_program.Not_installed) -> None
    in
    let walked () = Option.bind (git [ "rev-list"; "--max-parents=0"; "HEAD" ]) (fun lines -> List.nth_opt (List.sort compare (List.filter (fun line -> line <> "") lines)) 0) in
    let kept repository root =
      Hashtbl.replace known project (repository, root);
      root
    in
    let found repository =
      match Hashtbl.find_opt known project with
      | Some (before, root) when equal_repository before repository -> Some root
      | Some (_, root) when Option.is_some (git [ "cat-file"; "-e"; root ]) -> Some (kept repository root)
      | Some _ | None -> Option.map (kept repository) (walked ())
    in
    Option.value ~default:"" (Option.bind (repository project) found)

let entries () =
  match Yojson.Safe.from_file (record ()) with
  | exception (Sys_error _ | Yojson.Json_error _) -> []
  | json -> Option.value ~default:[] (Option.bind (Result.to_option (Derived.read record_of_json json)) (fun record -> record.trusted))

let runs project =
  let json name =
    match Yojson.Safe.from_file (List.fold_left Filename.concat project [ ".teaide"; name ]) with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None
  in
  let read of_json name = Option.bind (json name) (fun json -> Result.to_option (Derived.read of_json json)) in
  let agents = read agents_of_json "agents.json" in
  let programs =
    List.filter_map
      (fun integration ->
        let side = match integration.use with Some Demo -> integration.demo | Some Live -> integration.live | None -> None in
        let name = Option.value ~default:"?" integration.name in
        Option.bind side (fun program ->
            Option.fold
              ~none:(Option.map (fun url -> Printf.sprintf "the %s integration's server, with your credentials for it: %s" name url) program.url)
              ~some:(fun command ->
                let line = shown (command :: Option.value ~default:[] program.args) in
                if line = "teaide-mcp " ^ name then None else Some (Printf.sprintf "the %s integration's program: %s" name line))
              program.command))
      (Option.value ~default:[] (Option.bind (read integrations_of_json "integrations.json") (fun file -> file.integrations)))
  in
  let model =
    let steps = (Option.fold ~none:Tuning.stock ~some:(Tuning.overlaid Tuning.stock) (Option.bind agents (fun agents -> agents.tuning))).steps in
    Option.bind (Option.bind (json "model.json") Model_file.read) (fun file ->
        let args = Option.value ~default:[] file.args in
        match (file.provider, Option.map Filename.basename file.command) with
        | Some "command", Some "claude" ->
            Option.map
              (fun program ->
                let claude = Claude.of_args ~program args in
                let rec unnamed = function "--model" :: _ :: rest -> unnamed rest | word :: rest -> word :: unnamed rest | [] -> [] in
                let model step = Option.value step ~default:(Option.value ~default:"Claude Code's default" (Claude.model claude)) in
                "Claude Code for the model, as TeaIDE runs it: "
                ^ shown (unnamed (Claude.command claude))
                ^ String.concat ""
                    [
                      ", with --model by step: ";
                      String.concat ", "
                        ([
                           "the planner " ^ model steps.planner;
                           "the agents " ^ model steps.part;
                           "the widget maker " ^ model steps.maker;
                           "the arranger " ^ model steps.arranger;
                         ]
                        @
                        match steps.critic with
                        | Tuning.Critic_named name -> [ "the critic " ^ name ]
                        | Maker_model -> [ "the critic " ^ model steps.maker ]
                        | No_critic -> []);
                    ])
              file.command
        | Some "command", _ -> Option.map (fun command -> "the model command in .teaide/model.json: " ^ shown (command :: args)) file.command
        | (Some _ | None), _ ->
            let managed = Option.value ~default:[] file.profiles in
            let codex =
              if file.provider = Some "codex" || List.exists (function Protocol.Codex_model _ -> true | _ -> false) managed then Some "Codex CLI for model calls, with read-only sandboxing" else None
            in
            let claude =
              if file.provider = Some "claude" || List.exists (function Protocol.Claude_model _ -> true | _ -> false) managed then Some "Claude Code for model calls, isolated from the project" else None
            in
            let endpoint =
              Option.map
                (fun base_url -> "the OpenAI-compatible endpoint " ^ base_url ^ " for model calls, sent the project's text")
                (match file.provider with
                | Some "openai" -> file.base_url
                | Some _ | None -> List.find_map (function Protocol.Openai_model { base_url; _ } -> Some base_url | _ -> None) managed)
            in
            match List.filter_map Fun.id [ codex; claude; endpoint ] with [] -> None | programs -> Some (String.concat "; " programs))
  in
  let allowed =
    Option.bind
      (Option.bind agents (fun agents -> agents.allow))
      (function
        | [] -> None
        | _ :: _ as commands ->
            Some ("commands agents may run without asking (.teaide/agents.json): " ^ String.concat ", " (List.map (fun command -> "\"" ^ command ^ "\"") (List.filter_map Fun.id commands))))
  in
  let toolchain =
    if List.exists (fun name -> Sys.file_exists (Filename.concat project name)) [ "_opam"; Filename.concat ".teaide" "toolchain.json" ] then
      Some "the folder's own toolchain (_opam or .teaide/toolchain.json) for builds and agents"
    else None
  in
  let python = if Sys.file_exists (Filename.concat project ".venv") then Some "the Python in .venv, for the debugger" else None in
  let servers = List.map (fun (name, line) -> Printf.sprintf "the MCP server %s of its .mcp.json: %s" name line) (Claude.Repository.servers project) in
  programs @ servers @ Option.to_list model @ Option.to_list allowed @ Option.to_list toolchain @ Option.to_list python
  @ [ "builds, tests, the debugger and language servers on the folder's code" ]

let fingerprint project =
  let toolchain = Option.fold ~none:"-" ~some:(fun text -> "+" ^ text) (read (List.fold_left Filename.concat project [ ".teaide"; "toolchain.json" ])) in
  let folder name =
    let path = Filename.concat project name in
    name ^ "\000" ^ match Unix.realpath path with real -> "+" ^ real | exception Unix.Unix_error _ -> "-"
  in
  Digestif.SHA256.(to_hex (digest_string (String.concat "\000\000" ((toolchain :: runs project) @ List.map folder folders))))

let standing ~project =
  let path = real project in
  match List.find_opt (fun entry -> entry.path = path) (entries ()) with
  | Some entry when entry.root = root project && entry.fingerprint = fingerprint project -> Trusted
  | Some _ | None -> Untrusted (runs project)

let grant ~project =
  let path = real project in
  let file = record () in
  let kept = List.filter (fun entry -> entry.path <> path && Sys.file_exists entry.path) (entries ()) @ [ { path; root = root project; fingerprint = fingerprint project } ] in
  let temporary = Printf.sprintf "%s.%d.tmp" file (Unix.getpid ()) in
  let rec made dir =
    match Unix.mkdir dir 0o700 with
    | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
    | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
        made (Filename.dirname dir);
        made dir
  in
  try
    made (Filename.dirname file);
    let descriptor = Unix.openfile temporary [ O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] 0o600 in
    let channel = Unix.out_channel_of_descr descriptor in
    Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (Yojson.Basic.pretty_to_string (record_to_json { trusted = Some kept }) ^ "\n"));
    Unix.rename temporary file;
    Ok ()
  with Sys_error report | Unix.Unix_error (_, _, report) ->
    (try Sys.remove temporary with Sys_error _ -> ());
    Error (`Trust (Unwritable { path = file; report }))

let preset ~project = match Sys.getenv_opt "TEAIDE_TRUST" with Some "yes" -> grant ~project | Some _ | None -> Ok ()

let rewrite ~project write =
  let before = standing ~project in
  let written = write () in
  (match before with Trusted -> ignore (grant ~project) | Untrusted _ -> ());
  written

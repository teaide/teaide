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
type entry = { path : string; root : string; fingerprint : string }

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

let root project =
  let null = Unix.openfile "/dev/null" [ O_RDWR; O_CLOEXEC ] 0 in
  let output, input = Unix.pipe ~cloexec:true () in
  let found =
    match Unix.create_process "git" [| "git"; "-C"; project; "rev-list"; "--max-parents=0"; "HEAD" |] null input null with
    | exception Unix.Unix_error _ -> ""
    | pid ->
        Unix.close input;
        let text = In_channel.input_all (Unix.in_channel_of_descr output) in
        (try ignore (Unix.waitpid [] pid) with Unix.Unix_error _ -> ());
        Option.value ~default:"" (List.nth_opt (List.sort compare (List.filter (fun line -> line <> "") (String.split_on_char '\n' text))) 0)
  in
  List.iter (fun fd -> try Unix.close fd with Unix.Unix_error _ -> ()) [ null; input; output ];
  found

let entries () =
  let open Yojson.Safe.Util in
  match Yojson.Safe.from_file (record ()) with
  | exception (Sys_error _ | Yojson.Json_error _) -> []
  | json ->
      List.filter_map
        (fun item ->
          match (member "path" item, member "root" item, member "fingerprint" item) with
          | `String path, `String root, `String fingerprint -> Some { path; root; fingerprint }
          | _ -> None
          | exception Type_error _ -> None)
        (match member "trusted" json with `List items -> items | _ -> [] | exception Type_error _ -> [])

let runs project =
  let open Yojson.Safe.Util in
  let json name = match Yojson.Safe.from_file (List.fold_left Filename.concat project [ ".teaide"; name ]) with json -> Some json | exception (Sys_error _ | Yojson.Json_error _) -> None in
  let text key json = match member key json with `String text -> Some text | _ -> None | exception Type_error _ -> None in
  let args json = List.filter_map (function `String arg -> Some arg | _ -> None) (match member "args" json with `List args -> args | _ -> [] | exception Type_error _ -> []) in
  let line json =
    Option.map
      (fun command -> shown (command :: args json))
      (text "command" json)
  in
  let programs =
    Option.fold ~none:[]
      ~some:(fun json ->
        List.filter_map
          (fun entry ->
            match text "use" entry with
            | Some (("demo" | "live") as side) ->
                let name = Option.value ~default:"?" (text "name" entry) in
                Option.fold
                  ~none:(Option.map (fun url -> Printf.sprintf "the %s integration's server, with your credentials for it: %s" name url) (text "url" (member side entry)))
                  ~some:(fun command -> if command = "teaide-mcp " ^ name then None else Some (Printf.sprintf "the %s integration's program: %s" name command))
                  (line (member side entry))
            | Some _ | None -> None
            | exception Type_error _ -> None)
          (match member "integrations" json with `List entries -> entries | _ -> [] | exception Type_error _ -> []))
      (json "integrations.json")
  in
  let model =
    let steps =
      match Option.map (member "tuning") (json "agents.json") with
      | Some (`Assoc _ as tuning) -> (Tuning.overlaid Tuning.stock tuning).steps
      | Some _ | None -> Tuning.stock.steps
      | exception Type_error _ -> Tuning.stock.steps
    in
    Option.bind (json "model.json") (fun json ->
        match (text "provider" json, Option.map Filename.basename (text "command" json)) with
        | Some "command", Some "claude" ->
            Option.map
              (fun program ->
                let claude = Claude.of_args ~program (args json) in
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
              (text "command" json)
        | Some "command", _ -> Option.map (fun command -> "the model command in .teaide/model.json: " ^ command) (line json)
        | (Some _ | None), _ ->
            let managed =
              match member "profiles" json with
              | `List profiles ->
                  List.filter_map
                    (fun profile -> Result.to_option (Protocol.configured_model_parsed (Older.value (Variant "configured_model") profile)))
                    profiles
              | _ -> []
            in
            let codex =
              if text "provider" json = Some "codex" || List.exists (function Protocol.Codex_model _ -> true | _ -> false) managed then Some "Codex CLI for model calls, with read-only sandboxing" else None
            in
            let claude =
              if text "provider" json = Some "claude" || List.exists (function Protocol.Claude_model _ -> true | _ -> false) managed then Some "Claude Code for model calls, isolated from the project" else None
            in
            let endpoint =
              Option.map
                (fun base_url -> "the OpenAI-compatible endpoint " ^ base_url ^ " for model calls, sent the project's text")
                (match text "provider" json with
                | Some "openai" -> text "base_url" json
                | Some _ | None -> List.find_map (function Protocol.Openai_model { base_url; _ } -> Some base_url | _ -> None) managed)
            in
            match List.filter_map Fun.id [ codex; claude; endpoint ] with [] -> None | programs -> Some (String.concat "; " programs))
  in
  let allowed =
    Option.bind (json "agents.json") (fun json ->
        match member "allow" json with
        | `List (_ :: _ as commands) ->
            Some ("commands agents may run without asking (.teaide/agents.json): " ^ String.concat ", " (List.filter_map (function `String command -> Some ("\"" ^ command ^ "\"") | _ -> None) commands))
        | _ -> None
        | exception Type_error _ -> None)
  in
  let toolchain =
    if List.exists (fun name -> Sys.file_exists (Filename.concat project name)) [ "_opam"; Filename.concat ".teaide" "toolchain.json" ] then
      Some "the folder's own toolchain (_opam or .teaide/toolchain.json) for builds and agents"
    else None
  in
  let python = if Sys.file_exists (Filename.concat project ".venv") then Some "the Python in .venv, for the debugger" else None in
  programs @ Option.to_list model @ Option.to_list allowed @ Option.to_list toolchain @ Option.to_list python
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
  let json =
    `Assoc
      [
        ( "trusted",
          `List (List.map (fun entry -> `Assoc [ ("path", `String entry.path); ("root", `String entry.root); ("fingerprint", `String entry.fingerprint) ]) kept) );
      ]
  in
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
    Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (Yojson.Safe.pretty_to_string json ^ "\n"));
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

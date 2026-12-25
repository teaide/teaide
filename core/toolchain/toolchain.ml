module Config = struct
  type t = Opam_switch of string | Command of { program : string; arguments : string list }

  open Jsonkit.Primitives

  type wire = {
    opam_switch : string option; [@option] [@drop_default] [@description "Name or folder of an opam switch, in place of command"]
    command : string list option; [@option] [@drop_default] [@description "Program followed by arguments to prepend to project commands, in place of opam_switch"]
  }
  [@@deriving json, jsonschema]

  let path = Filename.concat ".teaide" "toolchain.json"

  let arguments : t Derived.arguments =
    {
      schema = wire_jsonschema;
      of_json =
        (fun json ->
          match (Derived.Keys.of_json json, wire_of_json json) with
          | Keys [ _ ], { opam_switch = Some switch; command = None } when Option.is_some (Derived.Words.of_string switch) -> Opam_switch switch
          | Keys [ _ ], { opam_switch = None; command = Some (program :: arguments) } when Option.is_some (Derived.Words.of_string program) ->
              Command { program; arguments }
          | _ -> Jsonkit.of_json_error ~json "name one opam_switch or one nonempty command prefix");
    }

  let of_string text =
    Result.map_error (fun _ -> "name one opam_switch or one nonempty command prefix") (Derived.parsed arguments.of_json text)

  let to_string given =
    Yojson.Basic.to_string
      (wire_to_json
         (match given with
         | Opam_switch switch -> { opam_switch = Some switch; command = None }
         | Command { program; arguments } -> { opam_switch = None; command = Some (program :: arguments) }))

  let saved ~project given =
    let path = Filename.concat project path in
    let folder = Filename.dirname path in
    match
      (match Unix.lstat folder with
      | { Unix.st_kind = S_DIR; _ } -> ()
      | _ -> raise (Sys_error (folder ^ " is not a directory")));
      let draft, channel = Filename.open_temp_file ~temp_dir:folder "toolchain-" ".new" in
      Fun.protect
        ~finally:(fun () -> try Sys.remove draft with Sys_error _ -> ())
        (fun () ->
          Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (to_string given ^ "\n"));
          Sys.rename draft path)
    with
    | () -> Ok ()
    | exception (Sys_error report | Unix.Unix_error (_, _, report)) -> Error report

end

type source = Configured of string | Prefixed of { program : string; arguments : string list } | Local of string | Inherited
type t = { source : source; prefix : string option; environment : (string * string) list }

type error =
  | Unreadable_config of { path : string; report : string }
  | Malformed_config of { path : string; reason : string }
  | Opam_missing
  | Opam_refused of { switch : string; status : int; output : string }
  | Environment_malformed of string

type readiness = Ready | Unchecked | Missing of { switch : string; libraries : string * string list }

let environment_of_sexp text =
  let length = String.length text in
  let rec blank i = if i < length && String.contains " \t\r\n" text.[i] then blank (i + 1) else i in
  let malformed i = Error (`Toolchain (Environment_malformed (String.sub text i (min 40 (length - i))))) in
  let quoted i =
    let rec close j = if j >= length then None else match text.[j] with '\\' -> close (j + 2) | '"' -> Some j | _ -> close (j + 1) in
    match if i < length && text.[i] = '"' then close (i + 1) else None with
    | Some finish -> (
        match Scanf.unescaped (String.sub text (i + 1) (finish - i - 1)) with
        | exception (Scanf.Scan_failure _ | Failure _ | End_of_file) -> malformed i
        | value -> Ok (value, finish + 1))
    | None -> malformed (min i length)
  in
  let rec pairs i found =
    let i = blank i in
    if i < length && text.[i] = ')' then Ok (List.rev found, i + 1)
    else if i < length && text.[i] = '(' then
      Result.bind (quoted (blank (i + 1))) (fun (name, next) ->
          Result.bind (quoted (blank next)) (fun (value, next) ->
              let next = blank next in
              if next < length && text.[next] = ')' then pairs (next + 1) ((name, value) :: found) else malformed next))
    else malformed (min i length)
  in
  let start = blank 0 in
  if start < length && text.[start] = '(' then
    Result.bind (pairs (start + 1) []) (fun (found, next) -> if blank next = length then Ok found else malformed next)
  else malformed start

let opam switch =
  let directories = String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")) in
  match
    List.find_opt
      (fun directory -> match Unix.access (Filename.concat directory "opam") [ Unix.X_OK ] with () -> true | exception Unix.Unix_error _ -> false)
      directories
  with
  | None -> Error (`Toolchain Opam_missing)
  | Some directory -> (
      let program = Filename.concat directory "opam" in
      let output, input, errors =
        Unix.open_process_args_full program [| program; "env"; "--switch=" ^ switch; "--set-switch"; "--sexp" |] (Unix.environment ())
      in
      close_out input;
      let printed = In_channel.input_all output and complained = In_channel.input_all errors in
      match Unix.close_process_full (output, input, errors) with
      | Unix.WEXITED 0 -> environment_of_sexp printed
      | (Unix.WEXITED _ | Unix.WSIGNALED _ | Unix.WSTOPPED _) as ended ->
          Error (`Toolchain (Opam_refused { switch; status = Exit_status.code (Exit_status.of_unix ended); output = String.trim complained })))

let inherited () = { source = Inherited; prefix = Sys.getenv_opt "OPAM_SWITCH_PREFIX"; environment = [] }

let configured root =
  let path = Filename.concat root Config.path in
  match In_channel.with_open_bin path In_channel.input_all with
  | text -> Result.map Option.some (Result.map_error (fun reason -> `Toolchain (Malformed_config { path; reason })) (Config.of_string text))
  | exception Sys_error report when Sys.file_exists path -> Error (`Toolchain (Unreadable_config { path; report }))
  | exception Sys_error _ -> Ok None

let detect root =
  let switched source switch =
    Result.map (fun environment -> { source; prefix = List.find_map (function "OPAM_SWITCH_PREFIX", value -> Some value | _ -> None) environment; environment }) (opam switch)
  in
  Result.bind (configured root) (function
    | Some (Config.Opam_switch switch) -> switched (Configured switch) switch
    | Some (Command { program; arguments }) -> Ok { source = Prefixed { program; arguments }; prefix = None; environment = [] }
    | None -> (
        match Sys.is_directory (Filename.concat root "_opam") with
        | true -> switched (Local root) root
        | false | (exception Sys_error _) -> Ok (inherited ())))

let prefix root =
  match configured root with
  | Ok (Some (Config.Command { program; arguments })) -> Some (program, arguments)
  | Ok (Some (Opam_switch _) | None) | Error _ -> None

let wrapped ~root program arguments =
  Option.fold ~none:(program, arguments) ~some:(fun (first, given) -> (first, given @ (program :: arguments))) (prefix root)

let shell ~root command =
  Option.fold ~none:command
    ~some:(fun (program, arguments) -> Filename.quote_command program (arguments @ [ "/bin/sh"; "-c"; command ]))
    (prefix root)

type sexp = Atom of string | Node of sexp list

let readiness t root =
  let parsed text =
    let length = String.length text in
    let rec skip i =
      if i >= length then length
      else
        match text.[i] with
        | ' ' | '\t' | '\n' | '\r' -> skip (i + 1)
        | ';' -> Option.fold ~none:length ~some:(fun j -> skip (j + 1)) (String.index_from_opt text i '\n')
        | _ -> i
    in
    let rec item i =
      let i = skip i in
      if i >= length then (None, length)
      else
        match text.[i] with
        | ')' -> (None, i)
        | '(' ->
            let found, next = items (i + 1) [] in
            (Some (Node found), next)
        | '"' ->
            let rec close j = if j >= length then length else match text.[j] with '\\' -> close (j + 2) | '"' -> j | _ -> close (j + 1) in
            let finish = min length (close (i + 1)) in
            (Some (Atom (String.sub text (i + 1) (finish - i - 1))), finish + 1)
        | _ ->
            let rec stop j = if j >= length || String.contains " \t\n\r();\"" text.[j] then j else stop (j + 1) in
            let finish = stop i in
            (Some (Atom (String.sub text i (finish - i))), finish)
    and items i found = match item i with Some one, next -> items next (one :: found) | None, next -> (List.rev found, next + 1) in
    let rec stanzas i found =
      match item i with
      | Some one, next -> stanzas next (one :: found)
      | None, next when next < length -> stanzas (next + 1) found
      | None, _ -> List.rev found
    in
    stanzas 0 []
  in
  let rec dune_files dir =
    match Sys.readdir dir with
    | exception Sys_error _ -> []
    | names ->
        List.concat_map
          (fun name ->
            let path = Filename.concat dir name in
            match (name, Sys.is_directory path) with
            | ("dune" | "dune-project"), false -> [ path ]
            | _, true when name <> "" && name.[0] <> '.' && name.[0] <> '_' && name <> "node_modules" -> dune_files path
            | _, (true | false) | (exception Sys_error _) -> [])
          (List.sort compare (Array.to_list names))
  in
  let atoms =
    List.filter_map (function Atom text when text <> "" && text.[0] <> '-' && not (String.contains text '%') -> Some text | Atom _ | Node _ -> None)
  in
  let fields names body = List.concat_map (function Node (Atom key :: values) when List.mem key names -> values | Atom _ | Node _ -> []) body in
  let root_of name = List.hd (String.split_on_char '.' name) in
  let defined, used =
    List.fold_left
      (fun (defined, used) stanza ->
        match stanza with
        | Node (Atom ("library" | "executable" | "executables" | "test" | "tests" | "package") :: body) when not (List.mem (Node [ Atom "optional" ]) body) ->
            ( defined @ atoms (fields [ "name"; "names"; "public_name"; "public_names" ] body),
              used
              @ List.concat_map (function Atom _ as one -> atoms [ one ] | Node [ Atom "re_export"; one ] -> atoms [ one ] | Node _ -> []) (fields [ "libraries" ] body)
              @ atoms (fields [ "pps" ] (fields [ "preprocess" ] body)) )
        | Atom _ | Node _ -> (defined, used))
      ([], [])
      (List.concat_map (fun path -> match In_channel.with_open_bin path In_channel.input_all with text -> parsed text | exception Sys_error _ -> []) (dune_files root))
  in
  let own =
    List.map root_of defined
    @ List.filter_map
        (fun name -> if Filename.check_suffix name ".opam" then Some (Filename.chop_suffix name ".opam") else None)
        (Array.to_list (try Sys.readdir root with Sys_error _ -> [||]))
  in
  Option.fold ~none:Unchecked
    ~some:(fun prefix ->
      let lib = Filename.concat prefix "lib" in
      let present name =
        List.exists Sys.file_exists
          [
            Filename.concat (Filename.concat lib name) "META";
            Filename.concat (Filename.concat lib name) "dune-package";
            Filename.concat (Filename.concat lib "ocaml") name;
            Filename.concat (Filename.concat lib "ocaml") (name ^ ".cma");
          ]
      in
      match
        List.sort_uniq compare
          (List.filter (fun name -> not (List.mem name own || present name)) (List.map root_of (List.filter (fun name -> not (List.mem name defined)) used)))
      with
      | [] -> Ready
      | first :: rest ->
          let switch =
            match (t.source, Filename.basename prefix) with
            | Configured switch, _ -> switch
            | (Prefixed _ | Local _ | Inherited), "_opam" -> Filename.dirname prefix
            | (Prefixed _ | Local _ | Inherited), name -> name
          in
          Missing { switch; libraries = (first, rest) })
    t.prefix

let remedy ~switch libraries =
  let names = String.concat " " libraries in
  String.concat "\n"
    [
      Printf.sprintf "The opam switch `%s` lacks what this project's dune files use: %s. Agents would fail at `dune build`, so none started." switch
        (String.concat ", " libraries);
      "";
      "Install them into that switch:";
      "";
      Printf.sprintf "    opam install --switch=%s %s" switch names;
      "";
      "or give the project a switch of its own in its folder, which TeaIDE uses from the core's next start:";
      "";
      "    opam switch create . --deps-only";
      Printf.sprintf "    opam install %s" names;
      "";
      Printf.sprintf
        "A package opam does not know must be pinned from its source first: `opam pin add --switch=%s --no-action <name> <folder>`. \
         A switch or a command prefix can also be named in `.teaide/toolchain.json`."
        switch;
    ]

let apply t = List.iter (fun (name, value) -> Unix.putenv name value) t.environment

type adoption = Adopted of t | Fallen_back of { inherited : t; error : error }

let adopt root =
  match detect root with
  | Ok found ->
      apply found;
      Adopted found
  | Error (`Toolchain error) -> Fallen_back { inherited = inherited (); error }

let holds t path =
  let real path = match Unix.realpath path with found -> Some found | exception Unix.Unix_error _ -> None in
  let npx =
    Option.map
      (fun cache -> Filename.concat cache "_npx")
      (match Sys.getenv_opt "npm_config_cache" with
      | Some cache when cache <> "" -> Some cache
      | _ -> Option.map (fun home -> Filename.concat home ".npm") (Sys.getenv_opt "HOME"))
  in
  Option.bind (if Filename.is_relative path then None else real path) (fun found ->
      List.find_map
        (fun folder -> Option.bind (real folder) (fun folder -> if String.starts_with ~prefix:(folder ^ "/") found then Some found else None))
        (Option.to_list t.prefix @ Option.to_list npx))

(** A source as a program reads it. *)
module Said = struct
  open Jsonkit.Primitives

  type kind = Configured [@name "configured"] | Prefixed [@name "prefixed"] | Local [@name "local"] | Inherited [@name "inherited"]
  [@@deriving to_json, jsonschema] [@@compact_variants]

  type t = { kind : kind; switch : string option; [@option] [@drop_default] command : string list option [@option] [@drop_default] } [@@deriving to_json, jsonschema]
end

let source_jsonschema = Said.t_jsonschema
let source_to_json source =
  Said.to_json
    (match source with
    | Configured switch -> { kind = Configured; switch = Some switch; command = None }
    | Prefixed { program; arguments } -> { kind = Prefixed; switch = None; command = Some (program :: arguments) }
    | Local folder -> { kind = Local; switch = Some folder; command = None }
    | Inherited -> { kind = Inherited; switch = None; command = None })

module Fault = struct
  open Jsonkit.Primitives

  type unreadable = { code : string; path : string; report : string } [@@deriving to_json]
  type malformed = { code : string; path : string; reason : string } [@@deriving to_json]
  type missing = { code : string } [@@deriving to_json]
  type refused = { code : string; switch : string; status : int; output : string } [@@deriving to_json]
  type environment = { code : string; part : string } [@@deriving to_json]
end

let said error =
  match error with
  | Unreadable_config { path; report } -> Printf.sprintf "%s could not be read: %s" path report
  | Malformed_config { path; reason } -> Printf.sprintf "%s is not a toolchain TeaIDE reads: %s" path reason
  | Opam_missing -> "the project asks for an opam switch, but opam is not on the PATH."
  | Opam_refused { switch; status; output } ->
      Option.fold
        ~none:(Printf.sprintf "opam env failed for switch %s (exit %d)." switch status)
        ~some:(Printf.sprintf "opam env failed for switch %s (exit %d): %s" switch status)
        (Derived.Words.spoken (Some output))
  | Environment_malformed part -> Printf.sprintf "opam env printed something TeaIDE cannot read: %s" part

let json_of_error error =
  ((match error with
    | Unreadable_config { path; report } -> Fault.unreadable_to_json { code = "toolchain_unreadable"; path; report }
    | Malformed_config { path; reason } -> Fault.malformed_to_json { code = "toolchain_malformed"; path; reason }
    | Opam_missing -> Fault.missing_to_json { code = "opam_missing" }
    | Opam_refused { switch; status; output } -> Fault.refused_to_json { code = "opam_refused"; switch; status; output }
    | Environment_malformed part -> Fault.environment_to_json { code = "environment_malformed"; part })
    :> Yojson.Safe.t)

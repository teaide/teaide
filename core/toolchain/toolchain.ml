type source = Configured of string | Local of string | Inherited
type t = { source : source; prefix : string option; environment : (string * string) list }

type error =
  | Unreadable_config of { path : string; report : string }
  | Malformed_config of string
  | Opam_missing
  | Opam_refused of { switch : string; status : int; output : string }
  | Environment_malformed of string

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
      | Unix.WEXITED status | Unix.WSIGNALED status | Unix.WSTOPPED status ->
          Error (`Toolchain (Opam_refused { switch; status; output = String.trim complained })))

let inherited () = { source = Inherited; prefix = Sys.getenv_opt "OPAM_SWITCH_PREFIX"; environment = [] }

let detect root =
  let config = Filename.concat (Filename.concat root ".teaide") "toolchain.json" in
  let switched source switch =
    Result.map (fun environment -> { source; prefix = List.assoc_opt "OPAM_SWITCH_PREFIX" environment; environment }) (opam switch)
  in
  match In_channel.with_open_bin config In_channel.input_all with
  | text -> (
      match Yojson.Safe.from_string text with
      | `Assoc fields -> (
          match List.assoc_opt "opam_switch" fields with
          | Some (`String switch) when switch <> "" -> switched (Configured switch) switch
          | _ -> Error (`Toolchain (Malformed_config config)))
      | _ | (exception Yojson.Json_error _) -> Error (`Toolchain (Malformed_config config)))
  | exception Sys_error report when Sys.file_exists config -> Error (`Toolchain (Unreadable_config { path = config; report }))
  | exception Sys_error _ -> (
      match Sys.is_directory (Filename.concat root "_opam") with
      | true -> switched (Local root) root
      | false | (exception Sys_error _) -> Ok (inherited ()))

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
  Option.bind t.prefix (fun prefix ->
      Option.bind (real prefix) (fun prefix ->
          Option.bind (if Filename.is_relative path then None else real path) (fun found ->
              if String.starts_with ~prefix:(prefix ^ "/") found then Some found else None)))

let json_of_source = function
  | Configured switch -> `Assoc [ ("kind", `String "configured"); ("switch", `String switch) ]
  | Local folder -> `Assoc [ ("kind", `String "local"); ("switch", `String folder) ]
  | Inherited -> `Assoc [ ("kind", `String "inherited") ]

let json_of_error = function
  | Unreadable_config { path; report } -> `Assoc [ ("code", `String "toolchain_unreadable"); ("path", `String path); ("report", `String report) ]
  | Malformed_config path -> `Assoc [ ("code", `String "toolchain_malformed"); ("path", `String path) ]
  | Opam_missing -> `Assoc [ ("code", `String "opam_missing") ]
  | Opam_refused { switch; status; output } ->
      `Assoc [ ("code", `String "opam_refused"); ("switch", `String switch); ("status", `Int status); ("output", `String output) ]
  | Environment_malformed part -> `Assoc [ ("code", `String "environment_malformed"); ("part", `String part) ]

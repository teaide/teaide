type t = Session | File of { path : Workspace.Path.t; version : string }
type refusal = Unknown_name | Bad_path of Workspace.Path.refusal

let parse project name =
  let sha text =
    match String.length text with
    | 64 when String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) text -> Some text
    | _ -> None
  in
  let file =
    match (String.index_opt name ':', String.rindex_opt name '@') with
    | Some colon, Some at when String.sub name 0 colon = "file" && at > colon + 1 ->
        Option.map
          (fun version -> (String.sub name (colon + 1) (at - colon - 1), version))
          (sha (String.sub name (at + 1) (String.length name - at - 1)))
    | _ -> None
  in
  match (name, file) with
  | "session", _ -> Ok Session
  | _, Some (path, version) ->
      Result.map_error
        (fun (`Path refusal) -> `Doc (Bad_path refusal))
        (Result.map (fun path -> File { path; version }) (Workspace.Path.parse project path))
  | _, None -> Error (`Doc Unknown_name)

let to_string = function
  | Session -> "session"
  | File { path; version } -> Printf.sprintf "file:%s@%s" (Workspace.Path.relative path) version

let key t = Digestif.SHA256.(to_hex (digest_string (to_string t)))

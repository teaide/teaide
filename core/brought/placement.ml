type t = { agent : string; lane : string; path : string }
type refusal = Unknown_agent of string | Absolute of string | Outside_lane of string | Empty_path

let resolved ~lanes ~agent path =
  let rec walk kept = function
    | [] -> Ok (List.rev kept)
    | ("" | ".") :: rest -> walk kept rest
    | ".." :: rest -> ( match kept with [] -> Error (Outside_lane path) | _ :: up -> walk up rest)
    | part :: rest -> walk (part :: kept) rest
  in
  match List.assoc_opt agent lanes with
  | None -> Error (Unknown_agent agent)
  | Some _ when String.length path > 0 && (path.[0] = '/' || path.[0] = '~' || String.contains path '\000') -> Error (Absolute path)
  | Some lane ->
      Result.bind (walk [] (String.split_on_char '/' (String.map (function '\\' -> '/' | c -> c) path))) (function
        | [] -> Error Empty_path
        | parts -> Ok { agent; lane; path = String.concat "/" parts })

let absolute t = Filename.concat t.lane t.path

let explained = function
  | Unknown_agent agent -> Printf.sprintf "no lane is kept here for %s" agent
  | Absolute path -> Printf.sprintf "%s is not a path inside your lane; give it relative to the lane" path
  | Outside_lane path -> Printf.sprintf "%s climbs out of your lane" path
  | Empty_path -> "give a file's path inside your lane"

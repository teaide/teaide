type t = { port : int; token : string }
type route = Here | There of t

let of_daemon answer =
  let project = Yojson.Safe.Util.member "project" answer in
  match (Yojson.Safe.Util.member "port" project, Yojson.Safe.Util.member "token" project) with
  | `Int port, `String token when port > 0 && token <> "" -> Some { port; token }
  | _ -> None

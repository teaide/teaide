open Jsonkit.Primitives

type t = {
  server : Cloud_wire.Origin.t;
  account : Cloud_wire.Account.t;
  session : Cloud_wire.Session.account Cloud_wire.Session.t;
  device : Cloud_wire.Device.t;
  keys : Cloud_seal.Keys.t;
  via : Cloud_wire.Via.t;
}

type standing = Signed_out | Signed_in of t
type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

let path ~config = Filename.concat config "cloud.json"

let read ~config =
  let path = path ~config in
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error _ when not (Sys.file_exists path) -> Ok Signed_out
  | exception Sys_error report -> Error (`Credentials (Unreadable { path; report }))
  | text -> (
      let ( let* ) = Result.bind in
      let parsed =
        match Yojson.Safe.from_string text with
        | exception Yojson.Json_error report -> Error report
        | json ->
            Result.map_error
              (fun (`Cloud_wire (error : Cloud_wire.Decode.error)) -> error.at ^ ": " ^ error.expected)
              (let* server = Cloud_wire.Origin.of_json "server" json in
               let* account = Result.bind (Cloud_wire.Decode.field "account" json) Cloud_wire.Account.of_json in
               let* session = Cloud_wire.Session.account_of_json "session" json in
               let* device = Result.bind (Cloud_wire.Decode.field "device" json) Cloud_wire.Device.of_json in
               let* keys = Result.bind (Cloud_wire.Decode.field "keys" json) Cloud_seal.Keys.of_json in
               let* via =
                 match Cloud_wire.Decode.field "via" json with
                 | Error _ -> Ok Cloud_wire.Via.Local
                 | Ok _ -> Cloud_wire.Decode.parsed "via" ~expected:"github, google, microsoft, apple, sso or local" Cloud_wire.Via.of_string (Cloud_wire.Decode.string "via" json)
               in
               Ok (Signed_in { server; account; session; device; keys; via }))
      in
      Result.map_error (fun report -> `Credentials (Unreadable { path; report })) parsed)

type wire = { server : string; account : Derived.Foreign.t; session : string; device : Derived.Foreign.t; keys : Derived.Foreign.t; via : string }
[@@deriving to_json]

let write ~config (t : t) =
  let path = path ~config in
  let json =
    wire_to_json
      {
        server = Cloud_wire.Origin.to_string t.server;
        account = Derived.Foreign.taken (Cloud_wire.Account.to_json t.account);
        session = Cloud_wire.Session.to_string t.session;
        device = Derived.Foreign.taken (Cloud_wire.Device.to_json t.device);
        keys = Derived.Foreign.taken (Cloud_seal.Keys.to_json t.keys);
        via = Cloud_wire.Via.to_string t.via;
      }
  in
  match
    let temporary = path ^ ".tmp" in
    let rec folder dir =
      match Sys.file_exists dir with
      | true -> ()
      | false ->
          folder (Filename.dirname dir);
          (try Sys.mkdir dir 0o700 with Sys_error _ -> ())
    in
    folder config;
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel (Yojson.Basic.pretty_to_string json));
    Unix.chmod temporary 0o600;
    Sys.rename temporary path
  with
  | () -> Ok ()
  | exception (Sys_error report | Unix.Unix_error (_, report, _)) -> Error (`Credentials (Unwritable { path; report }))

let forget ~config =
  let path = path ~config in
  match Sys.remove path with
  | () -> Ok ()
  | exception Sys_error _ when not (Sys.file_exists path) -> Ok ()
  | exception Sys_error report -> Error (`Credentials (Unwritable { path; report }))

type failure = { code : string; path : string; report : string } [@@deriving to_json]

let json_of_error error =
  let code, path, report =
    match error with
    | Unreadable { path; report } -> ("cloud_credentials_unreadable", path, report)
    | Unwritable { path; report } -> ("cloud_credentials_unwritable", path, report)
  in
  (failure_to_json { code; path; report } :> Yojson.Safe.t)

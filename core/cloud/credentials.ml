type t = {
  server : Cloud_wire.Origin.t;
  account : Cloud_wire.Account.t;
  session : Cloud_wire.Session.account Cloud_wire.Session.t;
  device : Cloud_wire.Device.t;
  keys : Cloud_seal.Keys.t;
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
               Ok (Signed_in { server; account; session; device; keys }))
      in
      Result.map_error (fun report -> `Credentials (Unreadable { path; report })) parsed)

let write ~config t =
  let path = path ~config in
  let json =
    `Assoc
      [
        ("server", Cloud_wire.Origin.to_json t.server);
        ("account", Cloud_wire.Account.to_json t.account);
        ("session", Cloud_wire.Session.to_json t.session);
        ("device", Cloud_wire.Device.to_json t.device);
        ("keys", Cloud_seal.Keys.to_json t.keys);
      ]
  in
  match
    let temporary = path ^ ".tmp" in
    (try Sys.mkdir config 0o700 with Sys_error _ -> ());
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel (Yojson.Safe.pretty_to_string json));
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

let json_of_error = function
  | Unreadable { path; report } -> `Assoc [ ("code", `String "cloud_credentials_unreadable"); ("path", `String path); ("report", `String report) ]
  | Unwritable { path; report } -> `Assoc [ ("code", `String "cloud_credentials_unwritable"); ("path", `String path); ("report", `String report) ]

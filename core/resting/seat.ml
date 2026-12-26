open Jsonkit.Primitives

type t = { port : int; token : string } [@@deriving json]

let make ~port ~token =
  match (port, Option.map Digestif.SHA256.to_hex (Digestif.SHA256.of_hex_opt token)) with
  | port, _ when port < 1024 || port > 65535 -> Error (`Seat (`Port port))
  | _, Some hex when String.equal hex token -> Ok { port; token }
  | _, (Some _ | None) -> Error (`Seat `Token)

let variable = "TEAIDE_CORE_SEAT"

let hand ~folder ~name t =
  let path = Filename.concat folder (name ^ ".seat") in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc ] 0o600 path (fun channel ->
      output_string channel (Yojson.Basic.to_string (to_json t)));
  path

let taken () =
  Option.bind (Sys.getenv_opt variable) (fun path ->
      let read = match In_channel.with_open_bin path In_channel.input_all with text -> Some text | exception Sys_error _ -> None in
      (try Sys.remove path with Sys_error _ -> ());
      Option.bind read (fun text ->
          Option.bind (Result.to_option (Derived.parsed of_json text)) (fun { port; token } -> Result.to_option (make ~port ~token))))

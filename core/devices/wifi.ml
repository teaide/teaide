type standing = Opened of { lan : Lan.t; port : int } | Closed of { lan : Lan.t; port : int } | Unavailable of string
type error = Unsaved of { path : string; report : string } | No_address of string
type t = { file : string; pinned : Lan.t option }

let create ~home ~pinned = { file = Filename.concat home "wifi.json"; pinned }
let origin ~lan ~port = Lan.origin lan ~port

let address t =
  let found () =
    let probe = Unix.socket Unix.PF_INET Unix.SOCK_DGRAM 0 in
    Fun.protect
      ~finally:(fun () -> Unix.close probe)
      (fun () ->
        Unix.connect probe (Unix.ADDR_INET (Unix.inet_addr_of_string "192.0.2.1", 9));
        match Unix.getsockname probe with Unix.ADDR_INET (address, _) -> Unix.string_of_inet_addr address | Unix.ADDR_UNIX _ -> "")
  in
  let parsed text =
    Result.map_error
      (fun (`Lan refusal) ->
        `Wifi
          (No_address
             (match refusal with
             | Lan.Not_private -> "this computer's address on the network, " ^ text ^ ", is not a private one"
             | Lan.Not_ipv4 | Lan.Bad_port -> "this computer has no IPv4 address on a local network")))
      (Lan.parse text)
  in
  match t.pinned with
  | Some lan -> Ok (lan, Option.value (Lan.port lan) ~default:7777)
  | None -> (
      match found () with
      | exception Unix.Unix_error (problem, _, _) -> Error (`Wifi (No_address ("this computer is on no network: " ^ Unix.error_message problem)))
      | text -> Result.map (fun lan -> (lan, 7777)) (parsed text))

module Wire = struct
  open Jsonkit.Primitives

  type setting = On [@name "on"] | Off [@name "off"] [@@deriving json] [@@compact_variants]

  type t = {
    wifi : setting;
    address : string option; [@option] [@drop_default]
    port : int option; [@option] [@drop_default]
  }
  [@@deriving json]
end

let standing t =
  let kept =
    match Yojson.Safe.from_file t.file with
    | exception (Sys_error _ | Yojson.Json_error _) -> None
    | json -> (
        match Derived.read Wire.of_json json with
        | Ok { wifi = On; address = Some address; port = Some port } ->
            Option.map (fun lan -> Opened { lan; port }) (Result.to_option (Lan.parse address))
        | Ok _ | Error _ -> None)
  in
  Option.value kept
    ~default:
      (Result.fold
         ~ok:(fun (lan, port) -> Closed { lan; port })
         ~error:(fun (`Wifi (Unsaved { report; _ } | No_address report)) -> Unavailable report)
         (address t))

let set t switch =
  let written json =
    let temporary = t.file ^ ".tmp" in
    match
      (try Unix.mkdir (Filename.dirname t.file) 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
      Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
          Out_channel.output_string channel (Yojson.Basic.to_string json));
      Unix.rename temporary t.file
    with
    | exception Sys_error report -> Error (`Wifi (Unsaved { path = t.file; report }))
    | exception Unix.Unix_error (problem, _, _) -> Error (`Wifi (Unsaved { path = t.file; report = Unix.error_message problem }))
    | () -> Ok ()
  in
  match (switch : Protocol.wifi_switch) with
  | Wifi_off -> Result.map (fun () -> standing t) (written (Wire.to_json { wifi = Off; address = None; port = None }))
  | Wifi_on ->
      Result.bind (address t) (fun (lan, port) ->
          Result.map
            (fun () -> Opened { lan; port })
            (written (Wire.to_json { wifi = On; address = Some (Unix.string_of_inet_addr (Lan.address lan)); port = Some port })))

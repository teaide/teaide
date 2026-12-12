open Lwt.Syntax

type error = Refused of Cloud_wire.Problem.t | Unreachable of string | Garbled of string

let call server ~path ?authorization request read =
  let+ answered = Http.exchange server ~path ?authorization request in
  match answered with
  | Error (`Http (Http.Unreachable report)) -> Error (`Client (Unreachable report))
  | Error (`Http (Http.Garbled report)) -> Error (`Client (Garbled report))
  | Ok (200, json) -> Result.map_error (fun (`Cloud_wire (error : Cloud_wire.Decode.error)) -> `Client (Garbled (error.at ^ ": " ^ error.expected))) (read json)
  | Ok (status, json) ->
      Error
        (`Client
           (Result.fold
              ~ok:(fun problem -> Refused problem)
              ~error:(fun (`Cloud_wire _) -> Garbled (Printf.sprintf "status %d: %s" status (Yojson.Safe.to_string json)))
              (Cloud_wire.Problem.of_json json)))

let sign_in server name = call server ~path:"/signin" (Post (Cloud_wire.Sign_in.to_json { name })) Cloud_wire.Sign_in.answer_of_json

let devices server session =
  call server ~path:"/devices" ~authorization:(Cloud_wire.Session.authorization session) Get (fun json ->
      Cloud_wire.Decode.list "devices" Cloud_wire.Device.of_json json)

let revoke server session device =
  call server
    ~path:("/devices/" ^ Cloud_wire.Device.Id.to_string device ^ "/revoke")
    ~authorization:(Cloud_wire.Session.authorization session)
    (Post (`Assoc []))
    (Cloud_wire.Device.Id.of_json "revoked")

let session (credentials : Credentials.t) =
  let* challenge =
    call credentials.server ~path:"/challenge"
      (Post (Cloud_wire.Challenge.request_to_json { device = credentials.device.id }))
      (Cloud_wire.Challenge.of_json "challenge")
  in
  match challenge with
  | Error failure -> Lwt.return_error failure
  | Ok challenge ->
      call credentials.server ~path:"/session"
        (Post
           (Cloud_wire.Proof.to_json
              {
                device = credentials.device.id;
                challenge;
                signature = Cloud_seal.Keys.sign credentials.keys (Cloud_wire.Challenge.statement ~device:credentials.device.id challenge);
              }))
        Cloud_wire.Proof.answer_of_json

let login ~config ~server ~name ~device =
  let* signed = sign_in server name in
  match (signed, Credentials.read ~config) with
  | Error failure, _ | _, Error failure -> Lwt.return_error failure
  | Ok { account; session }, Ok standing -> (
      let* live = devices server session in
      let kept =
        match (standing, live) with
        | Signed_in (known : Credentials.t), Ok live when known.server = server && Cloud_wire.Account.Id.equal known.account.id account.id ->
            List.find_map
              (fun (found : Cloud_wire.Device.t) -> match Cloud_wire.Device.Id.equal found.id known.device.id with true -> Some (found, known.keys) | false -> None)
              live
        | (Signed_out | Signed_in _), (Ok _ | Error _) -> None
      in
      let* enrolled =
        Option.fold
          ~none:
            (let keys = Cloud_seal.Keys.generate () in
             call server ~path:"/devices" ~authorization:(Cloud_wire.Session.authorization session)
               (Post (Cloud_wire.Enrol.to_json { name = device; sign = Cloud_seal.Keys.sign_key keys; box = Cloud_seal.Keys.box_key keys }))
               (fun json -> Result.map (fun device -> (device, keys)) (Cloud_wire.Device.of_json json)))
          ~some:Lwt.return_ok kept
      in
      Lwt.return
        (Result.bind enrolled (fun (device, keys) ->
             let credentials = { Credentials.server; account; session; device; keys } in
             Result.map (fun () -> credentials) (Credentials.write ~config credentials))))

let json_of_error = function
  | Refused problem -> `Assoc [ ("code", `String "cloud_refused"); ("problem", Cloud_wire.Problem.to_json problem) ]
  | Unreachable report -> `Assoc [ ("code", `String "cloud_unreachable"); ("report", `String report) ]
  | Garbled report -> `Assoc [ ("code", `String "cloud_garbled"); ("report", `String report) ]

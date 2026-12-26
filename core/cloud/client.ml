open Jsonkit.Primitives
open Lwt.Syntax

type error = Refused of Cloud_wire.Problem.t | Unreachable of string | Garbled of string

let call server ~path ?authorization request read =
  let+ answered = Http.exchange server ~path ?authorization request in
  match answered with
  | Error (`Http (Http.Unreachable report)) -> Error (`Client (Unreachable report))
  | Error (`Http (Http.Garbled report)) -> Error (`Client (Garbled report))
  | Ok (Named Success, json) -> Result.map_error (fun (`Cloud_wire (error : Cloud_wire.Decode.error)) -> `Client (Garbled (error.at ^ ": " ^ error.expected))) (read json)
  | Ok (status, json) ->
      Error
        (`Client
           (Result.fold
              ~ok:(fun problem -> Refused problem)
              ~error:(fun (`Cloud_wire _) -> Garbled (Printf.sprintf "status %d: %s" (Status.code status) (Yojson.Safe.to_string json)))
              (Cloud_wire.Problem.of_json json)))

let sign_in server name = call server ~path:"/signin" (Post (Cloud_wire.Sign_in.to_json { name })) Cloud_wire.Sign_in.answer_of_json

let offer server = call server ~path:"/sign-in/providers" Get Cloud_wire.Pending.offer_of_json
let start server way = call server ~path:"/sign-in/start" (Post (Cloud_wire.Pending.way_to_json way)) Cloud_wire.Pending.started_of_json
let poll server handle = call server ~path:"/sign-in/poll" (Post (Cloud_wire.Pending.poll_to_json handle)) Cloud_wire.Pending.polled_of_json
let cancel server handle = call server ~path:"/sign-in/cancel" (Post (Cloud_wire.Pending.poll_to_json handle)) (fun _ -> Ok ())

let devices server session =
  call server ~path:"/devices" ~authorization:(Cloud_wire.Session.authorization session) Get Cloud_wire.Device.list_of_json

let revoke server session device =
  call server
    ~path:("/devices/" ^ Cloud_wire.Device.Id.to_string device ^ "/revoke")
    ~authorization:(Cloud_wire.Session.authorization session)
    (Post (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t))
    Cloud_wire.Device.revoked_of_json

let company server session = call server ~path:"/company" ~authorization:(Cloud_wire.Session.authorization session) Get Cloud_wire.Company.standing_of_json

type act = Found of Cloud_wire.Company.founding | Check | Rule of Cloud_wire.Company.rule | Admin of Cloud_wire.Email.t

let run_company server session act =
  let path, asked =
    match act with
    | Found founding -> ("/company", Cloud_wire.Company.founding_to_json founding)
    | Check -> ("/company/check", (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t))
    | Rule rule -> ("/company/rule", Cloud_wire.Company.rule_to_json rule)
    | Admin email -> ("/company/admins", Cloud_wire.Company.admin_to_json email)
  in
  call server ~path ~authorization:(Cloud_wire.Session.authorization session) (Post asked) Cloud_wire.Company.standing_of_json

let pass server session pass =
  call server ~path:"/pass/read" ~authorization:(Cloud_wire.Session.authorization session) (Post (Cloud_wire.Pass.to_json pass)) Cloud_wire.Pass.held_of_json

let session (credentials : Credentials.t) =
  let* challenge =
    call credentials.server ~path:"/challenge"
      (Post (Cloud_wire.Challenge.request_to_json { device = credentials.device.id }))
      Cloud_wire.Challenge.issued_of_json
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

type naming = As_asked | Beside of Cloud_wire.Device.t
type login = { credentials : Credentials.t; naming : naming }

let enrol ~config ~server ({ account; session; via } : Cloud_wire.Sign_in.answer) ~device =
  match Credentials.read ~config with
  | Error failure -> Lwt.return_error failure
  | Ok standing -> (
      let* live = devices server session in
      let listed = Result.value ~default:[] live in
      let keys =
        match standing with
        | Signed_in (known : Credentials.t) when known.server = server -> known.keys
        | Signed_out | Signed_in _ -> Cloud_seal.Keys.generate ()
      in
      let own = Cloud_wire.Public_key.Sign.to_octets (Cloud_seal.Keys.sign_key keys) in
      let holder wanted = List.find_opt (fun (found : Cloud_wire.Device.t) -> Cloud_wire.Name.equal found.name wanted) listed in
      let named =
        Option.fold (holder device) ~none:(device, As_asked) ~some:(fun held ->
            Option.value ~default:(device, As_asked)
              (Seq.find_map
                 (fun number ->
                   Option.bind
                     (Cloud_wire.Name.of_string (Printf.sprintf "%s %d" (Cloud_wire.Name.to_string device) number))
                     (fun free -> Option.fold (holder free) ~none:(Some (free, Beside held)) ~some:(fun _ -> None)))
                 (Seq.init 98 (fun index -> index + 2))))
      in
      let enrol (name, naming) =
        call server ~path:"/devices" ~authorization:(Cloud_wire.Session.authorization session)
          (Post (Cloud_wire.Enrol.to_json { name; sign = Cloud_seal.Keys.sign_key keys; box = Cloud_seal.Keys.box_key keys; kind = Some Computer }))
          (fun json -> Result.map (fun found -> (found, naming)) (Cloud_wire.Device.of_json json))
      in
      let* enrolled =
        match List.find_opt (fun (found : Cloud_wire.Device.t) -> String.equal (Cloud_wire.Public_key.Sign.to_octets found.sign) own) listed with
        | Some ({ kind = Some _; _ } as found) -> Lwt.return_ok (found, As_asked)
        | Some found -> enrol (found.name, As_asked)
        | None -> enrol named
      in
      Lwt.return
        (Result.bind enrolled (fun (device, naming) ->
             let credentials = { Credentials.server; account; session; device; keys; via } in
             Result.map (fun () -> { credentials; naming }) (Credentials.write ~config credentials))))

let login ~config ~server ~name ~device = Lwt_result.bind (sign_in server name) (fun answer -> enrol ~config ~server answer ~device)

type refusal = { code : string; problem : Derived.Foreign.t } [@@deriving to_json]

let json_of_error = function
  | Refused problem -> (refusal_to_json { code = "cloud_refused"; problem = Derived.Foreign.taken (Cloud_wire.Problem.to_json problem) } :> Yojson.Safe.t)
  | Unreachable report -> Http.json_of_error (Unreachable report)
  | Garbled report -> Http.json_of_error (Garbled report)

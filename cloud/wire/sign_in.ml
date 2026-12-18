open Jsonkit.Primitives

type t = { name : Name.t }
type answer = { account : Account.t; session : Session.account Session.t; via : Via.t }

type wire = { name : string } [@@deriving to_json]
type session_answer = { account : Derived.Foreign.t; session : string; via : string } [@@deriving to_json]

let to_json ({ name } : t) = (wire_to_json { name = Name.to_string name } :> Yojson.Safe.t)
let of_json json = Result.map (fun name -> ({ name } : t)) (Name.of_json "name" json)

let answer_to_json ({ account; session; via } : answer) =
  (session_answer_to_json { account = Derived.Foreign.taken (Account.to_json account); session = Session.to_string session; via = Via.to_string via } :> Yojson.Safe.t)

let answer_of_json json =
  let ( let* ) = Result.bind in
  let* account = Result.bind (Decode.field "account" json) Account.of_json in
  let* session = Session.account_of_json "session" json in
  let* via = Decode.parsed "via" ~expected:"github, google, microsoft, apple, sso or local" Via.of_string (Decode.string "via" json) in
  Ok ({ account; session; via } : answer)

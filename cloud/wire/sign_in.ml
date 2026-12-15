open Jsonkit.Primitives

type t = { name : Name.t }
type answer = { account : Account.t; session : Session.account Session.t }

type wire = { name : string } [@@deriving to_json]
type session_answer = { account : Derived.Foreign.t; session : string } [@@deriving to_json]

let to_json ({ name } : t) = (wire_to_json { name = Name.to_string name } :> Yojson.Safe.t)
let of_json json = Result.map (fun name -> ({ name } : t)) (Name.of_json "name" json)

let answer_to_json ({ account; session } : answer) =
  (session_answer_to_json { account = Derived.Foreign.taken (Account.to_json account); session = Session.to_string session } :> Yojson.Safe.t)

let answer_of_json json =
  Result.bind (Decode.field "account" json) (fun account ->
      Result.bind (Account.of_json account) (fun account -> Result.map (fun session -> ({ account; session } : answer)) (Session.account_of_json "session" json)))

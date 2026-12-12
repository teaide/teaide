type t = { name : Name.t }
type answer = { account : Account.t; session : Session.account Session.t }

let to_json { name } = `Assoc [ ("name", Name.to_json name) ]
let of_json json = Result.map (fun name -> { name }) (Name.of_json "name" json)
let answer_to_json { account; session } = `Assoc [ ("account", Account.to_json account); ("session", Session.to_json session) ]

let answer_of_json json =
  Result.bind (Decode.field "account" json) (fun account ->
      Result.bind (Account.of_json account) (fun account -> Result.map (fun session -> { account; session }) (Session.account_of_json "session" json)))

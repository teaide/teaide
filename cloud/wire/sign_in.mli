(** Signing in by name: the dev identity's pseudo sign-in. The first one on a fresh server makes the account. *)

type t = { name : Name.t }

type answer = { account : Account.t; session : Session.account Session.t }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
val answer_to_json : answer -> Yojson.Safe.t
val answer_of_json : Yojson.Safe.t -> (answer, [> `Cloud_wire of Decode.error ]) result

(** Signing in: the account a sign-in reached, its session, and what it was signed in with. The local sign-in by name
    ([t]) works only on a server started with it on. *)

type t = { name : Name.t }

type answer = { account : Account.t; session : Session.account Session.t; via : Via.t }

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result
val answer_to_json : answer -> Yojson.Safe.t
val answer_of_json : Yojson.Safe.t -> (answer, [> `Cloud_wire of Decode.error ]) result

(** Evidence that a person holds a right: commands that need one take it, so a command no role allows cannot run. *)

type t = private { member : Member.t; right : Right.t }
type refusal = Lacks of { handle : Handle.t; role : Role.t; right : Right.t }

val grant : Member.t -> Right.t -> (t, [> `Permit of refusal ]) result

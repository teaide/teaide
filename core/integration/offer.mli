(** A tool whose arguments read as one call of a family: the hub hosts it, and an agent's own turn reads the same call
    without the hub. *)

type 'call t =
  | Offer : { name : string; about : string; access : Client.access; arguments : 'a Derived.arguments; call : 'a -> 'call } -> 'call t

val served : touches:('call -> Touch.t) -> ('call -> given:Yojson.Safe.t -> (Yojson.Safe.t, Yojson.Safe.t) result Lwt.t) -> 'call t -> Hub.served

(** Why a family has no such call. *)
type error =
  | Unoffered of string  (** A tool that is none of the family. *)
  | Malformed of string  (** What is wrong in the arguments, in words for who sent them. *)

val read : 'call t list -> tool:string -> Yojson.Safe.t -> ('call, [> `Offer of error ]) result

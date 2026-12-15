(** A core of the account (a Mac, a phone's core), known by the public halves of its own keys. *)

(** [d_] and 32 hex digits. *)
module Id : Ident.S

type t = {
  id : Id.t;
  name : Name.t;
  sign : Public_key.Sign.t;
  box : Public_key.Box.t;
  kind : Kind.t option;  (** What its enrolment recorded it is; none for a device enrolled before kinds were. *)
}

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result

val list_to_json : t list -> Yojson.Safe.t
val list_of_json : Yojson.Safe.t -> (t list, [> `Cloud_wire of Decode.error ]) result

val revoked_to_json : Id.t -> Yojson.Safe.t
val revoked_of_json : Yojson.Safe.t -> (Id.t, [> `Cloud_wire of Decode.error ]) result

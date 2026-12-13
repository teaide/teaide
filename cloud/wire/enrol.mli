(** A core adds itself to the account with the public halves of the keys it made, and says what it is. *)

type t = {
  name : Name.t;
  sign : Public_key.Sign.t;
  box : Public_key.Box.t;
  kind : Kind.t option;  (** What the device is; none from a client older than kinds. *)
}

val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Cloud_wire of Decode.error ]) result

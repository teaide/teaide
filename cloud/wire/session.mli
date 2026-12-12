(** A bearer the server mints, sent only in an [Authorization] header: one for the account, one per device link. *)

(** Manages the account's devices. *)
type account

(** Opens one device's link. *)
type device

type 'kind t

(** Which kind of session a header carries. *)
type bearer = Account of account t | Device of device t

val fresh_account : (int -> string) -> account t
val fresh_device : (int -> string) -> device t
val secret : _ t -> string
val to_string : _ t -> string
val account_of_string : string -> account t option
val device_of_string : string -> device t option
val authorization : _ t -> string
val of_authorization : string -> bearer option
val to_json : _ t -> Yojson.Safe.t
val account_of_json : string -> Yojson.Safe.t -> (account t, [> `Cloud_wire of Decode.error ]) result
val device_of_json : string -> Yojson.Safe.t -> (device t, [> `Cloud_wire of Decode.error ]) result

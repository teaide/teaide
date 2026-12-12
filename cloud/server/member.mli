(** A live device of the account that proved itself with a device session. *)

type t = { account : Cloud_wire.Account.Id.t; device : Cloud_wire.Device.t }

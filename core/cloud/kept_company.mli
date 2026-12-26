(** How the account last stood with companies, kept beside the credentials, so a company's rule holds from the start,
    before the cloud answers and while it does not. *)

val read : config:string -> Cloud_wire.Company.standing option
val write : config:string -> Cloud_wire.Company.standing option -> unit

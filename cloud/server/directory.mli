(** What the internet says of a company's domain: its TXT records, where its mail goes, and the Microsoft tenant holding it. *)

(** A domain that holds the record its company was given. *)
type proven = private {
  domain : Cloud_wire.Domain.t;
  provider : Cloud_wire.Provider.t;  (** Where a work address at the domain signs in. *)
  tenant : string option;
}

(** The records read of a domain: its TXT texts, its mail servers (each ending in a dot), and its Microsoft tenant. *)
type records = { texts : string list; servers : string list; tenant : string option }

val proven : Cloud_wire.Domain.t -> record:string -> records -> proven option
val look : Config.t -> Cloud_wire.Domain.t -> (records, [> `Directory of string ]) result Lwt.t

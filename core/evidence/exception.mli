(** What an auditor should look at in a change: each one names the change it is in. *)

type kind =
  | Merged_without_independent_approval of Record.absence
  | Granted_always of { consent : string; what : string }  (** A consent answered "Always", so later calls ran unasked. *)
  | Steered_call_allowed of { consent : string; what : string; sources : string list }
      (** A call shaped by outside text that a person allowed. *)
  | Tests_not_run  (** The writing agent ran no test before it staged the change. *)
  | Tests_failed of { command : string; code : int }  (** The last test the writing agent ran exited with this code. *)

type t = { change : string; kind : kind }

val of_record : Record.t -> t list
val explained : kind -> string
val to_json : t -> Yojson.Safe.t

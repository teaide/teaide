(** The programs this process started. *)

(** Collects those that ended even when the system's signal of it never came, for as long as it runs. *)
val collected : unit -> 'a Lwt.t

(** Runs a program for as long as the work with it lasts. Work that breaks or is cancelled ends the program too: it is
    asked to stop and, a second later, made to. *)
val within : ?cwd:string -> ?env:string array -> Lwt_process.command -> (Lwt_process.process_full -> 'a Lwt.t) -> 'a Lwt.t

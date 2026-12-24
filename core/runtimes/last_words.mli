(** What a program writes on stderr: each line goes on to the core's own log under the program's name, and the last of
    them are kept to say why it ended. *)

type t

(** Reads the channel until it closes. *)
val heard : name:string -> Lwt_io.input_channel -> t

(** The last lines, once the program closed its stderr or a second passed. *)
val said : t -> string list Lwt.t

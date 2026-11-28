(** Whether a piece of work touches what a person sees, so its agent follows the design workflow: the words of its
    task, or the files it works on. *)

(** Why the work counts as UI work. *)
type evidence = Words of string list | Files of string list

val evidence : task:string -> touching:string list -> evidence option

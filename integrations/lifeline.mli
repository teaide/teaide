(** A child of TeaIDE's core ends with it: once the process that started it is gone, it exits, cleaning up what it
    started, and is cut short if that takes longer than a few seconds. *)

val held : unit -> unit

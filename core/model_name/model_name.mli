(** A model by the words a person or an agent calls it. *)

(** One that can be meant: its code, the name its provider gives it, and what picking it means. *)
type 'pick candidate = { code : string; name : string; pick : 'pick }

(** Which are meant: the one with that very code or name, else the only one whose code or name holds the words' letters
    and numbers in a row, else the newest when those that hold them differ only in their version, else none or several.
    One code offered twice is one model, the first. *)
type 'pick meant = One of 'pick candidate | Several of 'pick candidate list | Nobody

(** One of each code, the first. *)
val distinct : 'pick candidate list -> 'pick candidate list

val meant : string -> 'pick candidate list -> 'pick meant

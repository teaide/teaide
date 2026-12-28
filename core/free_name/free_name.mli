(** Names TeaIDE makes from people's words for branches, folders and keys. *)

(** The words of a text in a-z and 0-9, joined by dashes; [None] when it has none, as in Cyrillic. *)
val slug : string -> string option

(** The wanted name, or it with the lowest number from 2 that no taken name is, holds as its folder or lies in. *)
val free : taken:string list -> string -> string

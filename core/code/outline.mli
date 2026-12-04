(** What a source file declares at its top level, read lexically, line by line: the module it names (Elm's module
    line, Go's package) and each definition with its name, line and signature, a line of at most 160 bytes. Definitions
    nested in a block, a class or a module are left out. *)

(** One top-level definition: [name] as code calls it, the line it starts on (from 1), and its head as one line: an
    OCaml [val] or Elm annotation whole, a function up to its body, a type up to its [=]. *)
type definition = { name : string; line : int; signature : string }

type t = { module_name : string option; definitions : definition list }

val read : Language.t -> string -> t

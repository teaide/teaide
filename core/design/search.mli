(** Ranked search over the design data that ships with the [ui-ux-pro-max] skill: BM25 over each row's searched
    columns, best first, ties in file order. *)

(** What is searched: a CSV of the skill's [data/] and the columns its words come from. *)
module Domain : sig
  type t = private Style | Palette | Typography | Ux | Chart | Product | Stack of string  (** A stack of [stacks]. *)

  val of_string : stack:string option -> string -> t option
  val to_string : t -> string
  val names : string list
  val stacks : string list
end

(** One CSV: its header and rows, indexed over some of its columns. *)
module Table : sig
  type t

  val make : header:string list -> searched:string list -> string list list -> t
  val rows : t -> int
end

(** A row that matched: its number in the file (the first data row is 1), its score, and its columns. *)
type hit = { row : int; score : float; fields : (string * string) list }

val tokens : string -> string list
val rank : Table.t -> query:string -> limit:int -> hit list
val row : Table.t -> int -> hit option

(** Why a search could not run. *)
type error = Unreadable of string | Malformed of { file : string; record : int }

(** The tables of one data folder, read once each. *)
type t

val open_ : data:string -> t
val table : t -> Domain.t -> (Table.t, [> `Search of error ]) result

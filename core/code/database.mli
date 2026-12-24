(** The code index's SQLite file, read and written by one connection, one caller at a time. SQLite reads the pages a
    query needs, so what the file holds costs no memory. *)

type t

(** Where it is kept: in this file, or in a temporary one SQLite deletes when it is closed. *)
type place = File of string | Temporary

(** Why a change was not made: SQLite's report. The file is as it was before the change. *)
type error = Failed of string

(** Opens it, with its tables. A file that does not read as this database is made anew; where none can be, it is [Temporary]. *)
val opened : place -> t

(** What was read, or [none] when the file did not read; a damaged file is made anew, empty. *)
val reading : t -> none:'a -> ([ `RO | `WR ] Statements.Sql.connection -> 'a) -> 'a

(** Makes a change whole or not at all. *)
val writing : t -> ([ `RO | `WR ] Statements.Sql.connection -> 'a) -> ('a, [> `Database of error ]) result

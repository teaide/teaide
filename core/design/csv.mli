(** Comma-separated values as RFC 4180 writes them: fields in double quotes may hold commas, line breaks and doubled
    quotes; records end with LF or CRLF. *)

type error = Unclosed_quote of int  (** A quoted field still open at the end, starting at this record. *)

val parse : string -> (string list list, [> `Csv of error ]) result
val print : string list list -> string

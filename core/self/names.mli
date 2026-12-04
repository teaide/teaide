(** How things are called, in English and Russian: the words of a phrase as people type them, the key a name is
    compared by (its words without fillers such as "the", "panel", "please", "на"), names derived from what is
    interpreted (a module's name split into words, the short name a doc comment opens with), and how near a misspelt
    word is to a name (D32): an edit distance in letters, with swaps, bounded by the word's length. A word fits another
    when they are equal, one begins the other, one is a misspelling of the other, or they share a stem across English
    and Russian ("тестами" fits "test", "индекс" fits "index"). *)

val words : string -> string list
val key : string -> string
val of_module : string -> string
val doc_of_source : string -> string option
val of_doc : string -> string option
val distance : string -> string -> int
val bound : string -> int
val fits : string -> string -> bool

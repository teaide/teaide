(** The machines an ssh config names: each [Host] alias written without a pattern, with the first HostName, User, Port
    and ProxyJump given for it, as ssh takes the first value. [Include]s are followed (a relative path from [~/.ssh],
    a glob expanded) at most 16 deep; [Match] blocks are skipped; a [Host] pattern with [*], [?] or [!] is no machine.
    Nothing else of the config is kept, and a value that is not a plain host name, user, port or jump (a path, a
    command, anything with a space) is dropped. *)

(** One machine the config names. *)
type entry = private { alias : string; hostname : string option; user : string option; port : int option; jump : string option }

(** How the config's files are reached: a file's text by its path, and the files a glob names, sorted. *)
type files = { read : string -> string option; matching : string -> string list }

val on_disk : files
val parsed : home:string -> files -> string -> entry list

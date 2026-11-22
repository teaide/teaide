(** Keyed settings across the scopes of the workspace program (docs/os.md §2.2), as VS Code's default, user and
    workspace settings: each scope sets keys, the higher scope wins per key, a key set to [Cleared] shadows the scopes
    under it, and a key an organization's policy locks resolves to the lock whatever the scopes say. A scope's
    [settings.json] is an object of keys; [null] clears a key, and a missing file is no settings. [over ~top below]
    is associative, [empty] on either side is its identity, and [over ~top:a a = a]. *)

type 'v entry = Set of 'v | Cleared

type 'v t

(** Why a settings file did not read. *)
type error = Not_an_object of string | Unreadable of { path : string; report : string }

val empty : 'v t
val of_list : (string * 'v entry) list -> 'v t
val bindings : 'v t -> (string * 'v entry) list

val over : top:'v t -> 'v t -> 'v t

val resolve : locks:'v t -> 'v t -> string -> 'v option
val resolved : locks:'v t -> 'v t -> (string * 'v) list
val of_json : Yojson.Safe.t -> (Yojson.Safe.t t, [> `Settings of error ]) result

val read : string -> (Yojson.Safe.t t, [> `Settings of error ]) result

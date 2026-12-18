(** Where an integration's secrets are kept: the macOS login Keychain ([Keychain]), or a folder of their own with one
    file per account, readable only by this user, such as an installed app's [secrets] folder. *)

type t = Keychain | Folder of string

type error = Unreadable of { path : string; report : string } | Unwritable of { path : string; report : string }

val find : t -> string -> (string option, [> `Keychain of Keychain.error | `Vault of error ]) result Lwt.t
val store : t -> string -> string -> (unit, [> `Keychain of Keychain.error | `Vault of error ]) result Lwt.t
val error_to_json : error -> Yojson.Basic.t

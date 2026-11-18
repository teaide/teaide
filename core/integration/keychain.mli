(** Secrets kept as generic passwords of the service [TeaIDE] in the macOS login Keychain,
    through the [security] tool; the secret never appears in a command line. *)

type error =
  | Unavailable of string  (** The [security] tool could not be started, with the reason. *)
  | Refused of int  (** [security] exited with this code. *)
  | Unsafe_account of string  (** An account name that cannot be quoted for [security]. *)

val find : string -> (string option, [> `Keychain of error ]) result Lwt.t
val store : string -> string -> (unit, [> `Keychain of error ]) result Lwt.t
val json_of_error : error -> Yojson.Safe.t

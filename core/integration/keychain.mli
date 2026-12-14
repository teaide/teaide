(** Secrets kept as generic passwords of the service [TeaIDE] in the macOS login Keychain, through the [security] tool;
    the secret never appears in a command line. [security] runs only against a login keychain that exists under
    [$HOME/Library/Keychains], named explicitly, so macOS never asks to create or reset one. [TEAIDE_KEYCHAIN=memory]
    (tests only) keeps them in this process instead and never runs [security]. *)

type error =
  | Unavailable of string  (** The [security] tool could not be started, with the reason. *)
  | Missing of string  (** This machine or [HOME] has no login keychain; carries where it was looked for. *)
  | Turned_off  (** [TEAIDE_KEYCHAIN=off]: tests, and machines that keep secrets out of the Keychain. *)
  | Refused of int  (** [security] exited with this code. *)
  | Unsafe_account of string  (** An account name that cannot be quoted for [security]. *)

val find : string -> (string option, [> `Keychain of error ]) result Lwt.t
val store : string -> string -> (unit, [> `Keychain of error ]) result Lwt.t
val error_to_json : error -> Yojson.Basic.t

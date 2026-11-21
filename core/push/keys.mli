(** Where the VAPID key lives: the macOS login Keychain or a 0600 file of the core's own, never the repository. *)

type store =
  | Keychain  (** A generic password of the TeaIDE service, account "push-vapid". *)
  | File of string  (** This file, created with mode 0600 in an existing directory. *)

type error =
  | Unreadable of string  (** The stored key could not be read or is not a key; carries the reason. *)
  | Unwritable of string  (** A fresh key could not be stored; carries the reason. *)

val load : store -> (Vapid.t, [> `Keys of error | `Keychain of Integration.Keychain.error ]) result Lwt.t

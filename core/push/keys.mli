(** Where the VAPID key lives: the macOS login Keychain or a 0600 file of the core's own, never the repository. The key
    is read or made on the first ask (a device turns notifications on, or a push is due), never at startup. *)

type store =
  | Keychain of { otherwise : string }
      (** A generic password of the TeaIDE service, account "push-vapid"; the file [otherwise] when there is no Keychain. *)
  | File of string  (** This file, created with mode 0600. *)

(** Where the key was found or made. *)
type kept =
  | In_keychain
  | In_file of string  (** The file the store named. *)
  | Instead_of_keychain of { path : string; reason : string }  (** The Keychain could not hold it, for [reason]. *)

type error =
  | Unreadable of string  (** The stored key could not be read or is not a key; carries the reason. *)
  | Unwritable of string  (** A fresh key could not be stored; carries the reason. *)

(** A key that is loaded once, on the first [get]. *)
type t

val lazily : store -> t
val get : t -> (Vapid.t * kept, [ `Keys of error | `Keychain of Integration.Keychain.error ]) result Lwt.t

(** The person's layer of the workspace packs (docs/os.md §2.2, §3.6): [packs/<pack>/] under the person's TeaIDE
    folder ([$TEAIDE_CONFIG], else [$XDG_CONFIG_HOME/teaide], else [~/.config/teaide]). The core reads it before the
    project's and the shipped packs, so a layout saved there is theirs in every project. [save] writes a layout as
    [<folder>/<pack>/<module>.elm] and answers the path. *)

(** Why a layout was not saved. *)
type error =
  | Unreadable of Frame.error  (** The frame the compositor sent is not a frame. *)
  | Unnamed of string  (** Not a pack's name: lower-case letters, digits and dashes. *)
  | Unwritable of { path : string; report : string }

val folder : unit -> string

val save : folder:string -> pack:string -> name:string -> Yojson.Safe.t -> (string, [> `Layer of error ]) result

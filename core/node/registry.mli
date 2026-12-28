(** The daemon's projects, each a folder identified by device and inode, so a symlink or a move never makes a second workspace. *)

(** A folder: its real path, and the device and inode that stay with it when it moves. *)
module Folder : sig
  type t = private { real : string; device : int; inode : int }

  type error =
    | Missing of string  (** Nothing at that path. *)
    | Not_a_directory of string

  (** Whether two are one folder, wherever each was found. *)
  type identity = Same | Other

  val compared : t -> t -> identity
  val resolve : string -> (t, [> `Folder of error ]) result
  val make : real:string -> device:int -> inode:int -> t
  val json_of_error : error -> Yojson.Safe.t
end

(** A registered project, [p1], [p2]…; ids are never reused. *)
type entry = private { id : string; folder : Folder.t }

type t

(** What opening a folder did. *)
type opened =
  | Added of entry
  | Known of entry  (** Registered already, at the same path. *)
  | Moved of { entry : entry; from : string }  (** Registered already at another path: the folder was moved. *)
  | Replaced of { entry : entry; gone : entry }  (** Another folder now stands at a registered path; that entry is gone. *)

type error = Malformed of string  (** The saved registry is not what [to_json] writes. *)

val empty : t
val open_ : t -> Folder.t -> t * opened
val close : t -> string -> t * entry option
val find : t -> string -> entry option
val entries : t -> entry list
val to_json : t -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (t, [> `Registry of error ]) result

(** The registry saved in this file; empty when there is none or it is not one this version writes. *)
val saved : string -> t

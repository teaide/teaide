(** A layout's frame as a workspace pack writes it (the [Desktop.Frame] of [core/widgets/lib/Desktop.elm]): the rail,
    the three docks with their grids, and the documents the centre opens first. It reads from the JSON a program's
    view becomes on the wire, and writes back as Elm (docs/os.md §3.6, Save layout as code): a layer of the workspace
    program that puts that layout in place of the one of the same name below it, in a module named after the pack,
    [Layout], and the name's letters and digits in CamelCase ([classic-ide], ["My focus"] → [ClassicIdeLayoutMyFocus]). *)

type axis = Across | Down

(** A dock's arrangement; a split has two parts or more by construction. *)
type grid = Split of axis * (int * grid) * (int * grid) * (int * grid) list | Stack of string list * string * string list

type shown = Shown | Hidden
type dock = { grid : grid option; size : int; shown : shown }

(** A document of the centre. *)
type ref_ = File of string | Line of string * int | Review of string | Hosted of string | Agents_board | Gallery | Projects

type t = { rail : string list; foot : string list; left : dock; right : dock; bottom : dock; center : ref_ list }

(** Why a frame did not read: the part that did not fit, and what was there. *)
type error = Misshaped of { part : string; found : string }

val of_wire : Yojson.Safe.t -> (t, [> `Frame of error ]) result
val ref_of_wire : Yojson.Safe.t -> (ref_, [> `Frame of error ]) result
val to_wire : t -> Yojson.Safe.t

val module_name : pack:string -> name:string -> string

val to_elm : pack:string -> name:string -> t -> string

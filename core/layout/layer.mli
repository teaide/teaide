(** Save layout as code (docs/os.md §3.6): a layout written as a layer of the workspace program into the person's
    layers ([<config>/workspace/], see [Layers.Stack]), so it applies over the starter and every scope under the person's
    in every project. [save] writes [<folder>/<module>.elm] and answers the path. *)

(** Why a layout was not saved. *)
type error =
  | Unreadable of Frame.error  (** The frame the compositor sent is not a frame. *)
  | Unnamed of string  (** Not a pack's name: lower-case letters, digits and dashes. *)
  | Unwritable of { path : string; report : string }

val save : folder:string -> pack:string -> name:string -> Yojson.Safe.t -> (string, [> `Layer of error ]) result

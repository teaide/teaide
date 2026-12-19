(** A layout's frame as a workspace pack writes it (the [Desktop.Frame] of [core/widgets/lib/Desktop.elm]): the rail,
    the three docks with their grids, and the centre (the documents it opens first, its tiles, or its start screen). It reads from the JSON a program's
    view becomes on the wire, and writes back as Elm (docs/os.md §3.6, Save layout as code): a layer of the workspace
    program that puts that layout in place of the one of the same name below it, in a module named after the pack,
    [Layout], and the name's letters and digits in CamelCase ([classic-ide], ["My focus"] → [ClassicIdeLayoutMyFocus]). *)

type axis = Across | Down

(** A dock's arrangement; a split has two parts or more by construction. *)
type grid = Split of axis * (int * grid) * (int * grid) * (int * grid) list | Stack of string list * string * string list

type shown = Shown | Hidden
type dock = { grid : grid option; size : int; shown : shown }

(** A document of the centre. *)
type ref_ = File of string | Line of string * int | Review of string | Newest_review | Hosted of string | Agents_board | Gallery | Projects | Store

(** How a tiled layout turns the order of the tiles into splits. *)
type tiler = Dwindle | Master | Even

(** How a workspace lays its tiles out: tiled along an axis, or one at a time coming back to that layout. *)
type tiling = Tiled of tiler * axis | Monocle of tiler * axis

type tile = View_tile of string | Document_tile of ref_
type kind = Files | Reviews | Screens | Places

(** A workspace of a tiled centre: its name, its layout, its tiles in order, the kinds of document it takes. *)
type space = { name : string; takes : kind list; tiles : tile list; tiling : tiling }

(** A live tile's size on a start screen ([Widget.TileSize]). *)
type size = Small | Medium | Wide | Large

(** What a live tile is pinned to ([Desktop.Pin]): a view, a document, a command, an agent's goal, a thread, an integration. *)
type pin = View_pin of string | Document_pin of ref_ | Command_pin of string | Agent_pin of string | Thread_pin of string | Integration_pin of string

(** A live tile: what it is pinned to, and its size. *)
type pinned = { pin : pin; size : size }

(** A group of live tiles on a start screen: its name and its tiles in order. *)
type group = { name : string; tiles : pinned list }

(** A page of a home screen ([Desktop.Page]): its widgets in order, each in the first place it fits on a grid four
    cells wide and three high (small 1×1, medium 1×2, wide 2×1, large 2×2); built only by [of_pinned], so no page holds
    more than its cells. *)
module Page : sig
  type t

  val of_pinned : pinned list -> t option
  val pinned : t -> pinned list
end

(** A home screen: the dock's apps in order, and the pages of widgets after the first. *)
type home = { dock : pin list; pages : Page.t list }

(** The centre: documents opened the first time, documents with a view filling the centre while none is open (a start
    surface), a view that always fills it with the documents in the code panel beside it, a tiling of views and
    documents over workspaces, a start screen of groups of live tiles, or a home screen. *)
type center = Documents of ref_ list | Welcome of string | Canvas of string | Tiles of space list | Start of group list | Home of home

type t = { rail : string list; foot : string list; left : dock; right : dock; bottom : dock; center : center }

(** Why a frame did not read: the part that did not fit, and what was there. *)
type error = Misshaped of { part : string; found : string }

val of_wire : Yojson.Safe.t -> (t, [> `Frame of error ]) result
val ref_of_wire : Yojson.Safe.t -> (ref_, [> `Frame of error ]) result
val to_wire : t -> Yojson.Safe.t

val module_name : pack:string -> name:string -> string

val to_elm : pack:string -> name:string -> t -> (string, [> `Module_name of Elm_source.Module_name.error ]) result

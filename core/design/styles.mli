(** The computed styles and boxes of a page's visible elements as one shot saw them ([styles.js]), and what changed
    between two shots: elements that moved or resized, styles that changed, elements only one shot has. *)

(** One element: its position in the document's tree, a readable selector, its own text, its box in page pixels and
    its computed styles. *)
type element = {
  key : string;
  where : string;
  text : string;
  box : box;
  styles : (string * string) list;
}

and box = { x : float; y : float; width : float; height : float }

type t

val of_json : Yojson.Safe.t -> t
val elements : t -> element list
val make : element list -> t

(** An element in both shots and how it changed: its box's moves, and each style that differs, before and after. *)
type changed = { element : element; moved : box option; restyled : (string * (string * string)) list }

type diff = { changed : changed list; added : element list; removed : element list }

val diff : before:t -> after:t -> diff
val diff_json : diff -> Yojson.Safe.t

(** The element a point of the shot falls on, as the snapshot saw it: the deepest element whose box holds the point,
    with its ancestors; how a claim is checked when the page itself can no longer be loaded. *)
val at : t -> x:float -> y:float -> Critic.probed option

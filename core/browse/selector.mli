(** A CSS selector for one element of a page, made from the page's element tree so that it names that element and no
    other. It prefers the element's id ([button#publish]), then its tag and classes ([button.primary]), then a chain of
    child steps from the nearest ancestor with a unique id, or from [:root], each step numbered ([:nth-of-type(2)]) only
    where its tag alone is not unique among its siblings. A tag CSS cannot spell, such as [o:p], is left out and its step numbered among all. Ids and classes that are not plain CSS identifiers are left
    out, and so are classes that look generated, so the selector stays the same when the page is built again. *)

(** An element of a page: its tag, its id, its classes and its element children, in order. *)
type node = { tag : string; id : string option; classes : string list; children : node list }

(** Where an element is: the index of each element child from the root down; the root itself is the empty path. *)
type path = int list

val find : node -> path -> node option

(** The selector for the element at [path], or [None] when the path names no element. *)
val make : node -> path -> string option

(** The elements a selector of the shape [make] writes names, in document order, as [querySelectorAll] would. *)
val matches : node -> string -> path list

(** The tree as the page's probe sends it: [{"t": tag, "i": id, "c": [classes], "k": [children]}]. *)
val of_json : Yojson.Safe.t -> node option

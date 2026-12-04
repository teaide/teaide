(** What a program's view tree says of it, read from the JSON the tree becomes on the wire ([["Heading", "…"]],
    [["Stat", {label, value}]]): its title (a screen's, a page header's, a card's or the first heading), its labels,
    and its first figures (a stat, a big number, a status, a chart's title), which make the one line of what it shows
    now. *)

type t = { title : string option; labels : string list; figures : string list }

val read : Yojson.Safe.t -> t

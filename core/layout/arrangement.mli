(** A person's arrangement of a workspace pack: the data the shell keeps over the program's defaults. The sheets follow
    the person on every device of one form (desktop, tablet, phone): per named layout, each split's pane sizes, which
    panes and docks show, which item each stack or rail shows, the files marked as viewed in each review, where views
    were placed (another stack, or floating), the maximized pane, and a tiled centre's workspaces (each one's layout, its
    tiles in order and the focused one, every tile on one workspace once), and a start screen's groups of tiles (each
    named, none empty, every tile's key once across them, the first kept). The documents open in the centre and their groups
    belong to one device. A key the program no longer has stays, dormant, and applies again if it comes back. *)

(** Every named layout's sheet of one person on one form of device. *)
type sheets

(** The documents open in the centre of one device and their groups, the same in every layout. *)
type documents

(** Where a committed change lands. *)
type routed =
  | Sheets of (sheets -> sheets)  (** On the person's sheets for the form of device that committed it. *)
  | Documents of documents  (** As the documents of the device that committed it. *)

val no_sheets : sheets
val route : layout:string -> Protocol.layout_change -> routed
val loaded : sheets -> documents option -> Protocol.reply
val sheets_json : sheets -> Yojson.Safe.t
val sheets_of_json : Yojson.Safe.t -> (sheets, [> `Protocol of Protocol.fault ]) result
val documents_json : documents -> Yojson.Safe.t
val documents_of_json : Yojson.Safe.t -> (documents, [> `Protocol of Protocol.fault ]) result
val equal_sheets : sheets -> sheets -> bool
val picks : sheets -> layout:string -> (string * string) list
val rebuilt : sheets -> layout:string -> Protocol.layout_change list
val restoring : before:sheets -> after:sheets -> (string * Protocol.layout_change list) list

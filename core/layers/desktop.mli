(** A desktop as the workspace program draws it ([Desktop.Desktop] of core/widgets/lib/Desktop.elm), read from the
    JSON its view becomes on the wire: what the core checks (system keys), compares for a proposal's preview, and
    what the coverage check walks. Widget trees and messages stay unread. [system_binding] is a binding of a key that
    stays the system's: the palette (⌘P, ⌘⇧P), Escape and Space (docs/os.md §6.3). [facts] are the status items
    that say a fact. [actions] is every action the desktop runs (commands, bindings, rules, status items, header
    menus); [dangling] those that name a view or a layout the desktop does not declare. *)

type modifier = Mod | Shift | Alt | Leader
type chord = { key : string; modifiers : modifier list }

type toward = Leftward | Rightward | Upward | Downward

(** What the person does to the tiles of a tiled centre or a start screen ([Action.Arrangement]). *)
type arrangement =
  | Focus_tile of toward
  | Swap_tile of toward
  | Resize_tile of toward
  | Show_space of int
  | Send_to_space of int
  | Promote_tile
  | Step_tile of int
  | Lay of Layout.Frame.tiler
  | Next_layout
  | Toggle_monocle
  | Turn_tiles
  | Close_tile
  | Spawn of string  (** A view, in a new tile. *)
  | New_tile of string
  | Show_start  (** Back to the start screen of a start centre. *)
  | Switch_app of int  (** Step through the recent apps by this many. *)
  | Pin_app  (** Pin the app on screen to the start screen, or unpin it. *)
  | All_apps  (** Everything that can be pinned. *)

(** What a command, a binding, a rule, a status item or a header menu runs ([Action.Action]). *)
type action =
  | Show of string
  | Hide of string
  | Toggle of string  (** A view, or a dock: [left], [right], [bottom]. *)
  | Open of Layout.Frame.ref_
  | Palette of string
  | Switch of string
  | Choose of { host : string; item : string }
  | Lead  (** Wait for the next key: the bindings with [Leader]. *)
  | Arrange of arrangement
  | Tell  (** A message to the program. *)

type shows = Drawn | Widget_named of string | System of string | Opens of Layout.Frame.ref_
type view = { id : string; title : string; shows : shows }

(** What a status item shows: a fact's text, or what only the shell knows, by name. *)
type says = Fact of string | Indicator of string

type status = { id : string; says : says; run : action option }

type header = { item : string; actions : action list }
type command = { id : string; title : string; run : action }
type binding = { chord : chord; run : action }
type trigger = Started | Entered of string | Change_staged
type rule = { on : trigger; run : action }

type t = {
  views : view list;
  layouts : (string * Layout.Frame.t) list;
  status : status list;
  header : header list;
  commands : command list;
  keys : binding list;
  rules : rule list;
}

type error = Misshaped of { part : string; found : string }

val of_wire : Yojson.Safe.t -> (t, [> `Desktop of error ]) result
val chord_text : chord -> string

val system_binding : t -> chord option

val changes : before:t -> after:t -> Protocol.layer_change list
val facts : t -> Protocol.status_fact list
val capabilities : t -> Protocol.capability list

val actions : t -> action list

val dangling : t -> action list

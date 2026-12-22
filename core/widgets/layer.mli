(** The one folder new widgets are written into, granted as a teagent OS: the person's own widgets in their TeaIDE
    folder, or the project's shared workspace when the person asked for that. The widget maker and the blueprints
    write through it only, so a project's own [widgets/] is never written. *)
type t

(** A widget's name as its module and its file carry it: a capital Latin letter, then letters, digits or [_]. *)
module Name : sig
  type t

  val parsed : string -> t option
  val widget : t -> Protocol.widget_id
  val to_string : t -> string

  (** A name made of the first words of an ask that say what it shows (Russian spelt in Latin letters), none of [taken]:
      "сделай виджет который рисует треугольник" is [RisuetTreugolnik]. *)
  val derived : string -> taken:t list -> t
end

val display_title : string -> string option
val worded : string -> string
val title : name:string -> string -> string

val personal : config:string -> project:string -> t
val shared : project:string -> t
val granted : t -> (Os.t * Tools.Path.t, [> `Layer of string ]) result
val file : t -> Name.t -> string

(** The widgets the layer holds, with their sources. *)
val held : t -> (Name.t * string) list

val written : t -> Name.t -> string -> (unit, [> `Layer of string ]) result Lwt.t

(** Puts a widget back as it was: its earlier source, or no file. *)
val restored : t -> Name.t -> string option -> (unit, [> `Layer of string ]) result Lwt.t

val changed : t -> Name.t -> before:string option -> after:string option -> (unit, [> `Layer of string ]) result Lwt.t

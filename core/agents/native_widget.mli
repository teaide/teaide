type t

type kept = private {
  widget : Protocol.widget_id;
  source : string;
  previous : string option;
}

type ending = Keep | Roll_back
type outcome = Kept of kept | Not_kept of Protocol.widget_id

val started : Widgets.Host.t -> Widgets.Layer.t -> Studio.t -> Tuning.Effort.t -> question:Protocol.question_id -> t
val called : t -> name:string -> Session_tools.Widget.request -> (Value.t, Value.t) result Lwt.t
val finished : t -> ending -> outcome list Lwt.t
val image : Studio.t -> Integration.Surface.entry -> Value.t -> (string * string) option

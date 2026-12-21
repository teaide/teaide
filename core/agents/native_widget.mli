type t

type kept = private {
  widget : Protocol.widget_id;
  source : string;
  previous : string option;
}

type ending = Keep | Roll_back

val started : Widgets.Host.t -> Widgets.Layer.t -> Studio.t -> t
val called : t -> name:string -> Session_tools.Widget.request -> (Value.t, Value.t) result Lwt.t
val finished : t -> ending -> kept list Lwt.t
val image : Studio.t -> Integration.Surface.entry -> Value.t -> (string * string) option

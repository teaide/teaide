type t

type kept = private {
  widget : Protocol.widget_id;
  source : string;
  previous : string option;
}

type preview = No_preview | Running_preview

type ending = Keep | Roll_back
type outcome = Kept of kept | Not_kept of Protocol.widget_id

val started : Widgets.Host.t -> Widgets.Layer.t -> Studio.t -> Tuning.Effort.t -> question:Protocol.question_id -> shown:(Protocol.chat_widget_preview -> unit) -> t
val keep : t -> Protocol.widget_revision -> (unit, Protocol.problem) result Lwt.t
val accepted : t -> Protocol.widget_revision Lwt.t
val called : t -> name:string -> Session_tools.Widget.request -> (preview * (Value.t, Value.t) result * string option) Lwt.t
val finished : t -> ending -> outcome list Lwt.t
val image : Studio.t -> Integration.Surface.entry -> Value.t -> (string * string) option

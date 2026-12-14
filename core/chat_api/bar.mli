(** What a widget in the app bar may do (board K, level 3). *)

(** Whether it knows how long the person is in TeaIDE; never in which app. *)
type time = No_time | Active_time

(** Whether it may show above any app when it asks for the person. *)
type reach = In_bar_only | Above_apps

type t = No_bar | Bar of { time : time; reach : reach }

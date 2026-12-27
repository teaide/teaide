type host
type chart

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  plot : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> string -> string -> Js.Json.t array -> Js.Json.t array -> Js.Json.t -> chart = "create"
[@@mel.module "@teaide/facades/chart"]

external update : chart -> string -> Js.Json.t array -> Js.Json.t array -> Js.Json.t -> unit = "update"
[@@mel.module "@teaide/facades/chart"]

external destroy : chart -> unit = "destroy" [@@mel.module "@teaide/facades/chart"]

(** A chart of @carbon/charts as the widget's wire record: its kind, title, rows and marks, and how it looks beside what is Carbon's own; a new record means new data. *)
module Plot : sig
  type t

  val of_json : Js.Json.t -> t option
  val kind : t -> string
  val title : t -> string
  val rows : t -> Js.Json.t array
  val marks : t -> Js.Json.t array
  val look : t -> Js.Json.t
  val same_kind : t -> t -> t option
  val changed : t -> t -> t option
end = struct
  (** One chart class of @carbon/charts. *)
  module Kind = struct
    type t =
      | Bar
      | Grouped_bar
      | Stacked_bar
      | Line
      | Area
      | Stacked_area
      | Scatter
      | Lollipop
      | Donut
      | Pie
      | Gauge
      | Meter
      | Radar
      | Heatmap

    let all =
      [
        ("BarChart", Bar);
        ("GroupedBarChart", Grouped_bar);
        ("StackedBarChart", Stacked_bar);
        ("LineChart", Line);
        ("AreaChart", Area);
        ("StackedAreaChart", Stacked_area);
        ("ScatterChart", Scatter);
        ("LollipopChart", Lollipop);
        ("DonutChart", Donut);
        ("PieChart", Pie);
        ("GaugeChart", Gauge);
        ("MeterChart", Meter);
        ("RadarChart", Radar);
        ("HeatmapChart", Heatmap);
      ]

    let of_string name = List.assoc_opt name all
    let to_string kind = fst (List.find (fun (_, known) -> known = kind) all)
  end

  type t = { kind : Kind.t; title : string; rows : Js.Json.t array; marks : Js.Json.t array; look : Js.Json.t; json : Js.Json.t }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let field name decode = Option.bind (Js.Dict.get fields name) decode in
        Option.bind (Option.bind (field "chart" Js.Json.decodeString) Kind.of_string) (fun kind ->
            Option.bind (field "title" Js.Json.decodeString) (fun title ->
                Option.map
                  (fun rows ->
                    {
                      kind;
                      title;
                      rows;
                      marks = Option.value ~default:[||] (field "marks" Js.Json.decodeArray);
                      look = Option.value ~default:(Js.Json.object_ (Js.Dict.empty ())) (Js.Dict.get fields "look");
                      json;
                    })
                  (field "rows" Js.Json.decodeArray))))

  let kind t = Kind.to_string t.kind
  let title t = t.title
  let rows t = t.rows
  let marks t = t.marks
  let look t = t.look
  let same_kind before after = if before.kind = after.kind then Some after else None
  let changed before after = if before.json == after.json then None else Some after
end

(** The chart exists while the element is attached; the last plot survives detaching. *)
type state = Detached of Plot.t option | Attached of { chart : chart; shown : Plot.t; following : Theme.following }

let () =
  define "x-chart" [| "plot" |] (fun host ->
      let state = ref (Detached None) in
      let dressed plot =
        Js.Json.object_
          (Js.Dict.fromList
             (("theme", Js.Json.string (Theme.carbon (Theme.shown ()))) :: Option.fold ~none:[] ~some:(fun look -> Array.to_list (Js.Dict.entries look)) (Js.Json.decodeObject (Plot.look plot))))
      in
      let made plot = create host (Plot.kind plot) (Plot.title plot) (Plot.rows plot) (Plot.marks plot) (dressed plot) in
      let redrawn chart plot = update chart (Plot.title plot) (Plot.rows plot) (Plot.marks plot) (dressed plot) in
      let repainted () = match !state with Detached _ -> () | Attached { chart; shown; _ } -> redrawn chart shown in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Attached _ -> ()
            | Detached plot -> Option.iter (fun plot -> state := Attached { chart = made plot; shown = plot; following = Theme.follow repainted }) plot);
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Attached { chart; shown; following } ->
                destroy chart;
                Theme.leave following;
                state := Detached (Some shown));
        plot =
          (fun [@u] json ->
            Option.iter
              (fun plot ->
                match !state with
                | Detached _ -> state := Detached (Some plot)
                | Attached { chart; shown; following } ->
                    Option.iter
                      (fun fresh ->
                        match Plot.same_kind shown fresh with
                        | Some fresh ->
                            redrawn chart fresh;
                            state := Attached { chart; shown = fresh; following }
                        | None ->
                            destroy chart;
                            state := Attached { chart = made fresh; shown = fresh; following })
                      (Plot.changed shown plot))
              (Plot.of_json json));
      })

open Jsonkit.Primitives

(** How a span ended, from its OTLP status. *)
type status = Clean | Failed of string

(** Whether a cumulative series restarts its sums at every point. *)
type running = Cumulative | Delta

(** One data point's value: a level, a running count, or a spread of durations. *)
type measure = Level of float | Count of { running : running; total : float } | Spread of { running : running; count : float; sum : float }

(** One data point of one series of a metric. *)
type reading = { metric : string; unit_ : string; series : string; attributes : (string * Yojson.Basic.t) list; time : float; measure : measure }

(** How much a log line matters, from its OTLP severity. *)
type level = Debug | Info | Warning | Severe

(** A log line as the files hold it. *)
type log = { time : float; level : level; text : string; service : string; trace : string option; attributes : (string * Yojson.Basic.t) list }

(** A span as the project's telemetry files hold it; times are milliseconds since the epoch. *)
type span = {
  trace : string;
  id : string;
  parent : string option;
  name : string;
  service : string;
  start : float;
  stop : float;
  status : status;
  attributes : (string * Yojson.Basic.t) list;
}

(** One trace, summarised by its root span. *)
type summary = { trace_id : string; root : span; began : float; duration : float; members : span list; outcome : status }

(** What a data point adds over the one before it in its series. *)
type increment = Amount of float | Weighted of { count : float; sum : float }

(** What was read from one file so far; files are keyed by inode, so a rotation keeps what was read. *)
type 'a file = { offset : int; records : 'a list }

(** A number OTLP writes as a JSON number or, for 64-bit ones, as text. *)
module Numeric = struct
  type t = Numeric of float

  let of_json json =
    match json with
    | `Int n -> Numeric (float n)
    | `Float f -> Numeric f
    | `String digits -> ( match float_of_string_opt digits with Some n -> Numeric n | None -> Jsonkit.of_json_error ~json "expected a number")
    | _ -> Jsonkit.of_json_error ~json "expected a number"
end

(** A status code, a severity or a temporality: OTLP writes an enum as its name or as its number. *)
module Enum = struct
  type t = Named of string | Numbered of int

  let of_json json =
    match json with
    | `String name -> Named name
    | `Int number -> Numbered number
    | _ -> Jsonkit.of_json_error ~json "expected an enum"
end

(** An attribute's or a body's value: one of its typed keys. *)
type any_value = {
  string_value : Derived.Foreign.t option; [@key "stringValue"] [@option]
  bool_value : Derived.Foreign.t option; [@key "boolValue"] [@option]
  int_value : Derived.Foreign.t option; [@key "intValue"] [@option]
  double_value : Derived.Foreign.t option; [@key "doubleValue"] [@option]
  array_value : Derived.Foreign.t option; [@key "arrayValue"] [@option]
  kvlist_value : Derived.Foreign.t option; [@key "kvlistValue"] [@option]
  bytes_value : Derived.Foreign.t option; [@key "bytesValue"] [@option]
}
[@@deriving of_json]

type key_value = { key : string; value : Derived.Foreign.t [@default Derived.Foreign.Foreign `Null] } [@@deriving of_json]
type described = { attributes : key_value Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

(** A span's status. *)
type span_status = { code : Enum.t option; [@option] message : string option [@option] } [@@deriving of_json]

type otlp_span = {
  trace_id : string; [@key "traceId"]
  span_id : string; [@key "spanId"]
  parent_span_id : string option; [@key "parentSpanId"] [@option]
  name : string option; [@option]
  start_time : Numeric.t; [@key "startTimeUnixNano"]
  end_time : Numeric.t; [@key "endTimeUnixNano"]
  status : span_status option; [@option]
  attributes : key_value Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type scope_spans = { spans : otlp_span Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

type resource_spans = {
  resource : described option; [@option]
  scope_spans : scope_spans Derived.Sifted.t; [@key "scopeSpans"] [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type spans_line = { resource_spans : resource_spans Derived.Sifted.t [@key "resourceSpans"] [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

type log_record = {
  time : Numeric.t option; [@key "timeUnixNano"] [@option]
  observed : Numeric.t option; [@key "observedTimeUnixNano"] [@option]
  severity : Enum.t option; [@key "severityNumber"] [@option]
  body : any_value option; [@option]
  trace_id : string option; [@key "traceId"] [@option]
  attributes : key_value Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type scope_logs = { log_records : log_record Derived.Sifted.t [@key "logRecords"] [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

type resource_logs = {
  resource : described option; [@option]
  scope_logs : scope_logs Derived.Sifted.t; [@key "scopeLogs"] [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type logs_line = { resource_logs : resource_logs Derived.Sifted.t [@key "resourceLogs"] [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

type point = {
  time : Numeric.t; [@key "timeUnixNano"]
  started : Derived.Foreign.t option; [@key "startTimeUnixNano"] [@option]
  as_int : Numeric.t option; [@key "asInt"] [@option]
  as_double : Numeric.t option; [@key "asDouble"] [@option]
  count : Numeric.t option; [@option]
  sum : Numeric.t option; [@option]
  attributes : key_value Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type data = {
  data_points : point Derived.Sifted.t; [@key "dataPoints"] [@default Derived.Sifted.Sifted []]
  temporality : Enum.t option; [@key "aggregationTemporality"] [@option]
}
[@@deriving of_json]

type metric = {
  name : string option; [@option]
  unit_ : string option; [@key "unit"] [@option]
  gauge : data option; [@option]
  sum : data option; [@option]
  histogram : data option; [@option]
}
[@@deriving of_json]

type scope_metrics = { metrics : metric Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

type resource_metrics = {
  resource : described option; [@option]
  scope_metrics : scope_metrics Derived.Sifted.t; [@key "scopeMetrics"] [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

type metrics_line = { resource_metrics : resource_metrics Derived.Sifted.t [@key "resourceMetrics"] [@default Derived.Sifted.Sifted []] }
[@@deriving of_json]

(** Whether a trace or a span failed, as a client reads it. *)
type state = Ok_state [@name "ok"] | Error_state [@name "error"] [@@deriving to_json, jsonschema] [@@compact_variants]

type trace_row = {
  trace_id : string; [@key "traceId"]
  root : string;
  service : string;
  start : string;
  duration_ms : float; [@key "durationMs"]
  spans : int;
  status : state;
}
[@@deriving to_json, jsonschema]

type traces = { traces : trace_row list } [@@deriving to_json, jsonschema]

type span_row = {
  trace_id : string; [@key "traceId"]
  span_id : string; [@key "spanId"]
  name : string;
  service : string;
  start : string;
  duration_ms : float; [@key "durationMs"]
  status : state;
}
[@@deriving to_json, jsonschema]

type spans = { spans : span_row list } [@@deriving to_json, jsonschema]

type span_detail = {
  trace_id : string; [@key "traceId"]
  span_id : string; [@key "spanId"]
  name : string;
  service : string;
  start : string;
  duration_ms : float; [@key "durationMs"]
  status : state;
  parent : string option;
  offset_ms : float; [@key "offsetMs"]
  message : string;
  attributes : Derived.Foreign.t Derived.Keyed.t;
}
[@@deriving to_json]

type trace = { spans : span_detail list } [@@deriving to_json]
type plotted = { time : string; value : float; group : string } [@@deriving to_json]
type metric_points = { name : string; unit_ : string; [@key "unit"] points : plotted list } [@@deriving to_json]

type log_row = {
  time : string;
  level : string;
  text : string;
  service : string;
  trace_id : string option; [@key "traceId"]
  attributes : Derived.Foreign.t Derived.Keyed.t;
}
[@@deriving to_json, jsonschema]

type logs = { logs : log_row list } [@@deriving to_json, jsonschema]

(** Where an error was seen: a failed span or an error log line. *)
type seen = Span_seen [@name "span"] | Log_seen [@name "log"] [@@deriving to_json, jsonschema] [@@compact_variants]

type error_row = { time : string; source : seen; name : string; message : string; service : string; trace_id : string option [@key "traceId"] }
[@@deriving to_json, jsonschema]

type errors = { errors : error_row list } [@@deriving to_json, jsonschema]

(** What a tool takes. *)
type searched = {
  name : string option; [@option] [@description "Part of a span name the trace must contain, e.g. \"integration.call jira\""]
  min_ms : Derived.Number.t option; [@key "minMs"] [@option] [@description "Shortest trace duration to keep, in milliseconds"]
  status : string option; [@option] [@description "\"ok\" or \"error\""]
  limit : Derived.Number.t option; [@option] [@description "How many traces, default 20"]
}
[@@deriving of_json, jsonschema]

type traced = { trace_id : string [@key "traceId"] [@description "The trace, as traces_search gives it"] } [@@deriving of_json, jsonschema]

type queried = {
  name : string; [@description "Metric name, e.g. \"teaide.integration.call.duration\""]
  window : Derived.Number.t option; [@option] [@description "How far back, in seconds, default 3600"]
  by : string option; [@option] [@description "Attribute that splits the points into groups, e.g. \"teaide.integration\""]
  where : string option; [@option] [@description "Only series with this attribute value, as key=value"]
}
[@@deriving of_json, jsonschema]

type looked = {
  level : string option; [@option] [@description "Lowest level to keep: debug, info, warning or error"]
  text : string option; [@option] [@description "Part of the line to look for"]
  limit : Derived.Number.t option; [@option] [@description "How many lines, default 50"]
}
[@@deriving of_json, jsonschema]

type slowest = { limit : Derived.Number.t option [@option] [@description "How many spans, default 10"] } [@@deriving of_json, jsonschema]
type latest = { limit : Derived.Number.t option [@option] [@description "How many, default 20"] } [@@deriving of_json, jsonschema]

let shown json = match json with `String text -> text | other -> Yojson.Basic.to_string other

let flattened (Derived.Sifted.Sifted pairs) =
  List.map
    (fun { key; value = Foreign raw as value } ->
      ( key,
        Result.fold ~error:(fun (`Derived _) -> raw)
          ~ok:(fun given ->
            let numeric made (Derived.Foreign.Foreign number) =
              Result.fold ~ok:(fun (Numeric.Numeric n) -> made n) ~error:(fun (`Derived _) -> number) (Derived.Foreign.read Numeric.of_json (Foreign number))
            in
            match given with
            | { string_value = Some (Foreign plain); _ } | { bool_value = Some (Foreign plain); _ } -> plain
            | { int_value = Some number; _ } -> numeric (fun n -> `Int (int_of_float n)) number
            | { double_value = Some number; _ } -> numeric (fun f -> `Float f) number
            | _ -> raw)
          (Derived.Foreign.read any_value_of_json value) ))
    pairs

let walked line resources scopes records read =
  let (Derived.Sifted.Sifted resources) = resources line in
  List.concat_map
    (fun resource ->
      let described, Derived.Sifted.Sifted scopes = scopes resource in
      let described = Option.fold ~none:[] ~some:(fun ({ attributes } : described) -> flattened attributes) described in
      List.concat_map (fun scope -> let (Derived.Sifted.Sifted found) = records scope in List.concat_map (read described) found) scopes)
    resources

let named described = Option.value ~default:"" (Option.bind (List.find_map (function "service.name", value -> Some value | _ -> None) described) (function `String text -> Some text | _ -> None))
let nanos (Numeric.Numeric ns) = ns /. 1e6
let rounded ms = Float.round (ms *. 10.) /. 10.

let iso ms =
  let since = Duration.of_ms (Float.to_int ms) in
  let at = Unix.gmtime (Duration.to_seconds since) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
    (Duration.to_ms since mod 1000)

let contains ~part whole =
  let part = String.lowercase_ascii part and whole = String.lowercase_ascii whole in
  let rec from at = at + String.length part <= String.length whole && (String.sub whole at (String.length part) = part || from (at + 1)) in
  from 0

let logs_of line =
  walked line
    (fun { resource_logs } -> resource_logs)
    (fun ({ resource; scope_logs } : resource_logs) -> (resource, scope_logs))
    (fun { log_records } -> log_records)
    (fun described (record : log_record) ->
      Option.to_list
        (Option.map
           (fun time ->
             {
               time;
               level =
                 (match record.severity with
                 | Some (Named severity) when String.starts_with ~prefix:"SEVERITY_NUMBER_INFO" severity -> Info
                 | Some (Named severity) when String.starts_with ~prefix:"SEVERITY_NUMBER_WARN" severity -> Warning
                 | Some (Named severity)
                   when String.starts_with ~prefix:"SEVERITY_NUMBER_ERROR" severity || String.starts_with ~prefix:"SEVERITY_NUMBER_FATAL" severity ->
                     Severe
                 | Some (Numbered n) when n >= 17 -> Severe
                 | Some (Numbered n) when n >= 13 -> Warning
                 | Some (Numbered n) when n >= 9 -> Info
                 | Some (Named _ | Numbered _) | None -> Debug);
               text =
                 Option.fold ~none:""
                   ~some:(fun body ->
                     Option.fold ~none:""
                       ~some:(fun (Derived.Foreign.Foreign value) -> shown value)
                       (List.find_map Fun.id
                          [ body.string_value; body.bool_value; body.int_value; body.double_value; body.array_value; body.kvlist_value; body.bytes_value ]))
                   record.body;
               service = named described;
               trace = Option.bind record.trace_id (fun trace -> if trace = "" then None else Some trace);
               attributes = flattened record.attributes;
             })
           (Option.map nanos (match record.time with Some _ -> record.time | None -> record.observed))))

let read cache paths reader parse =
  let present =
    List.filter_map (fun path -> match Unix.stat path with stats -> Some (path, stats) | exception Unix.Unix_error _ -> None) paths
  in
  Hashtbl.filter_map_inplace
    (fun inode file -> if List.exists (fun (_, (stats : Unix.stats)) -> stats.st_ino = inode) present then Some file else None)
    cache;
  List.concat_map
    (fun (path, (stats : Unix.stats)) ->
      let known =
        Option.fold ~none:{ offset = 0; records = [] }
          ~some:(fun file -> if stats.st_size < file.offset then { offset = 0; records = [] } else file)
          (Hashtbl.find_opt cache stats.st_ino)
      in
      let chunk =
        if stats.st_size <= known.offset then None
        else
          match
            In_channel.with_open_bin path (fun channel ->
                In_channel.seek channel (Int64.of_int known.offset);
                In_channel.really_input_string channel (stats.st_size - known.offset))
          with
          | chunk -> chunk
          | exception Sys_error _ -> None
      in
      let file =
        Option.fold ~none:known
          ~some:(fun chunk ->
            Option.fold ~none:known
              ~some:(fun last ->
                {
                  offset = known.offset + last + 1;
                  records =
                    List.fold_left
                      (fun records line -> Result.fold ~ok:(fun json -> List.rev_append (parse json) records) ~error:(fun (`Derived _) -> records) (Derived.parsed reader line))
                      known.records
                      (String.split_on_char '\n' (String.sub chunk 0 last));
                })
              (String.rindex_opt chunk '\n'))
          chunk
      in
      Hashtbl.replace cache stats.st_ino file;
      file.records)
    present

let tools root =
  let spans_of line =
    walked line
      (fun { resource_spans } -> resource_spans)
      (fun ({ resource; scope_spans } : resource_spans) -> (resource, scope_spans))
      (fun { spans } -> spans)
      (fun described (given : otlp_span) ->
        [
          {
            trace = given.trace_id;
            id = given.span_id;
            parent = Option.bind given.parent_span_id (fun parent -> if parent = "" then None else Some parent);
            name = Option.value ~default:"" given.name;
            service = named described;
            start = nanos given.start_time;
            stop = nanos given.end_time;
            status =
              (match given.status with
              | Some { code = Some (Named "STATUS_CODE_ERROR" | Numbered 2); message } -> Failed (Option.value ~default:"" message)
              | Some { code = Some (Named _ | Numbered _) | None; _ } | None -> Clean);
            attributes = flattened given.attributes;
          };
        ])
  in
  let readings_of line =
    walked line
      (fun { resource_metrics } -> resource_metrics)
      (fun ({ resource; scope_metrics } : resource_metrics) -> (resource, scope_metrics))
      (fun { metrics } -> metrics)
      (fun described (metric : metric) ->
        let points kind = Option.fold ~none:[] ~some:(fun { data_points = Sifted points; _ } -> points) kind in
        let running kind =
          match Option.bind kind (fun data -> data.temporality) with
          | Some (Enum.Named "AGGREGATION_TEMPORALITY_DELTA" | Numbered 1) -> Delta
          | Some (Named _ | Numbered _) | None -> Cumulative
        in
        let read (point : point) measure =
          let attributes = flattened point.attributes @ described in
          {
            metric = Option.value ~default:"" metric.name;
            unit_ = Option.value ~default:"" metric.unit_;
            series =
              String.concat "|"
                [
                  Option.value ~default:"" (Option.bind (List.find_map (function "service.instance.id", value -> Some value | _ -> None) described) (function `String text -> Some text | _ -> None));
                  Option.fold ~none:"null" ~some:(fun (Derived.Foreign.Foreign started) -> shown started) point.started;
                  Yojson.Basic.to_string (Derived.Keyed.to_json Fun.id (Keyed attributes));
                ];
            attributes;
            time = nanos point.time;
            measure;
          }
        in
        let value (point : point) = Option.map (fun (Numeric.Numeric n) -> n) (match point.as_double with Some _ -> point.as_double | None -> point.as_int) in
        List.filter_map (fun point -> Option.map (fun level -> read point (Level level)) (value point)) (points metric.gauge)
        @ List.filter_map (fun point -> Option.map (fun total -> read point (Count { running = running metric.sum; total })) (value point)) (points metric.sum)
        @ List.filter_map
            (fun (point : point) ->
              Option.map
                (fun (Numeric.Numeric count) ->
                  read point
                    (Spread { running = running metric.histogram; count; sum = Option.fold ~none:0. ~some:(fun (Numeric.Numeric sum) -> sum) point.sum }))
                point.count)
            (points metric.histogram))
  in
  let spans_read = Hashtbl.create 4 and logs_read = Hashtbl.create 4 and metrics_read = Hashtbl.create 4 in
  let spans () = read spans_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Spans) spans_line_of_json spans_of in
  let logs () = read logs_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Logs) logs_line_of_json logs_of in
  let state_of = function Clean -> Ok_state | Failed _ -> Error_state in
  let limit given default = max 1 (Derived.Number.value ~default given) in
  let first count list = List.filteri (fun at _ -> at < count) list in
  let level_name = function Debug -> "debug" | Info -> "info" | Warning -> "warning" | Severe -> "error" in
  let span_row (span : span) =
    {
      trace_id = span.trace;
      span_id = span.id;
      name = span.name;
      service = span.service;
      start = iso span.start;
      duration_ms = rounded (span.stop -. span.start);
      status = state_of span.status;
    }
  in
  let attributed attributes = Derived.Keyed.Keyed (List.map (fun (key, value) -> (key, Derived.Foreign.Foreign value)) attributes) in
  [
    Tool.typed ~name:"traces_search" ~answer:traces_jsonschema ~about:"Recent traces of this project's TeaIDE processes, newest first, each summarised by its root span." Reads
      { schema = searched_jsonschema; of_json = searched_of_json } traces_to_json (fun { name; min_ms; status; limit = count } ->
        let grouped = Hashtbl.create 256 in
        List.iter
          (fun (span : span) ->
            Hashtbl.replace grouped span.trace
              (Option.fold ~none:(span, []) ~some:(fun (first, rest) -> (first, span :: rest)) (Hashtbl.find_opt grouped span.trace)))
          (spans ());
        let summaries =
          Hashtbl.fold
            (fun trace ((first : span), rest) summaries ->
              let members = first :: rest in
              let ids = List.map (fun (span : span) -> span.id) members in
              let rank (span : span) = ((match span.parent with Some parent when List.mem parent ids -> 1 | Some _ | None -> 0), span.start) in
              let root = List.fold_left (fun best (span : span) -> if rank span < rank best then span else best) first rest in
              let start = List.fold_left (fun least (span : span) -> Float.min least span.start) first.start rest in
              let stop = List.fold_left (fun most (span : span) -> Float.max most span.stop) first.stop rest in
              {
                trace_id = trace;
                root;
                began = start;
                duration = stop -. start;
                members;
                outcome =
                  Option.value ~default:Clean (List.find_map (fun (span : span) -> match span.status with Failed _ -> Some span.status | Clean -> None) members);
              }
              :: summaries)
            grouped []
        in
        let wanted (summary : summary) =
          Option.fold ~none:true ~some:(fun part -> List.exists (fun (span : span) -> contains ~part span.name) summary.members) name
          && summary.duration >= float (Derived.Number.value ~default:0 min_ms)
          && Option.fold ~none:true
               ~some:(fun wanted -> wanted = match summary.outcome with Clean -> "ok" | Failed _ -> "error")
               status
        in
        Ok
          {
            traces =
              List.map
                (fun (summary : summary) ->
                  {
                    trace_id = summary.trace_id;
                    root = summary.root.name;
                    service = summary.root.service;
                    start = iso summary.began;
                    duration_ms = rounded summary.duration;
                    spans = List.length summary.members;
                    status = state_of summary.outcome;
                  })
                (first (limit count 20) (List.sort (fun (a : summary) (b : summary) -> compare b.began a.began) (List.filter wanted summaries)));
          });
    Tool.typed ~name:"trace_get" ~about:"Every span of one trace, in start order, with offsets from the trace start for a waterfall." Reads
      { schema = traced_jsonschema; of_json = traced_of_json } trace_to_json (fun { trace_id = trace } ->
        match List.sort (fun (a : span) (b : span) -> compare a.start b.start) (List.filter (fun (span : span) -> span.trace = trace) (spans ())) with
        | [] -> Error (Tool.unknown "trace" (`Named trace))
        | first :: _ as members ->
            Ok
              {
                spans =
                  List.map
                    (fun (span : span) ->
                      let ({ trace_id; span_id; name; service; start; duration_ms; status } : span_row) = span_row span in
                      {
                        trace_id;
                        span_id;
                        name;
                        service;
                        start;
                        duration_ms;
                        status;
                        parent = span.parent;
                        offset_ms = rounded (span.start -. first.start);
                        message = (match span.status with Failed message -> message | Clean -> "");
                        attributes = attributed span.attributes;
                      })
                    members;
              });
    Tool.typed ~name:"metrics_query"
      ~about:"Points of one metric over a recent window: counters as the increase per export, histograms as the mean in milliseconds, gauges as the value."
      Reads { schema = queried_jsonschema; of_json = queried_of_json } metric_points_to_json (fun { name; window; by; where } ->
        let window = Duration.of_seconds (float (Derived.Number.value ~default:3600 window)) in
        let since = float_of_int (Instant.to_ms (Instant.before (Instant.now ()) window)) in
        let where =
          Option.bind where (fun pair ->
              Option.map (fun at -> (String.sub pair 0 at, String.sub pair (at + 1) (String.length pair - at - 1))) (String.index_opt pair '='))
        in
        let chosen =
          List.filter
            (fun reading ->
              reading.metric = name
              && Option.fold ~none:true ~some:(fun (key, value) -> Option.map shown (List.assoc_opt key reading.attributes) = Some value) where)
            (read metrics_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Metrics) metrics_line_of_json readings_of)
        in
        let series = Hashtbl.create 16 in
        List.iter
          (fun reading -> Hashtbl.replace series reading.series (reading :: Option.value ~default:[] (Hashtbl.find_opt series reading.series)))
          chosen;
        let increments =
          Hashtbl.fold
            (fun _ readings increments ->
              snd
                (List.fold_left
                   (fun (previous, increments) reading ->
                     let increment =
                       match (reading.measure, previous) with
                       | Level level, _ -> Amount level
                       | Count { running = Delta; total }, _ -> Amount total
                       | Count { running = Cumulative; total }, Some (Count { total = before; _ }) when total >= before -> Amount (total -. before)
                       | Count { running = Cumulative; total }, _ -> Amount total
                       | Spread { running = Delta; count; sum }, _ -> Weighted { count; sum }
                       | Spread { running = Cumulative; count; sum }, Some (Spread { count = before; sum = earlier; _ }) when count >= before ->
                           Weighted { count = count -. before; sum = sum -. earlier }
                       | Spread { running = Cumulative; count; sum }, _ -> Weighted { count; sum }
                     in
                     (Some reading.measure, if reading.time >= since then (reading, increment) :: increments else increments))
                   (None, increments)
                   (List.sort (fun (a : reading) (b : reading) -> compare a.time b.time) readings)))
            series []
        in
        let merged = Hashtbl.create 64 in
        List.iter
          (fun ((reading : reading), increment) ->
            let group = Option.fold ~none:"" ~some:(fun key -> Option.fold ~none:"" ~some:shown (List.assoc_opt key reading.attributes)) by in
            let key = (group, Float.round (Duration.to_seconds (Duration.of_ms (Float.to_int reading.time)))) in
            Hashtbl.replace merged key
              (match (Hashtbl.find_opt merged key, increment) with
              | Some (Amount before), Amount amount -> Amount (before +. amount)
              | Some (Weighted before), Weighted { count; sum } -> Weighted { count = before.count +. count; sum = before.sum +. sum }
              | Some _, _ | None, _ -> increment))
          increments;
        Ok
          {
            name;
            unit_ = Option.fold ~none:"" ~some:(fun (reading : reading) -> reading.unit_) (List.nth_opt chosen 0);
            points =
              List.map
                (fun ((group, second), value) -> { time = iso (float_of_int (Duration.to_ms (Duration.of_seconds second))); value = rounded value; group })
                (List.sort
                   (fun ((group, second), _) ((other, later), _) -> compare (second, group) (later, other))
                   (Hashtbl.fold
                      (fun key increment points ->
                        match increment with
                        | Amount amount -> (key, amount) :: points
                        | Weighted { count; sum } when count > 0. -> (key, sum /. count) :: points
                        | Weighted _ -> points)
                      merged []));
          });
    Tool.typed ~name:"logs_search" ~answer:logs_jsonschema ~about:"Recent log lines of this project's TeaIDE processes, newest first." Reads
      { schema = looked_jsonschema; of_json = looked_of_json } logs_to_json (fun { level; text; limit = count } ->
        let rank = function Debug -> 0 | Info -> 1 | Warning -> 2 | Severe -> 3 in
        let lowest = Option.fold ~none:Debug ~some:(function "info" -> Info | "warning" -> Warning | "error" -> Severe | _ -> Debug) level in
        Ok
          {
            logs =
              List.map
                (fun (log : log) ->
                  {
                    time = iso log.time;
                    level = level_name log.level;
                    text = log.text;
                    service = log.service;
                    trace_id = log.trace;
                    attributes = attributed log.attributes;
                  })
                (first (limit count 50)
                   (List.sort
                      (fun (a : log) (b : log) -> compare b.time a.time)
                      (List.filter
                         (fun (log : log) -> rank log.level >= rank lowest && Option.fold ~none:true ~some:(fun part -> contains ~part log.text) text)
                         (logs ()))));
          });
    Tool.typed ~name:"slowest" ~answer:spans_jsonschema ~about:"The longest spans on record, longest first." Reads { schema = slowest_jsonschema; of_json = slowest_of_json } spans_to_json
      (fun ({ limit = count } : slowest) ->
        Ok { spans = List.map span_row (first (limit count 10) (List.sort (fun (a : span) (b : span) -> compare (b.stop -. b.start) (a.stop -. a.start)) (spans ()))) });
    Tool.typed ~name:"errors" ~answer:errors_jsonschema ~about:"Failed spans and error log lines, newest first." Reads { schema = latest_jsonschema; of_json = latest_of_json } errors_to_json
      (fun ({ limit = count } : latest) ->
        let failed =
          List.filter_map
            (fun (span : span) ->
              match span.status with
              | Clean -> None
              | Failed message -> Some (span.start, (Span_seen, span.name, message, span.service, Some span.trace)))
            (spans ())
        and severe =
          List.filter_map
            (fun (log : log) -> match log.level with Severe -> Some (log.time, (Log_seen, "", log.text, log.service, log.trace)) | Debug | Info | Warning -> None)
            (logs ())
        in
        Ok
          {
            errors =
              List.map
                (fun (time, (source, name, message, service, trace_id)) -> { time = iso time; source; name; message; service; trace_id })
                (first (limit count 20) (List.sort (fun (a, _) (b, _) -> compare b a) (failed @ severe)));
          });
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("telemetry", fun () -> tools (Sys.getcwd ())) ]

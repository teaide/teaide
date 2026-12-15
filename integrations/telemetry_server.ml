(** How a span ended, from its OTLP status. *)
type status = Clean | Failed of string

(** Whether a cumulative series restarts its sums at every point. *)
type running = Cumulative | Delta

(** One data point's value: a level, a running count, or a spread of durations. *)
type measure = Level of float | Count of { running : running; total : float } | Spread of { running : running; count : float; sum : float }

(** One data point of one series of a metric. *)
type reading = { metric : string; unit_ : string; series : string; attributes : (string * Yojson.Safe.t) list; time : float; measure : measure }

(** How much a log line matters, from its OTLP severity. *)
type level = Debug | Info | Warning | Severe

(** A log line as the files hold it. *)
type log = { time : float; level : level; text : string; service : string; trace : string option; attributes : (string * Yojson.Safe.t) list }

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
  attributes : (string * Yojson.Safe.t) list;
}

(** One trace, summarised by its root span. *)
type summary = { trace_id : string; root : span; began : float; duration : float; members : span list; outcome : status }

(** What a data point adds over the one before it in its series. *)
type increment = Amount of float | Weighted of { count : float; sum : float }

(** What was read from one file so far; files are keyed by inode, so a rotation keeps what was read. *)
type 'a file = { offset : int; records : 'a list }

let field key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let items json = match json with `List items -> items | _ -> []
let text json = match json with `String text -> Some text | _ -> None

let number json =
  match json with
  | `Int n -> Some (float n)
  | `Float f -> Some f
  | `String digits | `Intlit digits -> float_of_string_opt digits
  | _ -> None

let shown json = match json with `String text -> text | other -> Yojson.Safe.to_string other

let flattened json =
  List.filter_map
    (fun pair ->
      Option.map
        (fun key ->
          ( key,
            match field "value" pair with
            | `Assoc [ (("stringValue" | "boolValue"), value) ] -> value
            | `Assoc [ ("intValue", value) ] -> Option.fold ~none:value ~some:(fun n -> `Int (int_of_float n)) (number value)
            | `Assoc [ ("doubleValue", value) ] -> Option.fold ~none:value ~some:(fun f -> `Float f) (number value)
            | other -> other ))
        (text (field "key" pair)))
    (items (field "attributes" json))

let walked ~resources ~scopes ~records line read =
  List.concat_map
    (fun resource ->
      let described = flattened (field "resource" resource) in
      List.concat_map
        (fun scope -> List.concat_map (read described) (items (field records scope)))
        (items (field scopes resource)))
    (items (field resources line))

let named described = Option.value ~default:"" (Option.bind (List.assoc_opt "service.name" described) text)
let nanos key json = Option.map (fun ns -> ns /. 1e6) (number (field key json))
let rounded ms = Float.round (ms *. 10.) /. 10.

let iso ms =
  let at = Unix.gmtime (ms /. 1000.) in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec
    (int_of_float (Float.rem ms 1000.))

let contains ~part whole =
  let part = String.lowercase_ascii part and whole = String.lowercase_ascii whole in
  let rec from at = at + String.length part <= String.length whole && (String.sub whole at (String.length part) = part || from (at + 1)) in
  from 0

let logs_of line =
  walked ~resources:"resourceLogs" ~scopes:"scopeLogs" ~records:"logRecords" line (fun described json ->
      Option.to_list
        (Option.map
           (fun time ->
             {
               time;
               level =
                 (match field "severityNumber" json with
                 | `String severity when String.starts_with ~prefix:"SEVERITY_NUMBER_INFO" severity -> Info
                 | `String severity when String.starts_with ~prefix:"SEVERITY_NUMBER_WARN" severity -> Warning
                 | `String severity
                   when String.starts_with ~prefix:"SEVERITY_NUMBER_ERROR" severity || String.starts_with ~prefix:"SEVERITY_NUMBER_FATAL" severity ->
                     Severe
                 | `Int n when n >= 17 -> Severe
                 | `Int n when n >= 13 -> Warning
                 | `Int n when n >= 9 -> Info
                 | _ -> Debug);
               text = (match field "body" json with `Assoc [ (_, value) ] -> shown value | _ -> "");
               service = named described;
               trace = Option.bind (text (field "traceId" json)) (fun trace -> if trace = "" then None else Some trace);
               attributes = flattened json;
             })
           (Option.fold ~none:(nanos "observedTimeUnixNano" json) ~some:Option.some (nanos "timeUnixNano" json))))

let read cache paths parse =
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
                      (fun records line ->
                        match Yojson.Safe.from_string line with
                        | json -> List.rev_append (parse json) records
                        | exception Yojson.Json_error _ -> records)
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
    walked ~resources:"resourceSpans" ~scopes:"scopeSpans" ~records:"spans" line (fun described json ->
        match (text (field "traceId" json), text (field "spanId" json), nanos "startTimeUnixNano" json, nanos "endTimeUnixNano" json) with
        | Some trace, Some id, Some start, Some stop ->
            [
              {
                trace;
                id;
                parent = Option.bind (text (field "parentSpanId" json)) (fun parent -> if parent = "" then None else Some parent);
                name = Option.value ~default:"" (text (field "name" json));
                service = named described;
                start;
                stop;
                status =
                  (match field "code" (field "status" json) with
                  | `String "STATUS_CODE_ERROR" | `Int 2 -> Failed (Option.value ~default:"" (text (field "message" (field "status" json))))
                  | _ -> Clean);
                attributes = flattened json;
              };
            ]
        | _ -> [])
  in
  let readings_of line =
    walked ~resources:"resourceMetrics" ~scopes:"scopeMetrics" ~records:"metrics" line (fun described metric ->
        let points kind = items (field "dataPoints" (field kind metric)) in
        let running kind =
          match field "aggregationTemporality" (field kind metric) with
          | `String "AGGREGATION_TEMPORALITY_DELTA" | `Int 1 -> Delta
          | _ -> Cumulative
      in
        let read point measure =
          Option.map
            (fun time ->
              let attributes = flattened point @ described in
              {
                metric = Option.value ~default:"" (text (field "name" metric));
                unit_ = Option.value ~default:"" (text (field "unit" metric));
                series =
                  String.concat "|"
                    [
                      Option.value ~default:"" (Option.bind (List.assoc_opt "service.instance.id" described) text);
                      shown (field "startTimeUnixNano" point);
                      Yojson.Safe.to_string (`Assoc attributes);
                    ];
                attributes;
                time;
                measure;
              })
            (nanos "timeUnixNano" point)
      in
        let value point = Option.fold ~none:(number (field "asInt" point)) ~some:Option.some (number (field "asDouble" point)) in
        List.filter_map (fun point -> Option.bind (value point) (fun level -> read point (Level level))) (points "gauge")
        @ List.filter_map (fun point -> Option.bind (value point) (fun total -> read point (Count { running = running "sum"; total }))) (points "sum")
        @ List.filter_map
            (fun point ->
              Option.bind (number (field "count" point)) (fun count ->
                  read point (Spread { running = running "histogram"; count; sum = Option.value ~default:0. (number (field "sum" point)) })))
            (points "histogram"))
  in
  let spans_read = Hashtbl.create 4 and logs_read = Hashtbl.create 4 and metrics_read = Hashtbl.create 4 in
  let spans () = read spans_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Spans) spans_of in
  let status_of = function Clean -> `String "ok" | Failed _ -> `String "error" in
  let limit arguments default = max 1 (By_fields.number arguments "limit" ~default) in
  let first count list = List.filteri (fun at _ -> at < count) list in
  let level_name = function Debug -> "debug" | Info -> "info" | Warning -> "warning" | Severe -> "error" in
  let span_row (span : span) =
    [
      ("traceId", `String span.trace);
      ("spanId", `String span.id);
      ("name", `String span.name);
      ("service", `String span.service);
      ("start", `String (iso span.start));
      ("durationMs", `Float (rounded (span.stop -. span.start)));
      ("status", status_of span.status);
    ]
  in
  [
    {
      By_fields.name = "traces_search";
      about = "Recent traces of this project's TeaIDE processes, newest first, each summarised by its root span.";
      access = Reads;
      fields =
        [
          By_fields.optional "name" `String "Part of a span name the trace must contain, e.g. \"integration.call jira\"";
          By_fields.optional "minMs" `Integer "Shortest trace duration to keep, in milliseconds";
          By_fields.optional "status" `String "\"ok\" or \"error\"";
          By_fields.optional "limit" `Integer "How many traces, default 20";
        ];
      run =
        (fun arguments ->
          let grouped = Hashtbl.create 256 in
          List.iter
            (fun span ->
              Hashtbl.replace grouped span.trace
                (Option.fold ~none:(span, []) ~some:(fun (first, rest) -> (first, span :: rest)) (Hashtbl.find_opt grouped span.trace)))
            (spans ());
          let summaries =
            Hashtbl.fold
              (fun trace (first, rest) summaries ->
                let members = first :: rest in
                let ids = List.map (fun span -> span.id) members in
                let rank span = ((match span.parent with Some parent when List.mem parent ids -> 1 | Some _ | None -> 0), span.start) in
                let root = List.fold_left (fun best span -> if rank span < rank best then span else best) first rest in
                let start = List.fold_left (fun least span -> Float.min least span.start) first.start rest in
                let stop = List.fold_left (fun most span -> Float.max most span.stop) first.stop rest in
                {
                  trace_id = trace;
                  root;
                  began = start;
                  duration = stop -. start;
                  members;
                  outcome =
                    Option.value ~default:Clean
                      (List.find_map (fun span -> match span.status with Failed _ -> Some span.status | Clean -> None) members);
                }
                :: summaries)
              grouped []
          in
          let wanted summary =
            Option.fold ~none:true ~some:(fun part -> List.exists (fun span -> contains ~part span.name) summary.members) (By_fields.text arguments "name")
            && summary.duration >= float (By_fields.number arguments "minMs" ~default:0)
            && Option.fold ~none:true ~some:(fun wanted -> `String wanted = status_of summary.outcome) (By_fields.text arguments "status")
          in
          Ok
            (`Assoc
               [
                 ( "traces",
                   `List
                     (List.map
                        (fun summary ->
                          `Assoc
                            [
                              ("traceId", `String summary.trace_id);
                              ("root", `String summary.root.name);
                              ("service", `String summary.root.service);
                              ("start", `String (iso summary.began));
                              ("durationMs", `Float (rounded summary.duration));
                              ("spans", `Int (List.length summary.members));
                              ("status", status_of summary.outcome);
                            ])
                        (first (limit arguments 20) (List.sort (fun a b -> compare b.began a.began) (List.filter wanted summaries)))) );
               ]));
    };
    {
      By_fields.name = "trace_get";
      about = "Every span of one trace, in start order, with offsets from the trace start for a waterfall.";
      access = Reads;
      fields = [ By_fields.required "traceId" `String "The trace, as traces_search gives it" ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "traceId") (fun trace ->
              match List.sort (fun a b -> compare a.start b.start) (List.filter (fun span -> span.trace = trace) (spans ())) with
              | [] -> Error (Tool.unknown "trace" (`String trace))
              | first :: _ as members ->
              Ok
              (`Assoc
                [
                  ( "spans",
                    `List
                      (List.map
                         (fun span ->
                           `Assoc
                             (span_row span
                             @ [
                                 ("parent", Option.fold ~none:`Null ~some:(fun parent -> `String parent) span.parent);
                                 ("offsetMs", `Float (rounded (span.start -. first.start)));
                                 ("message", `String (match span.status with Failed message -> message | Clean -> ""));
                                 ("attributes", `Assoc span.attributes);
                               ]))
                         members) );
                ])));
    };
    {
      By_fields.name = "metrics_query";
      about =
        "Points of one metric over a recent window: counters as the increase per export, histograms as the mean in milliseconds, gauges as the value.";
      access = Reads;
      fields =
        [
          By_fields.required "name" `String "Metric name, e.g. \"teaide.integration.call.duration\"";
          By_fields.optional "window" `Integer "How far back, in seconds, default 3600";
          By_fields.optional "by" `String "Attribute that splits the points into groups, e.g. \"teaide.integration\"";
          By_fields.optional "where" `String "Only series with this attribute value, as key=value";
        ];
      run =
        (fun arguments ->
          Result.map
            (fun name ->
              let window = float (By_fields.number arguments "window" ~default:3600) *. 1000. in
              let since = (Unix.gettimeofday () *. 1000.) -. window in
              let where =
                Option.bind (By_fields.text arguments "where") (fun pair ->
                    Option.map
                      (fun at -> (String.sub pair 0 at, String.sub pair (at + 1) (String.length pair - at - 1)))
                      (String.index_opt pair '='))
              in
              let chosen =
                List.filter
                  (fun reading ->
                    reading.metric = name
                    && Option.fold ~none:true
                         ~some:(fun (key, value) -> Option.map shown (List.assoc_opt key reading.attributes) = Some value)
                         where)
                  (read metrics_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Metrics) readings_of)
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
                  let group =
                    Option.fold ~none:""
                      ~some:(fun key -> Option.fold ~none:"" ~some:shown (List.assoc_opt key reading.attributes))
                      (By_fields.text arguments "by")
                  in
                  let key = (group, Float.round (reading.time /. 1000.)) in
                  Hashtbl.replace merged key
                    (match (Hashtbl.find_opt merged key, increment) with
                    | Some (Amount before), Amount amount -> Amount (before +. amount)
                    | Some (Weighted before), Weighted { count; sum } -> Weighted { count = before.count +. count; sum = before.sum +. sum }
                    | Some _, _ | None, _ -> increment))
                increments;
              `Assoc
                [
                  ("name", `String name);
                  ("unit", `String (Option.fold ~none:"" ~some:(fun reading -> reading.unit_) (List.nth_opt chosen 0)));
                  ( "points",
                    `List
                      (List.map
                         (fun ((group, second), value) ->
                           `Assoc [ ("time", `String (iso (second *. 1000.))); ("value", `Float (rounded value)); ("group", `String group) ])
                         (List.sort
                            (fun ((group, second), _) ((other, later), _) -> compare (second, group) (later, other))
                            (Hashtbl.fold
                               (fun key increment points ->
                                 match increment with
                                 | Amount amount -> (key, amount) :: points
                                 | Weighted { count; sum } when count > 0. -> (key, sum /. count) :: points
                                 | Weighted _ -> points)
                               merged []))) );
                ])
            (By_fields.given arguments "name"));
    };
    {
      By_fields.name = "logs_search";
      about = "Recent log lines of this project's TeaIDE processes, newest first.";
      access = Reads;
      fields =
        [
          By_fields.optional "level" `String "Lowest level to keep: debug, info, warning or error";
          By_fields.optional "text" `String "Part of the line to look for";
          By_fields.optional "limit" `Integer "How many lines, default 50";
        ];
      run =
        (fun arguments ->
          let rank = function Debug -> 0 | Info -> 1 | Warning -> 2 | Severe -> 3 in
          let lowest =
            Option.fold ~none:Debug
              ~some:(function "info" -> Info | "warning" -> Warning | "error" -> Severe | _ -> Debug)
              (By_fields.text arguments "level")
          in
          Ok
            (`Assoc
               [
                 ( "logs",
                   `List
                     (List.map
                        (fun log ->
                          `Assoc
                            [
                              ("time", `String (iso log.time));
                              ("level", `String (level_name log.level));
                              ("text", `String log.text);
                              ("service", `String log.service);
                              ("traceId", Option.fold ~none:`Null ~some:(fun trace -> `String trace) log.trace);
                              ("attributes", `Assoc log.attributes);
                            ])
                        (first (limit arguments 50)
                           (List.sort
                              (fun a b -> compare b.time a.time)
                              (List.filter
                                 (fun log ->
                                   rank log.level >= rank lowest
                                   && Option.fold ~none:true ~some:(fun part -> contains ~part log.text) (By_fields.text arguments "text"))
                                 (read logs_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Logs) logs_of))))) );
               ]));
    };
    {
      By_fields.name = "slowest";
      about = "The longest spans on record, longest first.";
      access = Reads;
      fields = [ By_fields.optional "limit" `Integer "How many spans, default 10" ];
      run =
        (fun arguments ->
          Ok
            (`Assoc
               [
                 ( "spans",
                   `List
                     (List.map
                        (fun span -> `Assoc (span_row span))
                        (first (limit arguments 10) (List.sort (fun a b -> compare (b.stop -. b.start) (a.stop -. a.start)) (spans ())))) );
               ]));
    };
    {
      By_fields.name = "errors";
      about = "Failed spans and error log lines, newest first.";
      access = Reads;
      fields = [ By_fields.optional "limit" `Integer "How many, default 20" ];
      run =
        (fun arguments ->
          let failed =
            List.filter_map
              (fun span ->
                match span.status with
                | Clean -> None
                | Failed message ->
                    Some (span.start, [ ("source", `String "span"); ("name", `String span.name); ("message", `String message); ("service", `String span.service); ("traceId", `String span.trace) ]))
              (spans ())
          and severe =
            List.filter_map
              (fun log ->
                match log.level with
                | Severe ->
                    Some
                      ( log.time,
                        [
                          ("source", `String "log");
                          ("name", `String "");
                          ("message", `String log.text);
                          ("service", `String log.service);
                          ("traceId", Option.fold ~none:`Null ~some:(fun trace -> `String trace) log.trace);
                        ] )
                | Debug | Info | Warning -> None)
              (read logs_read (Telemetry.Files.of_project ~project:root Telemetry.Files.Logs) logs_of)
          in
          Ok
            (`Assoc
               [
                 ( "errors",
                   `List
                     (List.map
                        (fun (time, fields) -> `Assoc (("time", `String (iso time)) :: fields))
                        (first (limit arguments 20) (List.sort (fun (a, _) (b, _) -> compare b a) (failed @ severe)))) );
               ]));
    };
  ]

let servers : (string * (unit -> By_fields.t list)) list = [ ("telemetry", fun () -> tools (Sys.getcwd ())) ]

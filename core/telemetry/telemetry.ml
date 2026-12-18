type attribute = string * [ `String of string | `Int of int | `Float of float ]
type service = Core | Mcp of string
type error = Started | Unwritable of { path : string; problem : Unix.error }

let folder ~project = List.fold_left Filename.concat project [ ".teaide"; "telemetry" ]

let clip text =
  if String.length text <= 4096 then text
  else
    let rec boundary at = if at > 0 && Char.code text.[at] land 0xC0 = 0x80 then boundary (at - 1) else at in
    String.sub text 0 (boundary 4096)

let clipped ((key, value) : attribute) : attribute =
  match value with `String text -> (key, `String (clip text)) | `Int _ | `Float _ -> (key, value)

let data attributes = (List.map clipped attributes :> (string * Trace_core.user_data) list)

module Files = struct
  type signal = Spans | Logs | Metrics

  (** The file a signal is written to now, and the one it last rotated to. *)
  type pair = { older : string; current : string }

  let pair ~project signal =
    let stem = match signal with Spans -> "spans" | Logs -> "logs" | Metrics -> "metrics" in
    { older = Filename.concat (folder ~project) (stem ^ ".1.jsonl"); current = Filename.concat (folder ~project) (stem ^ ".jsonl") }

  let of_project ~project signal =
    let { older; current } = pair ~project signal in
    [ older; current ]
end

(** Metric values this process accumulates; an export carries only the series that moved since the last one. *)
module Registry = struct
  (** One series: a metric name, its unit, and one set of attribute values. *)
  type key = { name : string; unit_ : string; attributes : attribute list }

  (** A series of durations counted into buckets. *)
  type spread = { bounds : float list; buckets : int array; mutable count : int; mutable sum : float }

  (** Which series an export carries. *)
  type reporting =
    | Moved  (** Only those that changed since the last export: idle processes write nothing. *)
    | Every  (** All of them, so a backend never marks a quiet server's series stale. *)

  let reporting = Atomic.make Moved
  let lock = Mutex.create ()
  let totals : (key, float ref) Hashtbl.t = Hashtbl.create 32
  let spreads : (key, spread) Hashtbl.t = Hashtbl.create 32
  let lasts : (key, float ref) Hashtbl.t = Hashtbl.create 32
  let moved : (key, unit) Hashtbl.t = Hashtbl.create 32
  let since = Opentelemetry.Clock.now_main ()
  let keyed name unit_ attributes = { name; unit_; attributes = List.sort compare (List.map clipped attributes) }

  let found table key fresh =
    Hashtbl.replace moved key ();
    match Hashtbl.find_opt table key with
    | Some value -> value
    | None ->
        let value = fresh () in
        Hashtbl.replace table key value;
        value

  let count name unit_ attributes amount =
    Mutex.protect lock (fun () ->
        let total = found totals (keyed name unit_ attributes) (fun () -> ref 0.) in
        total := !total +. amount)

  let spread name bounds attributes amount =
    Mutex.protect lock (fun () ->
        let spread =
          found spreads (keyed name "ms" attributes) (fun () ->
              { bounds; buckets = Array.make (List.length bounds + 1) 0; count = 0; sum = 0. })
        in
        let bucket = Option.value ~default:(List.length bounds) (List.find_index (fun bound -> amount <= bound) bounds) in
        spread.buckets.(bucket) <- spread.buckets.(bucket) + 1;
        spread.count <- spread.count + 1;
        spread.sum <- spread.sum +. amount)

  let last name unit_ attributes amount =
    Mutex.protect lock (fun () -> found lasts (keyed name unit_ attributes) (fun () -> ref 0.) := amount)

  let collected ~clock () =
    let now = Opentelemetry.Clock.now clock in
    Mutex.protect lock (fun () ->
        (match Atomic.get reporting with
        | Moved -> ()
        | Every ->
            Hashtbl.iter (fun key _ -> Hashtbl.replace moved key ()) totals;
            Hashtbl.iter (fun key _ -> Hashtbl.replace moved key ()) spreads;
            Hashtbl.iter (fun key _ -> Hashtbl.replace moved key ()) lasts);
        let metrics =
          Hashtbl.fold
            (fun ({ name; unit_; attributes } as key) () metrics ->
              let attrs = (attributes :> (string * Opentelemetry.Value.t) list) in
              List.concat
                [
                  Option.to_list
                    (Option.map
                       (fun total ->
                         Opentelemetry.Metrics.sum ~name ~unit_ ~is_monotonic:true
                           [ Opentelemetry.Metrics.float ~start_time_unix_nano:since ~attrs ~now !total ])
                       (Hashtbl.find_opt totals key));
                  Option.to_list
                    (Option.map
                       (fun { bounds; buckets; count; sum } ->
                         Opentelemetry.Metrics.histogram ~name ~unit_
                           ~aggregation_temporality:Opentelemetry.Metrics.Aggregation_temporality_cumulative
                           [
                             Opentelemetry.Metrics.histogram_data_point ~start_time_unix_nano:since ~attrs ~now ~explicit_bounds:bounds ~sum
                               ~bucket_counts:(List.map Int64.of_int (Array.to_list buckets))
                               ~count:(Int64.of_int count) ();
                           ])
                       (Hashtbl.find_opt spreads key));
                  Option.to_list
                    (Option.map
                       (fun last -> Opentelemetry.Metrics.gauge ~name ~unit_ [ Opentelemetry.Metrics.float ~attrs ~now !last ])
                       (Hashtbl.find_opt lasts key));
                  metrics;
                ])
            moved []
        in
        Hashtbl.reset moved;
        metrics)
end

module Metric = struct
  type counter = Ws_frames | Ws_bytes | Widget_trees | Widget_patches | Cloud_relayed | Cloud_rate_limited | Cloud_sign_ins
  type histogram = Integration_call | Mcp_tool | Widget_update | Widget_view | Cloud_request | Cloud_store
  type gauge = Cloud_links | Cloud_streams

  let add counter amount attributes =
    let name, unit_ =
      match counter with
      | Ws_frames -> ("teaide.ws.frames", "{frame}")
      | Ws_bytes -> ("teaide.ws.bytes", "By")
      | Widget_trees -> ("teaide.widget.trees", "{tree}")
      | Widget_patches -> ("teaide.widget.patches", "{patch}")
      | Cloud_relayed -> ("teaide.cloud.relay.bytes", "By")
      | Cloud_rate_limited -> ("teaide.cloud.relay.rate_limited", "{message}")
      | Cloud_sign_ins -> ("teaide.cloud.sign_ins", "{sign-in}")
    in
    Registry.count name unit_ attributes (float amount)

  let record histogram milliseconds attributes =
    let name =
      match histogram with
      | Integration_call -> "teaide.integration.call.duration"
      | Mcp_tool -> "teaide.mcp.tool.duration"
      | Widget_update -> "teaide.widget.update.duration"
      | Widget_view -> "teaide.widget.view.duration"
      | Cloud_request -> "teaide.cloud.request.duration"
      | Cloud_store -> "teaide.cloud.store.duration"
    in
    Registry.spread name
      [ 1.; 2.; 5.; 10.; 25.; 50.; 100.; 250.; 500.; 1000.; 2500.; 5000.; 10000.; 30000. ]
      attributes milliseconds

  let set gauge amount attributes =
    let name, unit_ = match gauge with Cloud_links -> ("teaide.cloud.links", "{link}") | Cloud_streams -> ("teaide.cloud.relay.streams", "{stream}") in
    Registry.last name unit_ attributes (float amount)
end

(** The local half of the export: OTLP/JSON lines appended under the project, shared by all its processes. *)
module Sink = struct
  type t = { project : string; lock : Unix.file_descr; mutex : Mutex.t }

  let append sink signal line =
    let { Files.older; current } = Files.pair ~project:sink.project signal in
    Mutex.protect sink.mutex (fun () ->
        match
          Unix.lockf sink.lock Unix.F_LOCK 0;
          Fun.protect
            ~finally:(fun () -> Unix.lockf sink.lock Unix.F_ULOCK 0)
            (fun () ->
              (match Unix.stat current with
              | { Unix.st_size; _ } when st_size + String.length line >= 8 * 1024 * 1024 -> Unix.rename current older
              | _ -> ()
              | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ());
              Out_channel.with_open_gen [ Open_wronly; Open_append; Open_creat; Open_binary ] 0o644 current (fun channel ->
                  output_string channel line;
                  output_char channel '\n'))
        with
        | () -> ()
        | exception (Sys_error _ | Unix.Unix_error _) -> ())

  let exporter sink =
    let rec hexed (json : Yojson.Basic.t) : Yojson.Basic.t =
      match json with
      | `List items -> `List (List.map hexed items)
      | other ->
          Derived.Object.map
               (fun (key, value) ->
                 match (key, value) with
                 | ("traceId" | "spanId" | "parentSpanId"), `String encoded ->
                     ( key,
                       `String
                         (Result.fold ~error:(fun _ -> encoded)
                            ~ok:(fun raw -> String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq raw))))
                            (Base64.decode encoded)) )
                 | _ -> (key, hexed value))
               other
    in
    let active, trigger = Opentelemetry.Aswitch.create () in
    {
      Opentelemetry.Exporter.export =
        (fun signals ->
          let signal, json =
            match Opentelemetry_client.Resource_signal.of_signal_l signals with
            | Traces resource_spans ->
                ( Files.Spans,
                  Opentelemetry.Proto.Trace_service.encode_json_export_trace_service_request
                    (Opentelemetry.Proto.Trace_service.make_export_trace_service_request ~resource_spans ()) )
            | Logs resource_logs ->
                ( Files.Logs,
                  Opentelemetry.Proto.Logs_service.encode_json_export_logs_service_request
                    (Opentelemetry.Proto.Logs_service.make_export_logs_service_request ~resource_logs ()) )
            | Metrics resource_metrics ->
                ( Files.Metrics,
                  Opentelemetry.Proto.Metrics_service.encode_json_export_metrics_service_request
                    (Opentelemetry.Proto.Metrics_service.make_export_metrics_service_request ~resource_metrics ()) )
          in
          append sink signal (Yojson.Basic.to_string (hexed json)));
      active = (fun () -> active);
      shutdown = (fun () -> Opentelemetry.Aswitch.turn_off trigger);
      self_metrics = (fun () -> []);
    }
end

(** Where the shell's spans go besides the project: the OTLP endpoint, if one is set. *)
type relay = Relay of { url : string; headers : (string * string) list } | Kept

(** What a process records into: its project's files, or, for a server, the OTLP endpoint alone. *)
type destination = Project of { sink : Sink.t; relay : relay } | Served

(** A process that records: where to, and how it reads the GC. *)
type running = { into : destination; poll : unit -> unit }

let state : running option Atomic.t = Atomic.make None

(** Whether the process still exports; {!stop} drains once. *)
type exporting = Exporting | Stopped

let exporting = Atomic.make Exporting

(** Marks a span that may start a trace of its own. *)
type Trace_core.extension_parameter += Entry_point

let stop () =
  Option.iter
    (fun { poll; _ } ->
      match Atomic.exchange exporting Stopped with
      | Stopped -> ()
      | Exporting ->
          poll ();
          Opentelemetry.Meter.emit Opentelemetry.Meter.default (Opentelemetry.Meter.collect Opentelemetry.Meter.default);
          let drained = Atomic.make `Draining in
          Opentelemetry.Sdk.remove ~on_done:(fun () -> Atomic.set drained `Drained) ();
          let rec wait tries =
            match Atomic.get drained with
            | `Drained -> ()
            | `Draining when tries = 0 -> ()
            | `Draining ->
                Thread.delay 0.02;
                wait (tries - 1)
          in
          wait 100)
    (Atomic.get state)

let endpoint () = Option.bind (Sys.getenv_opt "OTEL_EXPORTER_OTLP_ENDPOINT") (fun url -> if url = "" then None else Some url)

let headers () =
  let decoded text =
    let buffer = Buffer.create (String.length text) in
    let rec walk at =
      if at < String.length text then
        match
          Option.bind
            (if text.[at] = '%' && at + 2 < String.length text then Some (String.sub text (at + 1) 2) else None)
            (fun hex -> int_of_string_opt ("0x" ^ hex))
        with
        | Some code ->
            Buffer.add_char buffer (Char.chr code);
            walk (at + 3)
        | None ->
            Buffer.add_char buffer text.[at];
            walk (at + 1)
    in
    walk 0;
    Buffer.contents buffer
  in
  List.filter_map
    (fun pair ->
      Option.map
        (fun at -> (String.trim (String.sub pair 0 at), decoded (String.trim (String.sub pair (at + 1) (String.length pair - at - 1)))))
        (String.index_opt pair '='))
    (String.split_on_char ',' (Option.value ~default:"" (Sys.getenv_opt "OTEL_EXPORTER_OTLP_HEADERS")))

let record ~name ~exporters ~reporting ~chore =
  Opentelemetry_ambient_context.set_current_storage Ambient_context_lwt.storage;
  Opentelemetry.Globals.service_name := name;
  Opentelemetry.Globals.service_instance_id := Some (Opentelemetry.Trace_id.to_hex (Opentelemetry.Trace_id.create ()));
  Opentelemetry.Globals.add_global_attribute "process.pid" (`Int (Unix.getpid ()));
  let batches = Opentelemetry.Provider_config.make ~batch:200 ~timeout:Mtime.Span.(1 * s) () in
  Opentelemetry.Sdk.set ~traces:batches ~metrics:batches ~logs:batches (Opentelemetry_client.Exporter_combine.combine_l exporters);
  Atomic.set Registry.reporting reporting;
  Opentelemetry.Meter.add_cb Registry.collected;
  Opentelemetry.Meter.add_to_main_exporter ~min_interval:Mtime.Span.(10 * s) Opentelemetry.Meter.default;
  let sampling (collector : Trace_core.collector) : Trace_core.collector =
    match collector with
    | C_none -> C_none
    | C_some (state, callbacks) ->
        C_some
          ( state,
            {
              callbacks with
              enter_span =
                (fun state ~__FUNCTION__ ~__FILE__ ~__LINE__ ~level ~params ~data ~parent name ->
                  match parent with
                  | P_some _ -> callbacks.enter_span state ~__FUNCTION__ ~__FILE__ ~__LINE__ ~level ~params ~data ~parent name
                  | P_none | P_unknown when List.exists (function Entry_point -> true | _ -> false) params ->
                      callbacks.enter_span state ~__FUNCTION__ ~__FILE__ ~__LINE__ ~level ~params ~data ~parent name
                  | P_none | P_unknown -> Trace_core.Collector.dummy_span);
              metric =
                (fun state ~level ~params ~data name metric ->
                  let attributes =
                    List.filter_map
                      (fun (key, value) ->
                        match value with
                        | (`String _ | `Int _ | `Float _) as kept -> Some (key, kept)
                        | `Bool fact -> Some (key, `String (Bool.to_string fact))
                        | `None -> None)
                      data
                  in
                  match metric with
                  | Trace_core.Core_ext.Metric_int amount -> Registry.last name "" attributes (float amount)
                  | Trace_core.Core_ext.Metric_float amount -> Registry.last name "" attributes amount
                  | _ -> callbacks.metric state ~level ~params ~data name metric);
            } )
  in
  Trace_core.setup_collector (sampling Opentelemetry_trace.collector);
  let poll =
    let words amount = float (amount * (Sys.word_size / 8)) in
    let counted name unit_ amount = if amount > 0. then Registry.count name unit_ [] amount in
    let sampled () =
      let previous = ref (Gc.quick_stat ()) in
      fun () ->
        let (now : Gc.stat) = Gc.quick_stat () and (before : Gc.stat) = !previous in
        counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.minor_collections "{collection}"
          (float (now.minor_collections - before.minor_collections));
        counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.major_collections "{collection}"
          (float (now.major_collections - before.major_collections));
        counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.minor_allocated "By"
          ((now.minor_words -. before.minor_words) *. float (Sys.word_size / 8));
        counted "process.runtime.ocaml.gc.minor_promoted" "By" ((now.promoted_words -. before.promoted_words) *. float (Sys.word_size / 8));
        if now.heap_words <> before.heap_words then
          Registry.last Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.major_heap "By" [] (words now.heap_words);
        previous := now
    in
    let read cursor =
      let pauses = Hashtbl.create 8 in
      let pause phase began finished =
        Registry.spread "process.runtime.ocaml.gc.pause"
          [ 0.01; 0.05; 0.1; 0.25; 0.5; 1.; 2.5; 5.; 10.; 25.; 50.; 100.; 250.; 500. ]
          [ ("phase", `String phase) ]
          (Int64.to_float (Int64.sub (Runtime_events.Timestamp.to_int64 finished) (Runtime_events.Timestamp.to_int64 began)) /. 1e6)
      in
      let callbacks =
        Runtime_events.Callbacks.create
          ~runtime_begin:(fun ring at phase ->
            match phase with
            | Runtime_events.EV_MINOR | EV_MAJOR_SLICE -> Hashtbl.replace pauses (ring, phase) at
            | _ -> ())
          ~runtime_end:(fun ring at phase ->
            match phase with
            | Runtime_events.EV_MINOR ->
                counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.minor_collections "{collection}" 1.;
                Option.iter (fun began -> pause "minor" began at) (Hashtbl.find_opt pauses (ring, phase))
            | EV_MAJOR_SLICE -> Option.iter (fun began -> pause "major_slice" began at) (Hashtbl.find_opt pauses (ring, phase))
            | EV_MAJOR_GC_CYCLE_DOMAINS -> counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.major_collections "{collection}" 1.
            | _ -> ())
          ~runtime_counter:(fun ring _ counter amount ->
            match counter with
            | Runtime_events.EV_C_MAJOR_HEAP_WORDS ->
                Registry.last Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.major_heap "By" [ ("domain", `Int ring) ] (words amount)
            | EV_C_MINOR_PROMOTED -> counted "process.runtime.ocaml.gc.minor_promoted" "By" (words amount)
            | EV_C_MINOR_ALLOCATED -> counted Opentelemetry.Conventions.Metrics.Process.Runtime.Ocaml.GC.minor_allocated "By" (float amount)
            | _ -> ())
          ()
      in
      fun () -> ignore (Runtime_events.read_poll cursor callbacks None)
    in
    match Option.map (fun _ -> Runtime_events.create_cursor None) (Runtime_events.path ()) with
    | Some cursor -> read cursor
    | None -> sampled ()
    | exception (Failure _ | Sys_error _) -> sampled ()
  in
  ignore
    (Thread.create
       (fun () ->
         let rec tick count =
           Thread.delay 0.5;
           (match
              poll ();
              Opentelemetry.Sdk.tick ();
              if count mod 120 = 0 then chore ()
            with
           | () -> ()
           | exception (Failure _ | Invalid_argument _ | Not_found | Sys_error _ | Unix.Unix_error _) -> ());
           tick (count + 1)
         in
         tick 0)
       ());
  at_exit stop;
  poll

let start ~project ~service =
  let project = if Filename.is_relative project then Filename.concat (Sys.getcwd ()) project else project in
  let folder = folder ~project in
  let rec made dir =
    if Sys.file_exists dir then Ok ()
    else
      Result.bind (made (Filename.dirname dir)) (fun () ->
          match Unix.mkdir dir 0o755 with
          | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> Ok ()
          | exception Unix.Unix_error (problem, _, _) -> Error problem)
  in
  let opened () =
    Result.bind (made folder) (fun () ->
        match Unix.openfile (Filename.concat folder ".lock") [ Unix.O_RDWR; Unix.O_CREAT; Unix.O_CLOEXEC ] 0o644 with
        | lock -> Ok lock
        | exception Unix.Unix_error (problem, _, _) -> Error problem)
  in
  match (Atomic.get state, opened ()) with
  | Some _, _ -> Error (`Telemetry Started)
  | None, Error problem -> Error (`Telemetry (Unwritable { path = folder; problem }))
  | None, Ok lock ->
      let sink = { Sink.project; lock; mutex = Mutex.create () } in
      let endpoint = endpoint () and headers = headers () in
      let relay =
        Option.fold ~none:Kept
          ~some:(fun _ ->
            let module Env = Opentelemetry_client.Exporter_config.Env () in
            let config = Env.make (fun config () -> config) () in
            Relay { url = config.url_traces; headers = headers @ config.headers_traces })
          endpoint
      in
      (match service with Core -> () | Mcp server -> Opentelemetry.Globals.add_global_attribute "teaide.mcp.server" (`String server));
      let swept () =
        let runtime = Filename.concat folder "runtime" in
        Array.iter
          (fun file ->
            Option.iter
              (fun pid ->
                match Unix.kill pid 0 with
                | () -> ()
                | exception Unix.Unix_error (Unix.ESRCH, _, _) -> Sys.remove (Filename.concat runtime file)
                | exception Unix.Unix_error _ -> ())
              (Option.bind (Filename.chop_suffix_opt ~suffix:".events" file) int_of_string_opt))
          (match Sys.readdir runtime with names -> names | exception Sys_error _ -> [||])
      in
      let poll =
        record
          ~name:(match service with Core -> "teaide" | Mcp _ -> "teaide-mcp")
          ~exporters:
            (Sink.exporter sink
            :: Option.fold ~none:[] ~some:(fun _ -> [ Opentelemetry_client_ocurl.create_exporter ~config:(Opentelemetry_client_ocurl.Config.make ~headers ()) () ])
                 endpoint)
          ~reporting:Registry.Moved ~chore:swept
      in
      Atomic.set state (Some { into = Project { sink; relay }; poll });
      Ok ()

module Server = struct
  module Settings = struct
    type t = (string * string) list
    type error = Unreadable of string | Not_a_setting of int

    let read path =
      let setting line =
        Option.bind (String.index_opt line '=') (fun at ->
            let name = String.trim (String.sub line 0 at) and value = String.trim (String.sub line (at + 1) (String.length line - at - 1)) in
            let unquoted =
              match String.length value >= 2 && (value.[0] = '"' || value.[0] = '\'') && value.[String.length value - 1] = value.[0] with
              | true -> String.sub value 1 (String.length value - 2)
              | false -> value
            in
            match String.starts_with ~prefix:"OTEL_" name && String.for_all (function 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) name with
            | true -> Some (name, unquoted)
            | false -> None)
      in
      match In_channel.with_open_bin path In_channel.input_all with
      | exception Sys_error report -> Error (`Settings (Unreadable report))
      | text ->
          Result.map List.rev
            (List.fold_left
               (fun read (number, line) ->
                 Result.bind read (fun settings ->
                     match String.trim line with
                     | "" -> Ok settings
                     | trimmed when trimmed.[0] = '#' -> Ok settings
                     | trimmed -> Option.fold ~none:(Error (`Settings (Not_a_setting number))) ~some:(fun found -> Ok (found :: settings)) (setting trimmed)))
               (Ok [])
               (List.mapi (fun index line -> (index + 1, line)) (String.split_on_char '\n' text)))
  end

  type export = Otlp | Off
  type error = Recording

  let start ~name ?(settings = []) () =
    match Atomic.get state with
    | Some _ -> Error (`Server Recording)
    | None ->
        let applied = List.filter (fun (key, _) -> match Sys.getenv_opt key with None | Some "" -> true | Some _ -> false) settings in
        List.iter
          (fun (key, value) ->
            Unix.putenv key value;
            match key with
            | "OTEL_RESOURCE_ATTRIBUTES" ->
                List.iter
                  (fun pair ->
                    Option.iter
                      (fun at ->
                        Opentelemetry.Globals.global_attributes :=
                          Opentelemetry.Proto.Common.make_key_value
                            ~key:(String.trim (String.sub pair 0 at))
                            ~value:(String_value (String.trim (String.sub pair (at + 1) (String.length pair - at - 1))))
                            ()
                          :: !Opentelemetry.Globals.global_attributes)
                      (String.index_opt pair '='))
                  (String.split_on_char ',' value)
            | _ -> ())
          applied;
        Option.fold ~none:(Ok Off)
          ~some:(fun _ ->
            let poll =
              record
                ~name:(Option.value ~default:name (Option.bind (Sys.getenv_opt "OTEL_SERVICE_NAME") (fun named -> if named = "" then None else Some named)))
                ~exporters:[ Opentelemetry_client_ocurl.create_exporter ~config:(Opentelemetry_client_ocurl.Config.make ~headers:(headers ()) ()) () ]
                ~reporting:Registry.Every ~chore:ignore
            in
            Atomic.set state (Some { into = Served; poll });
            Ok Otlp)
          (endpoint ())
end

module Context = struct
  (** A trace context, and whether the process that made it records the trace. *)
  type t = Sampled of Opentelemetry.Span_ctx.t | Unsampled of Opentelemetry.Span_ctx.t

  let of_traceparent text =
    Option.map
      (fun context -> if Opentelemetry.Span_ctx.sampled context then Sampled context else Unsampled context)
      (Result.to_option (Opentelemetry.Span_ctx.of_w3c_trace_context (Bytes.of_string text)))

  let traceparent (Sampled context | Unsampled context) = Bytes.to_string (Opentelemetry.Span_ctx.to_w3c_trace_context context)

  let recorded () =
    match Trace_core.current_span () with
    | Some (Opentelemetry_trace.Extensions.Span_otel span) ->
        Some
          (Sampled
             (Opentelemetry.Span_ctx.make ~sampled:true ~trace_id:(Opentelemetry.Span.trace_id span) ~parent_id:(Opentelemetry.Span.id span) ()))
    | Some _ | None -> None

  let current () =
    Option.value (recorded ())
      ~default:(Unsampled (Opentelemetry.Span_ctx.make ~trace_id:(Opentelemetry.Trace_id.create ()) ~parent_id:(Opentelemetry.Span_id.create ()) ()))
end

module Span = struct
  (** How the work under a span ended, as its [outcome] attribute says. *)
  type outcome = Succeeded | Failed

  type t = { trace : Trace_core.span; mutable outcome : outcome }
  type origin = Entry | Nested | Remote of Context.t | Incoming of Context.t
  type measure = { histogram : Metric.histogram; attributes : attribute list }

  let entered origin name attributes =
    let enter params = Trace_core.enter_span ~__FILE__ ~__LINE__ ~params ~data:(fun () -> data attributes) name in
    let served trace =
      Opentelemetry_trace.set_span_kind trace Opentelemetry.Span_kind.Span_kind_server;
      trace
    in
    let trace =
      match origin with
      | Entry -> enter [ Entry_point ]
      | Nested -> enter []
      | Remote (Context.Sampled context) | Incoming (Context.Sampled context) ->
          served (Opentelemetry_trace.with_ambient_span_ctx context (fun () -> enter [ Entry_point ]))
      | Remote (Context.Unsampled _) -> Trace_core.Collector.dummy_span
      | Incoming (Context.Unsampled _) -> served (enter [ Entry_point ])
    in
    (match trace with
    | Opentelemetry_trace.Extensions.Span_otel recorded ->
        Opentelemetry.Proto.Trace.span_set_attributes recorded
          (List.filter
             (fun (pair : Opentelemetry.Proto.Common.key_value) -> not (String.starts_with ~prefix:"code." pair.key))
             (recorded : Opentelemetry.Proto.Trace.span).attributes)
    | _ -> ());
    { trace; outcome = Succeeded }

  let failed span exn backtrace =
    span.outcome <- Failed;
    Opentelemetry_trace.record_exception span.trace exn backtrace

  let finished span measure counter =
    Trace_core.exit_span span.trace;
    Option.iter
      (fun { histogram; attributes } ->
        Metric.record histogram
          (Mtime.Span.to_float_ns (Mtime_clock.count counter) /. 1e6)
          (("teaide.outcome", `String (match span.outcome with Succeeded -> "ok" | Failed -> "error")) :: attributes))
      measure

  let run ?measure origin name attributes work =
    let counter = Mtime_clock.counter () and span = entered origin name attributes in
    Trace_core.with_current_span_set_to span.trace (fun _ ->
        match work span with
        | value ->
            finished span measure counter;
            value
        | exception exn ->
            let backtrace = Printexc.get_raw_backtrace () in
            failed span exn backtrace;
            finished span measure counter;
            Printexc.raise_with_backtrace exn backtrace)

  let lwt ?measure origin name attributes work =
    let counter = Mtime_clock.counter () and span = entered origin name attributes in
    Trace_core.with_current_span_set_to span.trace (fun _ ->
        Lwt.try_bind
          (fun () -> work span)
          (fun value ->
            finished span measure counter;
            Lwt.return value)
          (fun exn ->
            failed span exn (Printexc.get_raw_backtrace ());
            finished span measure counter;
            Lwt.reraise exn))

  let set span attributes = Trace_core.add_data_to_span span.trace (data attributes)

  let event span name attributes =
    match span.trace with
    | Opentelemetry_trace.Extensions.Span_otel recorded ->
        Opentelemetry.Span.add_event recorded
          (Opentelemetry.Event.make ~attrs:(List.map clipped attributes :> (string * Opentelemetry.Value.t) list) name)
    | _ -> ()

  let outcome span describe result =
    Result.iter_error
      (fun problem ->
        span.outcome <- Failed;
        Opentelemetry_trace.set_span_status span.trace
          (Opentelemetry.Span_status.make ~message:(clip (describe problem)) ~code:Opentelemetry.Span_status.Status_code_error))
      result;
    result
end

module Log = struct
  type level = Debug | Info | Warning | Error

  let write level text attributes =
    Trace_core.message
      ~level:(match level with Debug -> Trace_core.Level.Debug1 | Info -> Info | Warning -> Warning | Error -> Error)
      ~data:(fun () -> data attributes)
      text
end

module Browser = struct
  type error = Not_json | Not_traces | Not_recording

  let received body =
    match Atomic.get state with
    | None | Some { into = Served; _ } -> Error (`Browser Not_recording)
    | Some { into = Project { sink; relay }; _ } -> (
        match Yojson.Safe.from_string body with
        | exception Yojson.Json_error _ -> Error (`Browser Not_json)
        | json when
            (match Derived.read Derived.Keys.of_json json with
             | Ok (Derived.Keys.Keys names) -> List.mem "resourceSpans" names
             | Error _ -> false) ->
            Sink.append sink Files.Spans (Yojson.Safe.to_string json);
            (match relay with
            | Kept -> ()
            | Relay { url; headers } ->
                ignore
                  (Thread.create
                     (fun () ->
                       let curl = Curl.init () in
                       Fun.protect
                         ~finally:(fun () -> Curl.cleanup curl)
                         (fun () ->
                           Curl.set_url curl url;
                           Curl.set_post curl true;
                           Curl.set_postfields curl body;
                           Curl.set_timeout curl 10;
                           Curl.set_httpheader curl ("Content-Type: application/json" :: List.map (fun (key, value) -> key ^ ": " ^ value) headers);
                           Curl.set_writefunction curl String.length;
                           match Curl.perform curl with () | (exception Curl.CurlException _) -> ()))
                     ()));
            Ok ()
        | _ -> Error (`Browser Not_traces))
end

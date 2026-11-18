(** What one TeaIDE process records about itself: spans, logs and metrics. They always go to
    [.teaide/telemetry/] in the project, and also over OTLP when [OTEL_EXPORTER_OTLP_ENDPOINT] is set.
    Spans are made with [trace]; any library instrumented with [trace] is recorded the same way. *)

(** A key and value attached to a span, an event, a log line or a metric point. *)
type attribute = string * [ `String of string | `Int of int | `Float of float ]

(** The process that records: the core, or one [teaide-mcp] server by name. *)
type service = Core | Mcp of string

(** Why recording did not start. *)
type error =
  | Started  (** This process already records. *)
  | Unwritable of { path : string; problem : Unix.error }  (** The telemetry folder cannot be made. *)

val start : project:string -> service:service -> (unit, [> `Telemetry of error ]) result

(** The project's telemetry files: OTLP/JSON, one export request per line, rotated by size. *)
module Files : sig
  (** A kind of signal; each has its own file. *)
  type signal = Spans | Logs | Metrics

  val of_project : project:string -> signal -> string list
end

(** A W3C trace context, carried as [traceparent] in MCP [params._meta] and in the shell's frames. *)
module Context : sig
  type t

  val of_traceparent : string -> t option
  val traceparent : t -> string
  val current : unit -> t
end

(** The metrics TeaIDE records; the name, unit and buckets of each are fixed here. *)
module Metric : sig
  (** A running total. *)
  type counter =
    | Ws_frames  (** [teaide.ws.frames], by [teaide.direction]. *)
    | Ws_bytes  (** [teaide.ws.bytes], by [teaide.direction]. *)
    | Widget_trees  (** [teaide.widget.trees]: full trees sent, by [teaide.widget]. *)
    | Widget_patches  (** [teaide.widget.patches]: patches sent, by [teaide.widget]. *)

  (** A spread of durations in milliseconds. *)
  type histogram =
    | Integration_call  (** [teaide.integration.call.duration], by [teaide.integration], [teaide.tool]. *)
    | Mcp_tool  (** [teaide.mcp.tool.duration], by [teaide.mcp.server], [teaide.tool]. *)
    | Widget_update  (** [teaide.widget.update.duration], by [teaide.widget], [teaide.cause]. *)
    | Widget_view  (** [teaide.widget.view.duration], by [teaide.widget]. *)

  val add : counter -> int -> attribute list -> unit
  val record : histogram -> float -> attribute list -> unit
end

(** Spans: timed operations in a trace. *)
module Span : sig
  type t

  (** Where a span stands in a trace. *)
  type origin =
    | Entry  (** Recorded always: under the active span, or as the root of a new trace. *)
    | Nested  (** Recorded only under an active span; on its own the work runs unrecorded. *)
    | Remote of Context.t  (** Under a span of another process, if that process records its trace. *)

  (** A histogram the span's duration also goes to, with its attributes; [teaide.outcome] is added. *)
  type measure = { histogram : Metric.histogram; attributes : attribute list }

  val run : ?measure:measure -> origin -> string -> attribute list -> (t -> 'a) -> 'a
  val lwt : ?measure:measure -> origin -> string -> attribute list -> (t -> 'a Lwt.t) -> 'a Lwt.t
  val set : t -> attribute list -> unit
  val event : t -> string -> attribute list -> unit
  val outcome : t -> ('e -> string) -> ('a, 'e) result -> ('a, 'e) result
end

(** Log lines, tied to the active span. *)
module Log : sig
  (** How much a line matters. *)
  type level = Debug | Info | Warning | Error

  val write : level -> string -> attribute list -> unit
end

(** Spans the shell sends to the core's [/v1/traces] as OTLP/JSON. *)
module Browser : sig
  (** Why a body was refused. *)
  type error =
    | Not_json  (** The body does not parse as JSON. *)
    | Not_traces  (** The JSON has no [resourceSpans]. *)
    | Not_recording  (** {!start} has not run in this process. *)

  val received : string -> (unit, [> `Browser of error ]) result
end
